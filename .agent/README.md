# GoHackMe Agent Customizations (`.agent/`)

This directory configures Antigravity workspace customizations for **GoHackMe** — pairing hierarchical `AGENTS.md` invariants with progressive-disclosure skills, executable verification scripts, and a lifecycle safety hook.

## Directory Layout

```text
GoHackMe_Flutter/
├── AGENTS.md                           # Root monorepo invariants (always active)
├── packages/go_engine/AGENTS.md        # Pure-Dart engine invariants (scoped)
├── server/AGENTS.md                    # Authoritative Shelf WS server invariants (scoped)
├── app/AGENTS.md                       # Flutter UI/perf/Riverpod invariants (scoped)
└── .agent/
    ├── README.md                       # This index
    ├── hooks.json                      # Lifecycle hook configuration (PreToolUse guard)
    ├── hooks/
    │   └── privacy_secret_guard.py     # Blocks secret writes & forbidden telemetry/geo/CDN calls
    └── skills/
        ├── go-engine-dev/              # Pure-Dart rules, attacks, bot AI, wire protocol
        ├── wired-server-hardening/     # Shelf WS/HTTP security, room lifecycle, Docker
        ├── flutter-ui-performance/     # Cyberpunk UI, 0-FPS power-save, audio, i18n, a11y
        ├── monorepo-quality-gate/      # CI parity script + test harness conventions
        └── privacy-and-release/        # Zero-Data privacy audit script + store/AppImage release
```

## How Customizations Load

1. **Hierarchical Rules (`AGENTS.md`)**: Automatically loaded from the current working directory up to the repository root. Keep each file concise and strictly scoped to non-negotiable invariants (never volatile numbers or sprint changelogs).
2. **Progressive-Disclosure Skills (`.agent/skills/*/SKILL.md`)**: Only skill names and descriptions are injected at session start. Full workflows and linked `references/` load on demand when a task matches the skill's description.
3. **Lifecycle Hooks (`.agent/hooks.json`)**:
   - `privacy-and-secret-guard` (`enabled: true`): Runs before `write_file` / `edit_file` to block writing signing keystores/secrets, re-introducing forbidden third-party telemetry/geolocation APIs, enabling `GoogleFonts` runtime CDN fetching, or hardcoding production server URLs.

## Quick Manual Commands

```bash
# Run full CI-equivalent analyze + test gate across all 3 packages
bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh

# Run Zero-Data Privacy & secret hygiene audit
bash .agent/skills/privacy-and-release/scripts/privacy_audit.sh
```
