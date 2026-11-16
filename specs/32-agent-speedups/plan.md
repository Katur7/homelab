# Milestone 32: Agent Workflow Speedups & Repo Ergonomics

## 📌 Context & Objectives

During routine agent operations in `/home/grimur/homelab` (e.g., adding a recipe to `recipes.pippinn.me`), discovery took ~12+ minutes because:
1. `ripgrep` (`rg`) and `fd` were not installed, causing fallback to `grep -rn` across gitignored runtime directories (`services/*/data/`, `infrastructure/dns/config/`, `services/immich/database/`, etc.).
2. No `AGENTS.md` existed at repo root, so non-Claude harnesses did not automatically load `AI_INSTRUCTIONS.md`.
3. `ARCHITECTURE.md` lacked a consolidated domain → service → compose/data directory lookup table (e.g., `recipes.pippinn.me` → `services/flatnotes`), forcing multi-step discovery.
4. Recurring personal tasks like adding recipes to Flatnotes had no dedicated skill under `.claude/skills/` (`.agents/skills/`).

Objectives:
1. Install `ripgrep` and `fd-find` on the NAS host (plus optional `python3-pil` for image attachment handling).
2. Add `AGENTS.md` at repo root referencing `AI_INSTRUCTIONS.md` (mirroring `CLAUDE.md`).
3. Add explicit repo-search guardrails to `AI_INSTRUCTIONS.md` (`git grep` / `rg` only; never bare `grep -r` or `find` over runtime state directories).
4. Add a concise Service & Domain Index table to `ARCHITECTURE.md` mapping every routed hostname to its compose folder, access tier, and key interface/API.
5. Create `.claude/skills/add-recipe/SKILL.md` for one-shot recipe creation in Flatnotes (`recipes.pippinn.me`).

---

## 🛠️ Architecture & Decisions

### 1. Host CLI Tooling (NAS `pippinn`)
- Install Debian packages on the host:
  ```bash
  sudo apt update && sudo apt install -y ripgrep fd-find python3-pil
  ```
- Create convenience symlink if `fdfind` is installed without `fd` in `~/.local/bin/fd`:
  ```bash
  mkdir -p ~/.local/bin && ln -sf "$(command -v fdfind)" ~/.local/bin/fd
  ```
- **Why:** `rg` and `fd` automatically honor `.gitignore`, skipping tens of thousands of runtime cache, thumbnail, blocklist, and database files under `services/` and `infrastructure/`.
- **Execution note:** Agent sandboxes with `no_new_privileges` cannot run `sudo`; this step is executed directly on the host by the user.

### 2. Universal Agent Entrypoint (`AGENTS.md`)
- Create `/home/grimur/homelab/AGENTS.md` referencing `AI_INSTRUCTIONS.md` (same pattern as `CLAUDE.md`).
- **Why:** T3 Code / Codex / Antigravity agents look for `AGENTS.md` at the repository root, matching the `.agents/skills -> ../.claude/skills` convention already in place.

### 3. Search Guardrails (`AI_INSTRUCTIONS.md`)
- Add a **Repo Search & Runtime Data** rule under `Technical Rules` in `AI_INSTRUCTIONS.md`:
  - Always use `git grep` or `rg` (`.gitignore`-aware) when searching `/home/grimur/homelab`.
  - **NEVER** run recursive `grep -r` or `find` from repo root, `services/`, or `infrastructure/` without excluding runtime state dirs, as gitignored application data (Pi-hole lists, Immich/Home Assistant caches, etc.) lives inside those paths.

### 4. Service & Domain Index (`ARCHITECTURE.md`)
- Add a compact **Service & Domain Index** table to `ARCHITECTURE.md` covering all active hostnames derived from `services/*/compose.yaml`, `infrastructure/*/compose.yaml`, and `infrastructure/gateway/config/dynamic/{routes,sablier}.yml`:
  - `recipes.pippinn.me` → `services/flatnotes/` (Flatnotes, `FLATNOTES_AUTH_TYPE=none`, API `/api/notes`, data `./data/*.md`)
  - `auth.pippinn.me`, `traefik.internal.pippinn.me`, `pihole.internal.pippinn.me`, `update.internal.pippinn.me`, `logs.internal.pippinn.me`, `t3.internal.pippinn.me`, `hermes.internal.pippinn.me`, `laya.internal.pippinn.me`, `photos.pippinn.me`, `audiobookshelf.pippinn.me`, `todo.pippinn.me`, `dagbok.pippinn.me`, `home-assistant.pippinn.me`, `music-assistant.internal.pippinn.me`, `ord-dagsins.pippinn.me`, `plex.internal.pippinn.me`, `radarr/sonarr/prowlarr/torrent.internal.pippinn.me`, `sync.internal.pippinn.me`, `tools.internal.pippinn.me`, `ebooks.internal.pippinn.me`, `linguacafe.internal.pippinn.me`, `photoframe.internal.pippinn.me`, `uptime/pihole-on-pi/monitoring.internal.pippinn.me` (Raspberry Pi).
- **Security check:** Hostnames only — no secrets, tokens, internal credentials, or PII.

### 5. `add-recipe` Skill (`.claude/skills/add-recipe/SKILL.md`)
- Automatically visible to `.agents/skills/` via existing symlink.
- Captures:
  - Target service: Flatnotes at `https://recipes.pippinn.me` (`services/flatnotes/data/`)
  - API endpoint: `POST /api/notes` (keeps Whoosh index under `.flatnotes/` immediately consistent; falls back to writing `services/flatnotes/data/<Title>.md` if offline)
  - Existing note convention: Icelandic headings (`## Hráefni`, `## Leiðbeiningar`), ingredient table, numbered steps, and tags (`#uppskriftir` plus `#elda` or `#baka`)
  - Verification: `GET /api/search?term=<Title>`

---

## 🔗 Impact on Other Services
- **Runtime services:** None. No `compose.yaml`, Traefik route, DNS record, or `.env` files are modified, and no container restarts are required.
- **Git working tree note:** Milestone 31 (`specs/31-chief-of-staff/`) currently has uncommitted changes in `ARCHITECTURE.md` (and `services/hermes/`, `scripts/`, `services/home-assistant/`). Edits to `ARCHITECTURE.md` in Milestone 32 must be additive and kept cleanly separated when committing.

---

## 📋 Execution Steps

### Step 1: Host Package Installation (User on NAS)
1. Run:
   ```bash
   sudo apt update && sudo apt install -y ripgrep fd-find python3-pil
   mkdir -p ~/.local/bin && ln -sf "$(command -v fdfind)" ~/.local/bin/fd
   ```
2. Verify `rg --version` and `fd --version`.

### Step 2: Create `AGENTS.md` and Update `AI_INSTRUCTIONS.md`
1. Create `/home/grimur/homelab/AGENTS.md` pointing to `AI_INSTRUCTIONS.md`.
2. Add the `.gitignore`-aware search rule (`git grep` / `rg`) to `AI_INSTRUCTIONS.md`.

### Step 3: Update `ARCHITECTURE.md`
1. Add the **Service & Domain Index** table without disturbing Milestone 31's pending line in `Operational Utilities`.

### Step 4: Add `add-recipe` Skill
1. Create `/home/grimur/homelab/.claude/skills/add-recipe/SKILL.md`.
2. Verify symlink visibility via `/home/grimur/homelab/.agents/skills/add-recipe/SKILL.md`.

### Step 5: Verification & Summary
1. Test `rg --files services/flatnotes` and `rg "recipes.pippinn.me"` complete in `< 1s` without traversing `services/*/data/` or `infrastructure/dns/config/`.
2. Create `specs/32-agent-speedups/summary.md` once confirmed and commit Milestone 32 changes.

---

## 🔄 Rollback Steps

1. Remove created files:
   - `rm /home/grimur/homelab/AGENTS.md`
   - `rm -rf /home/grimur/homelab/.claude/skills/add-recipe`
2. Revert edits to `AI_INSTRUCTIONS.md` and `ARCHITECTURE.md` (`git checkout -- AI_INSTRUCTIONS.md` and revert the Service & Domain Index section in `ARCHITECTURE.md`).
3. Optional host package removal:
   ```bash
   rm -f ~/.local/bin/fd
   sudo apt remove -y ripgrep fd-find python3-pil
   ```
