#!/usr/bin/env python3
"""Unit and integration tests for scripts/check_audio_loudness.py.

Uses real FFmpeg-generated synthetic WAV fixtures in temporary directories so
the measurement, threshold evaluation, short-clip RMS fallback, strict category
checks, JSON output, and normalization pipeline are verified end-to-end.

Run with:
  python3 -m unittest scripts/test_check_audio_loudness.py -v
"""

from __future__ import annotations

import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import check_audio_loudness as cal  # noqa: E402


def _generate_tone(path: Path, *, duration: float, volume_db: float, freq: int = 1000) -> None:
    """Generate a deterministic stereo 44.1 kHz sine tone with peak at `volume_db` dBFS.

    A stereo 1 kHz sine wave with peak `P` dBFS has:
      - true peak ≈ P dBTP
      - active RMS ≈ P - 3.0 dBFS
      - EBU R128 integrated loudness ≈ P - 0.7 LUFS (two correlated channels sum +3 dB)
    """
    ffmpeg = shutil.which("ffmpeg")
    assert ffmpeg is not None, "ffmpeg must be installed to run audio loudness tests"
    path.parent.mkdir(parents=True, exist_ok=True)
    cmd = [
        ffmpeg,
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-f",
        "lavfi",
        "-i",
        f"aevalsrc=sin(2*PI*{freq}*t)|sin(2*PI*{freq}*t):s=44100:d={duration}",
        "-af",
        f"volume={volume_db}dB",
        str(path),
    ]
    subprocess.run(cmd, check=True)


def _generate_silence(path: Path, *, duration: float = 0.6) -> None:
    ffmpeg = shutil.which("ffmpeg")
    assert ffmpeg is not None
    path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            ffmpeg,
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            f"anullsrc=r=44100:cl=stereo:d={duration}",
            str(path),
        ],
        check=True,
    )


class AudioLoudnessSpecTests(unittest.TestCase):
    def test_repo_spec_loads_and_maps_all_repo_assets(self) -> None:
        spec = cal.load_spec(cal.DEFAULT_CONFIG_PATH)
        categories = cal.build_categories(spec)
        rules = spec["rules"]
        default_cat = spec["default_category"]
        audio_root = (cal.REPO_ROOT / spec["audio_root"]).resolve()
        extensions = {e.lower() for e in spec["extensions"]}

        files = cal.discover_audio_files(audio_root, extensions, [])
        self.assertGreater(len(files), 0, "Expected audio assets in app/assets/audio/")

        for _, rel_posix in files:
            cat_name, explicit = cal.resolve_category(rel_posix, rules, default_cat)
            self.assertIn(cat_name, categories)
            self.assertTrue(
                explicit,
                f"Asset '{rel_posix}' does not match an explicit rule in audio_loudness_spec.json",
            )


class AudioLoudnessEndToEndTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.audio_dir = self.root / "audio"
        self.audio_dir.mkdir()

        spec = cal.load_spec(cal.DEFAULT_CONFIG_PATH)
        spec["audio_root"] = str(self.audio_dir)
        self.spec_path = self.root / "spec.json"
        self.spec_path.write_text(json.dumps(spec), encoding="utf-8")

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def _run_cli(self, *extra_args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                sys.executable,
                str(SCRIPT_DIR / "check_audio_loudness.py"),
                "--config",
                str(self.spec_path),
                *extra_args,
            ],
            capture_output=True,
            text=True,
            check=False,
        )

    def test_valid_files_pass_across_lufs_and_short_rms(self) -> None:
        # Stereo 1 kHz sine at -25.3 dB peak ≈ -26.0 LUFS (impact_sfx target)
        _generate_tone(self.audio_dir / "atk_good.wav", duration=1.0, volume_db=-25.3)
        # Short clip (< 0.45s) uses active RMS fallback; -28.0 dB peak ≈ -31.0 dB RMS (ui_sfx target)
        _generate_tone(self.audio_dir / "menu_select.wav", duration=0.12, volume_db=-28.0)
        # Music track at -31.3 dB peak ≈ -32.0 LUFS (music target)
        _generate_tone(self.audio_dir / "music" / "bgm_match.wav", duration=1.5, volume_db=-31.3)

        proc = self._run_cli("--strict-categories", "--json")
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        report = json.loads(proc.stdout)
        self.assertEqual(report["summary"], {"total": 3, "passed": 3, "failed": 0})

        modes = {item["file"]: item["metric_mode"] for item in report["results"]}
        self.assertEqual(modes["atk_good.wav"], "LUFS")
        self.assertEqual(modes["menu_select.wav"], "RMS")
        self.assertEqual(modes["music/bgm_match.wav"], "LUFS")

    def test_detects_too_loud_too_quiet_hot_peak_and_silence(self) -> None:
        # Too loud & clipping risk (0 dB peak ≈ -3 LUFS)
        _generate_tone(self.audio_dir / "atk_hot.wav", duration=0.8, volume_db=-0.2)
        # Too quiet (-45 dB peak ≈ -45.7 LUFS)
        _generate_tone(self.audio_dir / "atk_quiet.wav", duration=0.8, volume_db=-45.0)
        # Digital silence
        _generate_silence(self.audio_dir / "connect.wav", duration=0.6)

        proc = self._run_cli("--json")
        self.assertEqual(proc.returncode, 1)
        report = json.loads(proc.stdout)
        self.assertEqual(report["summary"]["failed"], 3)

        by_file = {item["file"]: item for item in report["results"]}
        self.assertTrue(any("true peak" in r for r in by_file["atk_hot.wav"]["reasons"]))
        self.assertTrue(any("too loud" in r for r in by_file["atk_hot.wav"]["reasons"]))
        self.assertTrue(any("too quiet" in r for r in by_file["atk_quiet.wav"]["reasons"]))
        self.assertTrue(any("silent" in r for r in by_file["connect.wav"]["reasons"]))

    def test_strict_categories_flags_uncategorized_file(self) -> None:
        _generate_tone(self.audio_dir / "mystery_sound.wav", duration=0.8, volume_db=-31.3)

        non_strict = self._run_cli("--json")
        self.assertEqual(non_strict.returncode, 0)

        strict = self._run_cli("--strict-categories", "--json")
        self.assertEqual(strict.returncode, 1)
        report = json.loads(strict.stdout)
        self.assertTrue(
            any("uncategorized" in r for r in report["results"][0]["reasons"])
        )

    def test_normalize_dry_run_does_not_modify_and_apply_fixes_failures(self) -> None:
        hot = self.audio_dir / "atk_hot.wav"
        quiet = self.audio_dir / "menu_select.wav"
        short_loud = self.audio_dir / "pass_turn.wav"
        _generate_tone(hot, duration=0.8, volume_db=-0.2)
        _generate_tone(quiet, duration=0.8, volume_db=-45.0)
        _generate_tone(short_loud, duration=0.15, volume_db=-3.0)

        hot_bytes_before = hot.read_bytes()

        # Dry-run must leave files untouched
        dry = self._run_cli("--normalize", "--json")
        self.assertEqual(dry.returncode, 1)
        self.assertEqual(hot.read_bytes(), hot_bytes_before)

        # Apply with backup must fix all 3 files cleanly and preserve backups
        backup_dir = self.root / "backups"
        applied = self._run_cli(
            "--normalize",
            "--apply",
            "--backup-dir",
            str(backup_dir),
            "--json",
        )
        self.assertEqual(applied.returncode, 0, applied.stdout + applied.stderr)
        report = json.loads(applied.stdout)
        self.assertEqual(report["summary"], {"total": 3, "passed": 3, "failed": 0})
        self.assertEqual((backup_dir / "atk_hot.wav").read_bytes(), hot_bytes_before)


if __name__ == "__main__":
    unittest.main()
