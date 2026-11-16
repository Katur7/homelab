# Milestone 32: Summary — Agent Workflow Speedups & Repo Ergonomics

## What Changed
- Installed host CLI packages via `apt`: `ripgrep` (`13.0.0`), `fd-find` (`8.6.0`, symlinked to `~/.local/bin/fd`), and `python3-pil` (`9.4.0`).
- Added `AGENTS.md` at repository root referencing `@AI_INSTRUCTIONS.md` (mirroring `CLAUDE.md`).
- Updated `AI_INSTRUCTIONS.md` with Rule 7 under Technical Rules requiring `git grep` or `rg` (`.gitignore`-aware) and prohibiting bare recursive `grep -r` / `find` over repo root, `services/`, or `infrastructure/`.
- Updated `ARCHITECTURE.md` with a **Service & Domain Index** table mapping all active `*.pippinn.me` and `*.internal.pippinn.me` hostnames to their service directories, access modes, and notes.
- Added `.claude/skills/add-recipe/SKILL.md` (exposed under `.agents/skills/add-recipe/SKILL.md`) documenting Flatnotes (`recipes.pippinn.me`) API usage (`POST /api/notes`), Icelandic markdown formatting, and tags.

## Why
Unfiltered `grep -rn` fallback when `rg` was absent traversed gitignored runtime directories (`services/*/data/`, `infrastructure/dns/config/`, caches, databases), causing ~12-minute I/O stalls during routine lookups. Adding `rg`/`fd`, explicit search guardrails, a universal `AGENTS.md`, a domain-to-service index, and a dedicated `add-recipe` skill reduces discovery to milliseconds (`rg "recipes\.pippinn\.me"` verified in `0.011s`).

## New Secrets / Variables
None.

## Architecture / global.env Updates Needed
- `ARCHITECTURE.md` updated as part of this milestone with the Service & Domain Index table.
- `global.env`: no updates needed.
