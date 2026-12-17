#!/usr/bin/env python3
"""Automated ffmpeg-based loudness and true-peak audit for GoHackMe audio assets.

Measures every audio file in `app/assets/audio/` (or explicit paths) using
ITU-R BS.1770 / EBU R128 integrated loudness + true peak (`ffmpeg ebur128`),
with automatic active-RMS fallback (`silenceremove` + `astats`) for short
transient clips (< 0.45s) where EBU R128's 400ms gating window cannot trigger.

Usage:
  python3 scripts/check_audio_loudness.py
  python3 scripts/check_audio_loudness.py --failures-only
  python3 scripts/check_audio_loudness.py --json
  python3 scripts/check_audio_loudness.py --strict-categories
  python3 scripts/check_audio_loudness.py --normalize             # dry-run
  python3 scripts/check_audio_loudness.py --normalize --apply     # rewrite failing files
  python3 scripts/check_audio_loudness.py app/assets/audio/atk_ddos.wav
"""

from __future__ import annotations

import argparse
import concurrent.futures
from dataclasses import asdict, dataclass
import fnmatch
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from typing import Any


REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG_PATH = Path(__file__).resolve().parent / "audio_loudness_spec.json"

_INTEGRATED_RE = re.compile(
    r"Integrated loudness:\s*\n\s*I:\s*([-\d.]+|-inf)\s*LUFS"
)
_TRUE_PEAK_RE = re.compile(
    r"True peak:\s*\n\s*Peak:\s*([-\d.]+|-inf)\s*dBFS"
)
_MOMENTARY_RE = re.compile(r"\bM:\s*([-\d.]+)")
_MEAN_VOL_RE = re.compile(r"mean_volume:\s*([-\d.]+|-inf)\s*dB")
_MAX_VOL_RE = re.compile(r"max_volume:\s*([-\d.]+|-inf)\s*dB")
_ASTATS_RMS_RE = re.compile(r"RMS level dB:\s*([-\d.]+|-inf)")


@dataclass(frozen=True)
class CategorySpec:
    name: str
    description: str
    target_lufs: float
    min_lufs: float
    max_lufs: float
    short_clip_target_rms_db: float
    short_clip_min_rms_db: float
    short_clip_max_rms_db: float
    max_true_peak_dbtp: float


@dataclass(frozen=True)
class LoudnessMeasurement:
    duration_sec: float
    sample_rate: int
    channels: int
    codec: str
    bit_rate: int | None
    integrated_lufs: float | None
    max_momentary_lufs: float | None
    true_peak_dbtp: float | None
    mean_volume_db: float | None
    max_volume_db: float | None
    active_rms_db: float | None


@dataclass(frozen=True)
class AuditResult:
    file: str
    abs_path: str
    category: str
    explicit_rule: bool
    status: str  # "PASS" | "FAIL"
    metric_mode: str  # "LUFS" | "RMS" | "ERROR"
    measured_loudness: float | None
    target_loudness: float
    min_loudness: float
    max_loudness: float
    true_peak_dbtp: float | None
    max_true_peak_dbtp: float
    duration_sec: float | None
    suggested_gain_db: float | None
    needs_limiter: bool
    reasons: list[str]
    measurement: LoudnessMeasurement | None


def _parse_float(value: str | None) -> float | None:
    if value is None:
        return None
    s = value.strip().lower()
    if not s or s in {"-inf", "inf", "nan", "n/a"}:
        return None
    try:
        parsed = float(s)
    except ValueError:
        return None
    return parsed if math.isfinite(parsed) else None


def require_ffmpeg_tools() -> tuple[str, str]:
    ffmpeg = shutil.which("ffmpeg")
    ffprobe = shutil.which("ffprobe")
    missing = [name for name, path in (("ffmpeg", ffmpeg), ("ffprobe", ffprobe)) if not path]
    if missing:
        raise RuntimeError(
            f"Missing required tool(s) on PATH: {', '.join(missing)}. "
            "Install FFmpeg (e.g. `sudo apt install ffmpeg` or `brew install ffmpeg`)."
        )
    assert ffmpeg is not None and ffprobe is not None
    return ffmpeg, ffprobe


def load_spec(config_path: Path) -> dict[str, Any]:
    with config_path.open("r", encoding="utf-8") as fh:
        data = json.load(fh)
    if "categories" not in data or not isinstance(data["categories"], dict):
        raise ValueError(f"Invalid spec {config_path}: missing 'categories' object.")
    return data


def build_categories(spec: dict[str, Any]) -> dict[str, CategorySpec]:
    categories: dict[str, CategorySpec] = {}
    for name, cfg in spec["categories"].items():
        categories[name] = CategorySpec(
            name=name,
            description=str(cfg.get("description", "")),
            target_lufs=float(cfg["target_lufs"]),
            min_lufs=float(cfg["min_lufs"]),
            max_lufs=float(cfg["max_lufs"]),
            short_clip_target_rms_db=float(cfg["short_clip_target_rms_db"]),
            short_clip_min_rms_db=float(cfg["short_clip_min_rms_db"]),
            short_clip_max_rms_db=float(cfg["short_clip_max_rms_db"]),
            max_true_peak_dbtp=float(cfg["max_true_peak_dbtp"]),
        )
    return categories


def resolve_category(
    rel_posix: str,
    rules: list[dict[str, str]],
    default_category: str,
) -> tuple[str, bool]:
    for rule in rules:
        pattern = rule["pattern"]
        if fnmatch.fnmatch(rel_posix, pattern):
            return rule["category"], True
    return default_category, False


def discover_audio_files(
    audio_root: Path,
    extensions: set[str],
    explicit_paths: list[str],
) -> list[tuple[Path, str]]:
    if explicit_paths:
        results: list[tuple[Path, str]] = []
        for raw in explicit_paths:
            p = Path(raw).resolve()
            if p.is_dir():
                for child in sorted(p.rglob("*")):
                    if child.is_file() and child.suffix.lower() in extensions:
                        rel = _relative_posix(child, audio_root)
                        results.append((child, rel))
            elif p.is_file():
                rel = _relative_posix(p, audio_root)
                results.append((p, rel))
            else:
                raise FileNotFoundError(f"Audio path not found: {raw}")
        return results

    if not audio_root.is_dir():
        raise FileNotFoundError(f"Audio root directory not found: {audio_root}")

    return [
        (p, p.relative_to(audio_root).as_posix())
        for p in sorted(audio_root.rglob("*"))
        if p.is_file() and p.suffix.lower() in extensions
    ]


def _relative_posix(path: Path, audio_root: Path) -> str:
    try:
        return path.resolve().relative_to(audio_root.resolve()).as_posix()
    except ValueError:
        try:
            return path.resolve().relative_to(REPO_ROOT).as_posix()
        except ValueError:
            return path.name


def probe_audio(file_path: Path, ffprobe: str) -> tuple[float, int, int, str, int | None]:
    proc = subprocess.run(
        [
            ffprobe,
            "-v",
            "error",
            "-select_streams",
            "a:0",
            "-show_entries",
            "stream=codec_name,sample_rate,channels,bit_rate:format=duration,bit_rate",
            "-of",
            "json",
            str(file_path),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr.strip() or f"ffprobe failed (exit {proc.returncode})")

    info = json.loads(proc.stdout or "{}")
    streams = info.get("streams") or []
    fmt = info.get("format") or {}
    if not streams:
        raise RuntimeError("No audio stream found in file")

    stream = streams[0]
    duration = _parse_float(str(fmt.get("duration", "")))
    if duration is None:
        duration = _parse_float(str(stream.get("duration", ""))) or 0.0

    sample_rate = int(stream.get("sample_rate") or 44100)
    channels = int(stream.get("channels") or 1)
    codec = str(stream.get("codec_name") or "unknown")
    bit_rate_raw = stream.get("bit_rate") or fmt.get("bit_rate")
    bit_rate = int(bit_rate_raw) if bit_rate_raw and str(bit_rate_raw).isdigit() else None
    return duration, sample_rate, channels, codec, bit_rate


def measure_audio(file_path: Path, ffmpeg: str, ffprobe: str) -> LoudnessMeasurement:
    duration, sample_rate, channels, codec, bit_rate = probe_audio(file_path, ffprobe)

    filter_complex = (
        "asplit=2[a][b];"
        "[a]ebur128=peak=true:framelog=info,volumedetect[o1];"
        "[b]silenceremove=start_periods=1:start_threshold=-50dB:"
        "stop_periods=-1:stop_threshold=-50dB,"
        "astats=measure_perchannel=0:measure_overall=RMS_level[o2]"
    )

    proc = subprocess.run(
        [
            ffmpeg,
            "-hide_banner",
            "-nostats",
            "-i",
            str(file_path),
            "-filter_complex",
            filter_complex,
            "-map",
            "[o1]",
            "-f",
            "null",
            "-",
            "-map",
            "[o2]",
            "-f",
            "null",
            "-",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr.strip().splitlines()[-1] if proc.stderr else "ffmpeg failed")

    stderr = proc.stderr
    return parse_ffmpeg_metrics(
        stderr=stderr,
        duration=duration,
        sample_rate=sample_rate,
        channels=channels,
        codec=codec,
        bit_rate=bit_rate,
    )


def parse_ffmpeg_metrics(
    *,
    stderr: str,
    duration: float,
    sample_rate: int,
    channels: int,
    codec: str,
    bit_rate: int | None,
) -> LoudnessMeasurement:
    m_i = _INTEGRATED_RE.search(stderr)
    m_tp = _TRUE_PEAK_RE.search(stderr)
    m_mean = _MEAN_VOL_RE.search(stderr)
    m_max = _MAX_VOL_RE.search(stderr)
    m_rms = _ASTATS_RMS_RE.search(stderr)

    momentary_vals = [
        v
        for raw in _MOMENTARY_RE.findall(stderr)
        if (v := _parse_float(raw)) is not None and v > -120.0
    ]

    return LoudnessMeasurement(
        duration_sec=duration,
        sample_rate=sample_rate,
        channels=channels,
        codec=codec,
        bit_rate=bit_rate,
        integrated_lufs=_parse_float(m_i.group(1) if m_i else None),
        max_momentary_lufs=max(momentary_vals) if momentary_vals else None,
        true_peak_dbtp=_parse_float(m_tp.group(1) if m_tp else None),
        mean_volume_db=_parse_float(m_mean.group(1) if m_mean else None),
        max_volume_db=_parse_float(m_max.group(1) if m_max else None),
        active_rms_db=_parse_float(m_rms.group(1) if m_rms else None),
    )


def evaluate_measurement(
    *,
    rel_posix: str,
    abs_path: Path,
    category: CategorySpec,
    explicit_rule: bool,
    measurement: LoudnessMeasurement,
    short_clip_threshold_sec: float,
    strict_categories: bool,
) -> AuditResult:
    reasons: list[str] = []

    if strict_categories and not explicit_rule:
        reasons.append(f"uncategorized (fell back to '{category.name}')")

    # Select LUFS when EBU R128 gating produced a valid reading; otherwise RMS for short clips.
    use_lufs = (
        measurement.duration_sec >= short_clip_threshold_sec
        and measurement.integrated_lufs is not None
        and measurement.integrated_lufs > -69.0
    )

    if use_lufs:
        metric_mode = "LUFS"
        measured = measurement.integrated_lufs
        target = category.target_lufs
        lo = category.min_lufs
        hi = category.max_lufs
    else:
        metric_mode = "RMS"
        measured = (
            measurement.active_rms_db
            if measurement.active_rms_db is not None
            else measurement.mean_volume_db
        )
        target = category.short_clip_target_rms_db
        lo = category.short_clip_min_rms_db
        hi = category.short_clip_max_rms_db

    tp = measurement.true_peak_dbtp
    if tp is None or tp <= -70.0:
        reasons.append("audio is silent or below -70 dBTP")
    elif tp > category.max_true_peak_dbtp + 1e-6:
        reasons.append(
            f"true peak {tp:+.1f} dBTP exceeds ceiling {category.max_true_peak_dbtp:+.1f} dBTP"
        )

    if measured is None:
        reasons.append(f"could not measure {metric_mode} loudness")
    else:
        if measured < lo - 1e-6:
            reasons.append(f"too quiet ({measured:.1f} {metric_mode} < {lo:.1f})")
        elif measured > hi + 1e-6:
            reasons.append(f"too loud ({measured:.1f} {metric_mode} > {hi:.1f})")

    suggested_gain = (target - measured) if measured is not None else None
    needs_limiter = bool(
        suggested_gain is not None
        and tp is not None
        and (tp + suggested_gain) > category.max_true_peak_dbtp
    )

    return AuditResult(
        file=rel_posix,
        abs_path=str(abs_path),
        category=category.name,
        explicit_rule=explicit_rule,
        status="PASS" if not reasons else "FAIL",
        metric_mode=metric_mode,
        measured_loudness=measured,
        target_loudness=target,
        min_loudness=lo,
        max_loudness=hi,
        true_peak_dbtp=tp,
        max_true_peak_dbtp=category.max_true_peak_dbtp,
        duration_sec=measurement.duration_sec,
        suggested_gain_db=suggested_gain,
        needs_limiter=needs_limiter,
        reasons=reasons,
        measurement=measurement,
    )


def audit_single_file(
    file_path: Path,
    rel_posix: str,
    categories: dict[str, CategorySpec],
    rules: list[dict[str, str]],
    default_category: str,
    short_clip_threshold_sec: float,
    strict_categories: bool,
    ffmpeg: str,
    ffprobe: str,
) -> AuditResult:
    cat_name, explicit = resolve_category(rel_posix, rules, default_category)
    category = categories[cat_name]
    try:
        measurement = measure_audio(file_path, ffmpeg, ffprobe)
    except Exception as exc:  # noqa: BLE001
        return AuditResult(
            file=rel_posix,
            abs_path=str(file_path),
            category=category.name,
            explicit_rule=explicit,
            status="FAIL",
            metric_mode="ERROR",
            measured_loudness=None,
            target_loudness=category.target_lufs,
            min_loudness=category.min_lufs,
            max_loudness=category.max_lufs,
            true_peak_dbtp=None,
            max_true_peak_dbtp=category.max_true_peak_dbtp,
            duration_sec=None,
            suggested_gain_db=None,
            needs_limiter=False,
            reasons=[f"decode/probe error: {exc}"],
            measurement=None,
        )

    return evaluate_measurement(
        rel_posix=rel_posix,
        abs_path=file_path,
        category=category,
        explicit_rule=explicit,
        measurement=measurement,
        short_clip_threshold_sec=short_clip_threshold_sec,
        strict_categories=strict_categories,
    )


def _codec_encode_args(file_path: Path, m: LoudnessMeasurement) -> list[str]:
    ext = file_path.suffix.lower()
    if ext == ".wav":
        pcm_codec = m.codec if m.codec.startswith("pcm_") else "pcm_s16le"
        return ["-c:a", pcm_codec]
    if ext == ".mp3":
        br = max(128_000, m.bit_rate or 192_000)
        return ["-c:a", "libmp3lame", "-b:a", str(br)]
    if ext == ".ogg":
        return ["-c:a", "libvorbis", "-q:a", "5"]
    if ext == ".flac":
        return ["-c:a", "flac"]
    if ext == ".m4a":
        return ["-c:a", "aac", "-b:a", "192k"]
    if ext == ".opus":
        return ["-c:a", "libopus", "-b:a", "128k"]
    return []


def build_normalization_filter(result: AuditResult) -> tuple[str, str]:
    """Return (ffmpeg_audio_filter, human_description) for a failing AuditResult."""
    assert result.measurement is not None
    m = result.measurement
    ext = Path(result.abs_path).suffix.lower()
    # Lossy codecs (MP3/AAC/Ogg) can add ~0.4-0.7 dB inter-sample overshoot on re-encode;
    # 4x oversampled limiting handles inter-sample peaks cleanly on lossless WAV too.
    is_lossy = ext in {".mp3", ".m4a", ".ogg", ".opus"}
    tp_safety = 0.8 if is_lossy else 0.5
    limiter_db = result.max_true_peak_dbtp - tp_safety
    limiter_linear = min(0.99, max(0.05, 10.0 ** (limiter_db / 20.0)))
    oversample_sr = max(176400, min(192000, m.sample_rate * 4))
    tp_limiter = (
        f"aresample={oversample_sr},"
        f"alimiter=limit={limiter_linear:.4f}:level=false:attack=1:release=40,"
        f"aresample={m.sample_rate}"
    )

    # Prefer loudnorm on long music/ambient tracks (>= 3.0s)
    if (
        result.category in {"music", "ambient"}
        and m.duration_sec >= 3.0
        and result.metric_mode == "LUFS"
    ):
        tp_target = max(-9.0, min(-1.0, result.max_true_peak_dbtp - (0.5 if is_lossy else 0.2)))
        af = (
            f"loudnorm=I={result.target_loudness:.1f}:"
            f"TP={tp_target:.1f}:LRA=7:linear=true"
        )
        return af, f"loudnorm(I={result.target_loudness:.1f} LUFS, TP={tp_target:.1f} dBTP)"

    gain_db = result.suggested_gain_db or 0.0
    # If only peak failed and loudness is already inside target range, trim just enough for peak.
    if (
        result.measured_loudness is not None
        and result.min_loudness <= result.measured_loudness <= result.max_loudness
        and result.true_peak_dbtp is not None
        and result.true_peak_dbtp > result.max_true_peak_dbtp
    ):
        peak_trim = (result.max_true_peak_dbtp - tp_safety) - result.true_peak_dbtp
        # Use pure gain trim if it keeps loudness inside [min, max], otherwise limit peaks.
        if (result.measured_loudness + peak_trim) >= result.min_loudness:
            return f"volume={peak_trim:.2f}dB", f"volume {peak_trim:+.2f} dB (peak trim)"
        return tp_limiter, f"4x true-peak limiter({limiter_db:.1f} dBFS)"

    predicted_peak = (result.true_peak_dbtp or -70.0) + gain_db
    if predicted_peak > limiter_db:
        af = f"volume={gain_db:.2f}dB,{tp_limiter}"
        return af, f"volume {gain_db:+.2f} dB + 4x true-peak limiter({limiter_db:.1f} dBFS)"

    return f"volume={gain_db:.2f}dB", f"volume {gain_db:+.2f} dB"


def normalize_file(
    result: AuditResult,
    *,
    ffmpeg: str,
    apply: bool,
    backup_dir: Path | None,
) -> tuple[bool, str]:
    if result.measurement is None:
        return False, "skipped (measurement error)"

    af, desc = build_normalization_filter(result)
    if not apply:
        return True, f"dry-run: {desc}"

    src = Path(result.abs_path)
    if backup_dir is not None:
        backup_target = backup_dir / result.file
        backup_target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, backup_target)

    encode_args = _codec_encode_args(src, result.measurement)
    fd, tmp_name = tempfile.mkstemp(prefix=".norm_", suffix=src.suffix, dir=src.parent)
    os.close(fd)
    tmp_path = Path(tmp_name)

    try:
        cmd = [
            ffmpeg,
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-i",
            str(src),
            "-af",
            af,
            "-ar",
            str(result.measurement.sample_rate),
            "-ac",
            str(result.measurement.channels),
            *encode_args,
            str(tmp_path),
        ]
        proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if proc.returncode != 0:
            raise RuntimeError(proc.stderr.strip() or f"ffmpeg exited {proc.returncode}")
        os.replace(tmp_path, src)
        return True, f"applied: {desc}"
    except Exception as exc:  # noqa: BLE001
        tmp_path.unlink(missing_ok=True)
        return False, f"failed: {exc}"


def _color(text: str, code: str, use_color: bool) -> str:
    return f"\033[{code}m{text}\033[0m" if use_color else text


def print_table(results: list[AuditResult], use_color: bool, failures_only: bool) -> None:
    shown = [r for r in results if not failures_only or r.status == "FAIL"]
    header = (
        f"{'STATUS':<6} {'CATEGORY':<11} {'FILE':<40} {'DUR':>5} "
        f"{'LOUDNESS':>12} {'TARGET':>12} {'TRUE PK':>9} {'GAIN':>7}  NOTES"
    )
    print(header)
    print("-" * len(header) + "-" * 24)

    for r in shown:
        status_str = _color("PASS", "32", use_color) if r.status == "PASS" else _color("FAIL", "31", use_color)
        # Pad raw status width accounting for ANSI codes
        status_pad = " " * (6 - len(r.status))
        dur = f"{r.duration_sec:4.2f}s" if r.duration_sec is not None else "  n/a"
        loud = (
            f"{r.measured_loudness:6.1f} {r.metric_mode:<4}"
            if r.measured_loudness is not None
            else f"{'n/a':>11}"
        )
        rng = f"[{r.min_loudness:.0f}..{r.max_loudness:.0f}]"
        tp = f"{r.true_peak_dbtp:5.1f}dBTP" if r.true_peak_dbtp is not None else "      n/a"
        gain = f"{r.suggested_gain_db:+5.1f}dB" if r.suggested_gain_db is not None else "    n/a"

        notes: list[str] = list(r.reasons)
        if r.status == "FAIL" and r.needs_limiter:
            notes.append("limiter needed for target")
        if not r.explicit_rule and r.status == "PASS":
            notes.append("default category")

        file_disp = r.file if len(r.file) <= 40 else "..." + r.file[-37:]
        print(
            f"{status_str}{status_pad} {r.category:<11} {file_disp:<40} {dur:>5} "
            f"{loud:>12} {rng:>12} {tp:>9} {gain:>7}  {'; '.join(notes)}"
        )

    total = len(results)
    passed = sum(1 for r in results if r.status == "PASS")
    failed = total - passed
    print()
    summary = f"Audio loudness audit: {passed}/{total} passed, {failed} failed."
    print(_color(summary, "32" if failed == 0 else "31", use_color))
    if failed > 0:
        print(
            "Tip: Preview automatic fixes with "
            "`python3 scripts/check_audio_loudness.py --normalize` "
            "or apply with `--normalize --apply --backup-dir /tmp/audio_backup`."
        )


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Automated ffmpeg loudness and true-peak check for game audio assets."
    )
    parser.add_argument(
        "paths",
        nargs="*",
        help="Optional specific audio files or directories to check (defaults to spec audio_root).",
    )
    parser.add_argument(
        "--config",
        type=Path,
        default=DEFAULT_CONFIG_PATH,
        help=f"Path to loudness spec JSON (default: {DEFAULT_CONFIG_PATH.name}).",
    )
    parser.add_argument(
        "--category",
        help="Filter audit to a single category (e.g. impact_sfx, ui_sfx, voice, music).",
    )
    parser.add_argument(
        "--failures-only",
        action="store_true",
        help="Only display failing files in table output.",
    )
    parser.add_argument(
        "--strict-categories",
        action="store_true",
        help="Fail any audio file that does not match an explicit rule in the spec.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        dest="json_output",
        help="Emit machine-readable JSON report instead of a human table.",
    )
    parser.add_argument(
        "--no-color",
        action="store_true",
        help="Disable ANSI color output.",
    )
    parser.add_argument(
        "--normalize",
        action="store_true",
        help="Compute (dry-run) or apply ffmpeg loudness normalization to failing files.",
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="Actually rewrite failing files on disk (must be combined with --normalize).",
    )
    parser.add_argument(
        "--backup-dir",
        type=Path,
        default=None,
        help="Optional directory to save copies of original files before --normalize --apply.",
    )
    parser.add_argument(
        "--workers",
        type=int,
        default=min(8, max(1, os.cpu_count() or 4)),
        help="Parallel ffmpeg worker count (default: up to 8).",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)

    if args.apply and not args.normalize:
        print("ERROR: --apply can only be used together with --normalize.", file=sys.stderr)
        return 2

    try:
        ffmpeg, ffprobe = require_ffmpeg_tools()
        spec = load_spec(args.config)
        categories = build_categories(spec)
    except Exception as exc:  # noqa: BLE001
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    if args.category and args.category not in categories:
        valid = ", ".join(sorted(categories))
        print(f"ERROR: Unknown category '{args.category}'. Valid: {valid}", file=sys.stderr)
        return 2

    audio_root = (REPO_ROOT / spec.get("audio_root", "app/assets/audio")).resolve()
    extensions = {e.lower() for e in spec.get("extensions", [".wav", ".mp3", ".ogg"])}
    rules: list[dict[str, str]] = list(spec.get("rules", []))
    default_category = str(spec.get("default_category", "ui_sfx"))
    short_threshold = float(spec.get("short_clip_threshold_sec", 0.45))

    try:
        files = discover_audio_files(audio_root, extensions, args.paths)
    except FileNotFoundError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    if not files:
        print("No audio files found to check.")
        return 0

    def _run_one(item: tuple[Path, str]) -> AuditResult:
        return audit_single_file(
            file_path=item[0],
            rel_posix=item[1],
            categories=categories,
            rules=rules,
            default_category=default_category,
            short_clip_threshold_sec=short_threshold,
            strict_categories=args.strict_categories,
            ffmpeg=ffmpeg,
            ffprobe=ffprobe,
        )

    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        results = list(pool.map(_run_one, files))

    if args.category:
        results = [r for r in results if r.category == args.category]

    norm_actions: list[dict[str, Any]] = []
    if args.normalize:
        failing = [r for r in results if r.status == "FAIL"]
        for r in failing:
            ok, detail = normalize_file(
                r,
                ffmpeg=ffmpeg,
                apply=args.apply,
                backup_dir=args.backup_dir,
            )
            norm_actions.append({"file": r.file, "ok": ok, "detail": detail})

        if args.apply and failing:
            # Re-measure modified files so the final report reflects post-normalization state.
            with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
                re_items = [(Path(r.abs_path), r.file) for r in results]
                results = list(pool.map(_run_one, re_items))

    failed_count = sum(1 for r in results if r.status == "FAIL")

    if args.json_output:
        payload = {
            "spec": str(args.config),
            "summary": {
                "total": len(results),
                "passed": len(results) - failed_count,
                "failed": failed_count,
            },
            "results": [asdict(r) for r in results],
        }
        if norm_actions:
            payload["normalization"] = norm_actions
        print(json.dumps(payload, indent=2))
    else:
        use_color = sys.stdout.isatty() and not args.no_color
        print_table(results, use_color=use_color, failures_only=args.failures_only)
        if norm_actions:
            mode = "Applied normalization" if args.apply else "Normalization dry-run plan"
            print(f"\n{mode}:")
            for act in norm_actions:
                marker = "OK" if act["ok"] else "ERR"
                print(f"  [{marker}] {act['file']}: {act['detail']}")

    return 0 if failed_count == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
