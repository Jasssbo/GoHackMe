#!/usr/bin/env python3
"""PreToolUse guard for GoHackMe agent file writes/edits.

Enforces non-negotiable repository invariants before an agent writes a file:
1. Secret hygiene: blocks creating or editing signing keys, key.properties,
   .env files, secrets.dart, or Firebase config files.
2. Zero-Data Privacy Protocol: blocks introducing third-party telemetry, ad SDKs,
   external IP geolocation APIs, runtime CDN font fetching, or hardcoded
   production server URLs into runtime source / build manifests.

Patterns come from privacy_patterns.json (shared with privacy_audit.sh, which
enforces the same rules in CI).

Two hook payloads are understood:
- Antigravity (.agent/hooks.json): {"toolCall": {"args": {...}}, "cwd": ...}
  answered with {"decision": "allow" | "deny", "reason": ...}.
- Claude Code (.claude/settings.json): {"tool_name": ..., "tool_input": {...}}
  answered with hookSpecificOutput.permissionDecision = "deny" (silent allow).

The guard fails open on unreadable input; CI's privacy_audit.sh is the backstop.
"""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

HOOK_DIR = Path(__file__).resolve().parent
REPO_ROOT = HOOK_DIR.parents[1]
PATTERNS_FILE = HOOK_DIR / "privacy_patterns.json"
BLOCK_COMMENT_RE = re.compile(r"/\*.*?\*/", re.DOTALL)


def load_patterns() -> dict:
    data = json.loads(PATTERNS_FILE.read_text(encoding="utf-8"))
    return {
        "secret_paths": [re.compile(p, re.IGNORECASE) for p in data["secret_paths"]],
        "runtime_roots": tuple(data["runtime_code_roots"]),
        "runtime_manifests": tuple(data["runtime_manifests"]),
        "tokens": [
            (re.compile(t["pattern"], re.IGNORECASE), t["message"])
            for t in data["forbidden_runtime_tokens"]
        ],
        "server_url": re.compile(data["hardcoded_server_url"], re.IGNORECASE),
    }


class Responder:
    """Formats allow/deny for whichever agent invoked the hook."""

    def __init__(self, claude_code: bool) -> None:
        self.claude_code = claude_code

    def allow(self) -> None:
        if not self.claude_code:
            print(json.dumps({"decision": "allow"}))
        sys.exit(0)

    def deny(self, reason: str) -> None:
        if self.claude_code:
            print(json.dumps({
                "hookSpecificOutput": {
                    "hookEventName": "PreToolUse",
                    "permissionDecision": "deny",
                    "permissionDecisionReason": reason,
                }
            }))
        else:
            print(json.dumps({"decision": "deny", "reason": reason}))
        sys.exit(0)


def normalize_path(raw_path: str, cwd: str) -> str:
    candidate = Path(raw_path)
    if not candidate.is_absolute():
        candidate = Path(cwd) / candidate
    resolved = candidate.resolve()
    try:
        return resolved.relative_to(REPO_ROOT).as_posix()
    except ValueError:
        return resolved.as_posix()


def _collect(source: dict, keys: tuple[str, ...], parts: list[str]) -> None:
    for key in keys:
        val = source.get(key)
        if isinstance(val, str) and val:
            parts.append(val)


def extract_target(payload: dict) -> tuple[bool, str, str]:
    """Returns (is_claude_code, raw_path, written_content)."""
    parts: list[str] = []
    if isinstance(payload.get("tool_input"), dict):
        args = payload["tool_input"]
        raw_path = args.get("file_path") or args.get("notebook_path") or ""
        _collect(args, ("content", "new_string", "new_source"), parts)
        for item in args.get("edits") or []:
            if isinstance(item, dict):
                _collect(item, ("new_string",), parts)
        return True, raw_path, "\n".join(parts)

    args = (payload.get("toolCall") or {}).get("args") or {}
    raw_path = (
        args.get("Path") or args.get("path")
        or args.get("TargetFile") or args.get("target_file") or ""
    )
    _collect(args, ("Content", "CodeContent", "Replacement", "ReplacementContent"), parts)
    for list_key in ("Edits", "ReplacementChunks"):
        for item in args.get(list_key) or []:
            if isinstance(item, dict):
                _collect(item, ("Replacement", "ReplacementContent"), parts)
    return False, raw_path, "\n".join(parts)


def strip_comments(content: str) -> str:
    without_blocks = BLOCK_COMMENT_RE.sub("", content)
    return "\n".join(
        line for line in without_blocks.splitlines()
        if not line.lstrip().startswith("//")
    )


def main() -> None:
    try:
        payload = json.load(sys.stdin)
        if not isinstance(payload, dict):
            raise ValueError("payload is not an object")
    except Exception:
        Responder(claude_code=False).allow()

    claude_code, raw_path, content = extract_target(payload)
    respond = Responder(claude_code)

    if not raw_path or not isinstance(raw_path, str):
        respond.allow()

    try:
        patterns = load_patterns()
    except Exception as exc:  # noqa: BLE001 - never wedge the agent on a bad config
        print(f"privacy_secret_guard: cannot load {PATTERNS_FILE}: {exc}", file=sys.stderr)
        respond.allow()

    cwd = payload.get("cwd") or os.getcwd()
    rel_path = normalize_path(raw_path, cwd)

    # 1. Secret file guard (explicit *.template files are allowed)
    if not rel_path.endswith(".template"):
        for pattern in patterns["secret_paths"]:
            if pattern.search(rel_path):
                respond.deny(
                    f"Blocked write to sensitive secret file '{rel_path}'. "
                    "Secrets and signing credentials must never be committed or written by the agent."
                )

    if not content:
        respond.allow()

    # 2. Zero-Data Privacy guard on runtime code & manifests
    if rel_path.startswith(patterns["runtime_roots"]) or rel_path.endswith(patterns["runtime_manifests"]):
        for pattern, message in patterns["tokens"]:
            if pattern.search(content):
                respond.deny(
                    f"{message} violates the Zero-Data Privacy Protocol (detected in '{rel_path}')."
                )

    # 3. Hardcoded production server URL guard across all of app/lib/
    if rel_path.startswith("app/lib/") and patterns["server_url"].search(strip_comments(content)):
        respond.deny(
            f"Do not hardcode a production Render URL in '{rel_path}'. "
            "Inject WIRED_SERVER_URL via --dart-define."
        )

    respond.allow()


if __name__ == "__main__":
    main()
