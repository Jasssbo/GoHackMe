#!/usr/bin/env bash
# Runs the CI-equivalent gate (.github/workflows/ci.yml) across the GoHackMe
# monorepo: privacy & version hygiene -> audio loudness -> go_engine -> server
# -> app. Dart/Flutter analysis is fatal on infos.
#
# Usage:
#   bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh
#   bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh --skip-pub-get
#   bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh --package engine

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../.." && pwd)"

SKIP_PUB_GET=false
TARGET="all"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-pub-get)
      SKIP_PUB_GET=true
      shift
      ;;
    --package)
      TARGET="${2:-}"
      if [[ -z "${TARGET}" ]]; then
        echo "ERROR: --package requires a value (all|privacy|audio|engine|server|app)" >&2
        exit 2
      fi
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [--skip-pub-get] [--package all|privacy|audio|engine|server|app]"
      exit 0
      ;;
    *)
      echo "ERROR: Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    # Auto-discover Flutter SDK from app/android/local.properties if present.
    local props="${REPO_ROOT}/app/android/local.properties"
    if [[ -f "${props}" ]]; then
      local sdk_path
      sdk_path="$(grep -E '^flutter\.sdk=' "${props}" | cut -d'=' -f2- | tr -d '\r')"
      if [[ -n "${sdk_path}" && -d "${sdk_path}/bin" ]]; then
        export PATH="${sdk_path}/bin:${PATH}"
      fi
    fi
  fi
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "ERROR: Required command '$1' not found on PATH." >&2
    echo "Hint: Add your Flutter/Dart SDK bin directory to PATH and retry." >&2
    exit 127
  fi
}

run_privacy() {
  require_cmd python3
  echo "==> [1/5] privacy & release hygiene audit + version-bump tests"
  bash "${REPO_ROOT}/.agent/skills/privacy-and-release/scripts/privacy_audit.sh"
  bash "${REPO_ROOT}/scripts/test_bump_version.sh"
}

run_audio() {
  require_cmd python3
  require_cmd ffmpeg
  require_cmd ffprobe
  echo "==> [2/5] audio loudness & true-peak audit"
  python3 "${REPO_ROOT}/scripts/check_audio_loudness.py" --strict-categories
  python3 -m unittest "${REPO_ROOT}/scripts/test_check_audio_loudness.py" -v
}

run_engine() {
  require_cmd dart
  echo "==> [3/5] packages/go_engine: purity check, analyze & test"
  if grep -rnE "(import|export)[[:space:]]+['\"](dart:(io|ui)|package:flutter/)" "${REPO_ROOT}/packages/go_engine/lib/"; then
    echo "ERROR: packages/go_engine/lib/ must remain 100% pure Dart (no dart:io, dart:ui, or package:flutter imports)." >&2
    exit 1
  fi
  pushd "${REPO_ROOT}/packages/go_engine" >/dev/null
  if [[ "${SKIP_PUB_GET}" == "false" ]]; then
    dart pub get
  fi
  dart analyze --fatal-infos
  dart test
  popd >/dev/null
}

run_server() {
  require_cmd dart
  echo "==> [4/5] server: analyze, test & AOT compile"
  pushd "${REPO_ROOT}/server" >/dev/null
  if [[ "${SKIP_PUB_GET}" == "false" ]]; then
    dart pub get
  fi
  dart analyze --fatal-infos
  dart test --reporter=expanded
  local tmp_bin
  tmp_bin="$(mktemp)"
  dart compile exe bin/server.dart -o "${tmp_bin}"
  rm -f "${tmp_bin}"
  popd >/dev/null
}

run_app() {
  require_cmd flutter
  echo "==> [5/5] app: analyze & test"
  pushd "${REPO_ROOT}/app" >/dev/null
  if [[ "${SKIP_PUB_GET}" == "false" ]]; then
    flutter pub get
  fi
  flutter analyze --fatal-infos
  flutter test
  popd >/dev/null
}

case "${TARGET}" in
  all)
    run_privacy
    run_audio
    run_engine
    run_server
    run_app
    ;;
  privacy)
    run_privacy
    ;;
  audio)
    run_audio
    ;;
  engine)
    run_engine
    ;;
  server)
    run_server
    ;;
  app)
    run_app
    ;;
  *)
    echo "ERROR: Invalid --package value '${TARGET}' (expected: all|privacy|audio|engine|server|app)" >&2
    exit 2
    ;;
esac

echo "PASS: All requested GoHackMe quality gates succeeded."
