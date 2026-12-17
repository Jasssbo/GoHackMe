# GoHackMe Agent Customizations (`.agent/`)

This directory holds the agent setup for **GoHackMe**: hierarchical `AGENTS.md` invariants, progressive-disclosure skills, runnable verification scripts, and a privacy/secret guard hook. The same files serve **Antigravity** (native `.agent/` layout) and **Claude Code** (through `.claude/`). There is one copy of everything.

## Layout

```text
GoHackMe_Flutter/
├── AGENTS.md                           # Root monorepo invariants (always loaded)
├── packages/go_engine/AGENTS.md        # Pure-Dart engine invariants (scoped)
├── server/AGENTS.md                    # Authoritative Shelf WS server invariants (scoped)
├── app/AGENTS.md                       # Flutter UI/perf/Riverpod invariants (scoped)
├── .claude/
│   ├── settings.json                   # Claude Code: registers the guard as a PreToolUse hook
│   └── skills -> ../.agent/skills      # Claude Code: symlink, same skills
└── .agent/
    ├── README.md                       # This index
    ├── hooks.json                      # Antigravity: registers the guard as a PreToolUse hook
    ├── hooks/
    │   ├── privacy_secret_guard.py     # Guard; understands both agents' payloads
    │   └── privacy_patterns.json       # Forbidden paths/tokens, shared with privacy_audit.sh
    └── skills/
        ├── go-engine-dev/              # Engine procedures + rules/attack/protocol reference
        ├── wired-server-hardening/     # Server procedures + guard-limit checklist
        ├── flutter-ui-performance/     # UI procedures + tokens/perf/audio reference
        ├── monorepo-quality-gate/      # verify_all.sh (CI parity) + test-harness conventions
        └── privacy-and-release/        # privacy_audit.sh + version sync + release checklist
```

## Where each kind of content lives

Each fact has exactly one home. Other files link to it rather than restating it, which keeps the docs from drifting apart.

| Layer | Holds | Loaded |
|---|---|---|
| `AGENTS.md` (root, then scoped) | Non-negotiable invariants. No volatile numbers, no changelog. | Always, from the working directory up to the repo root |
| `skills/*/SKILL.md` | Procedures: what to do, in which order, and which files to touch | Name and description at session start; body when a task matches |
| `skills/*/references/` | Facts and tables: limits, tokens, formulas, wire contract | On demand, from the skill |
| `skills/*/scripts/` | Executable checks, the same ones CI runs | When invoked |

When code changes a fact, update its single home in the same change (root `AGENTS.md` §6).

## The guard hook

`privacy_secret_guard.py` runs before every agent file write or edit. It blocks:
- writes to signing keys, `key.properties`, `.env*`, `secrets.dart` and Firebase configs (`*.template` files are allowed);
- forbidden telemetry, ad SDKs, IP-geolocation APIs or runtime CDN font fetching in runtime code and pubspecs;
- hardcoded `*.onrender.com` URLs in `app/lib/`.

The patterns live in `hooks/privacy_patterns.json` and `privacy_audit.sh` enforces the same list in CI. The hook fails open on unreadable input, and CI is the backstop. To smoke-test it:

```bash
echo '{"tool_name":"Write","tool_input":{"file_path":"app/lib/x.dart","content":"ipapi.co"}}' \
  | python3 .agent/hooks/privacy_secret_guard.py   # → permissionDecision: deny
```

## Quick commands

```bash
bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh      # full CI-equivalent gate
bash .agent/skills/privacy-and-release/scripts/privacy_audit.sh     # privacy & version audit only
```
