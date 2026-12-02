#!/usr/bin/env python3
"""Antigravity PreToolUse hook for GoHackMe.

Enforces non-negotiable repository invariants before write_file / edit_file:
1. Secret hygiene: blocks creating or editing signing keys, key.properties,
   .env files, secrets.dart, or Firebase config files.
2. Zero-Data Privacy Protocol: blocks introducing third-party telemetry, ad SDKs,
   external IP geolocation APIs, runtime CDN font fetching, or hardcoded
   production server URLs into runtime source / build manifests.
"""

from __future__ import annotations

import json
import os
import re
import sys

FORBIDDEN_SECRET_PATTERNS = [
    re.compile(r"(^|/)key\.properties$", re.IGNORECASE),
    re.compile(r"\.(keystore|jks)$", re.IGNORECASE),
    re.compile(r"(^|/)\.env(\.[^/]+)?$", re.IGNORECASE),
    re.compile(r"(^|/)secrets\.dart$", re.IGNORECASE),
    re.compile(r"(^|/)google-services\.json$", re.IGNORECASE),
    re.compile(r"(^|/)GoogleService-Info\.plist$", re.IGNORECASE),
]

RUNTIME_CODE_ROOTS = (
    "app/lib/",
    "app/android/",
    "app/ios/",
    "server/lib/",
    "server/bin/",
    "packages/go_engine/lib/",
)

RUNTIME_MANIFEST_SUFFIXES = (
    "app/pubspec.yaml",
    "server/pubspec.yaml",
    "packages/go_engine/pubspec.yaml",
)

FORBIDDEN_PRIVACY_TOKENS = [
    (re.compile(r"ipapi\.co", re.IGNORECASE), "External IP geolocation API (ipapi.co) violates Zero-Data Privacy Protocol"),
    (re.compile(r"ip-api\.com", re.IGNORECASE), "External IP geolocation API (ip-api.com) violates Zero-Data Privacy Protocol"),
    (re.compile(r"firebase_analytics|firebase_crashlytics|firebase-analytics|firebase-crashlytics", re.IGNORECASE), "Third-party telemetry SDK violates Zero-Data Privacy Protocol"),
    (re.compile(r"google_mobile_ads|play-services-ads|facebook_app_events|appsflyer", re.IGNORECASE), "Advertising/tracking SDK violates Zero-Data Privacy Protocol"),
    (re.compile(r"allowRuntimeFetching\s*=\s*true", re.IGNORECASE), "Enabling GoogleFonts runtime CDN fetching violates Zero-Data Privacy Protocol"),
]

HARDCODED_RENDER_URL = re.compile(r"https?://[A-Za-z0-9\-]+\.onrender\.com", re.IGNORECASE)


def allow() -> None:
    print(json.dumps({"decision": "allow"}))
    sys.exit(0)


def deny(reason: str) -> None:
    print(json.dumps({"decision": "deny", "reason": reason}))
    sys.exit(0)


def normalize_path(raw_path: str, cwd: str) -> str:
    norm = raw_path.replace("\\", "/")
    cwd_norm = cwd.replace("\\", "/").rstrip("/")
    if cwd_norm and norm.startswith(cwd_norm + "/"):
        return norm[len(cwd_norm) + 1 :]
    return norm.lstrip("./")


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        allow()

    tool_call = payload.get("toolCall") or {}
    args = tool_call.get("args") or {}
    cwd = payload.get("cwd") or os.getcwd()

    raw_path = args.get("Path") or args.get("path") or ""
    if not raw_path:
        allow()

    rel_path = normalize_path(raw_path, cwd)

    # 1. Secret file guard (allow explicit *.template files)
    if not rel_path.endswith(".template"):
        for pattern in FORBIDDEN_SECRET_PATTERNS:
            if pattern.search(rel_path):
                deny(
                    f"Blocked write to sensitive secret file '{rel_path}'. "
                    "Secrets and signing credentials must never be committed or written by the agent."
                )

    content = args.get("Content") or args.get("Replacement") or ""
    if not content:
        allow()

    is_runtime_code = rel_path.startswith(RUNTIME_CODE_ROOTS) or rel_path.endswith(RUNTIME_MANIFEST_SUFFIXES)

    # 2. Zero-Data Privacy guard on runtime code & manifests
    if is_runtime_code:
        for pattern, message in FORBIDDEN_PRIVACY_TOKENS:
            if pattern.search(content):
                deny(f"{message} (detected in '{rel_path}').")

    # 3. Hardcoded production server URL guard in AppConfig
    if rel_path.endswith("app/lib/core/config/app_config.dart"):
        # Only inspect non-comment lines so doc-comment examples stay allowed
        code_lines = [
            line for line in content.splitlines()
            if not line.lstrip().startswith("//")
        ]
        if HARDCODED_RENDER_URL.search("\n".join(code_lines)):
            deny(
                "Do not hardcode a production Render URL in app_config.dart. "
                "Inject WIRED_SERVER_URL via --dart-define."
            )

    allow()


if __name__ == "__main__":
    main()
