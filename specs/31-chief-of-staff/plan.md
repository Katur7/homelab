# Milestone 31: AI Chief of Staff (Hermes + Gemini ACP + Discord + Google Workspace)

## 📌 Context & Objectives

Configure the existing **Hermes Agent** installation on the Debian NAS (`pippinn`) as a dedicated, security-hardened **AI Chief of Staff** for personal scheduling, email triage, and daily evening reviews:

1. **Gemini Subscription via Antigravity ACP (`agy acp`):** Switch Hermes from raw Gemini API keys to the `copilot-acp` provider backed by `/home/grimur/.local/bin/agy acp`, unlocking `gemini-4-hydrogen` (default) and `gemini-3.8-flash` under the existing Google Antigravity subscription (with `GEMINI_API_KEY` retained for `auxiliary.vision` on `gemini-3.6-flash`).
2. **Chief of Staff Scope, Symlinked Persistence & Borg Backup:**
   - Store the real Chief of Staff state (`SOUL.md`, `config.yaml`, `memories/`, and `workspace/`) inside `/home/grimur/homelab/services/hermes/data/agent/` (which is **gitignored** so personal data never touches GitHub, and **automatically backed up** nightly by BorgBackup and weekly to the offsite Backup Pi).
   - Symlink `/home/grimur/.hermes/SOUL.md`, `/home/grimur/.hermes/config.yaml`, `/home/grimur/.hermes/memories`, and `/home/grimur/.hermes/workspace` to `/home/grimur/homelab/services/hermes/data/agent/*` (verified compatible with Hermes's symlink-preserving `atomic_replace()` writer).
   - Keep a clean, public baseline template at [`scripts/setup/hermes/SOUL.md`](file:///home/grimur/homelab/scripts/setup/hermes/SOUL.md).
3. **Daemon Security & Stability Fixes:**
   - Bind `gateway.host` in `config.yaml` to `172.17.0.1` (Docker bridge) instead of `0.0.0.0`.
   - Fix the `hermes-dashboard.service` crash loop (caused by `--host 172.17.0.1 --insecure` failing the Hermes June 2026 non-loopback auth gate) by binding `hermes-dashboard.service` strictly to `127.0.0.1:9119` (loopback only, updated in [`scripts/setup/hermes/hermes-dashboard.service`](file:///home/grimur/homelab/scripts/setup/hermes/hermes-dashboard.service)).
   - Update [`services/hermes/compose.yaml`](file:///home/grimur/homelab/services/hermes/compose.yaml) to pin `ghcr.io/outsourc-e/hermes-workspace:v2.3.0` (replacing `:latest`), hardcode static `HERMES_UID=1000` / `HERMES_GID=1000` per repository Compose rules, and point [`services/hermes/vars.env`](file:///home/grimur/homelab/services/hermes/vars.env) directly to `http://172.17.0.1:8642`.
   - Disable `telemetry.shared_metrics` (`enabled: false`, `send: false`) before connecting personal Google data.
4. **Discord Multi-Channel Interface:** Enable the Hermes Discord gateway adapter (`DISCORD_BOT_TOKEN`, `DISCORD_ALLOWED_USERS`, `DISCORD_HOME_CHANNEL`) for a private server with `#briefings`, `#chief-of-staff`, and `#tasks`.
5. **Google Workspace Integration (Single Personal Account):** Authenticate `/home/grimur/.hermes/skills/productivity/google-workspace/scripts/setup.py` for Google Calendar (read/write) and Gmail (read/draft/triage).
6. **Scheduled Evening Review (20:00 `Europe/Stockholm`):** Register a daily Hermes cron job delivering to `#briefings` via `DISCORD_HOME_CHANNEL` with tomorrow's schedule, conflicts, meeting prep, urgent Gmail threads, open todos, and a quick capture prompt.

---

## 🛠️ Architecture & Decisions

### 1. Repository & Git-Tracked Changes (`/home/grimur/homelab`)
- **[`services/hermes/compose.yaml`](file:///home/grimur/homelab/services/hermes/compose.yaml):**
  - Pin image to `ghcr.io/outsourc-e/hermes-workspace:v2.3.0`.
  - Replace compose-level `${PUID:-1000}` and `${PGID:-1000}` substitutions (which violate `AI_INSTRUCTIONS.md` Rule #6 because `PUID`/`PGID` come from `../../global.env`, not `.env`) with hardcoded static values:
    ```yaml
    - HERMES_UID=1000
    - HERMES_GID=1000
    ```
  - Set labels `wud.watch=true` and `wud.tag.include=^v\d+\.\d+\.\d+$$` so WUD tracks semver releases of `hermes-workspace`.
  - Keep internal-only Traefik v3 routing (`Host(\`hermes.internal.pippinn.me\`)` on `websecure` entrypoint with `authelia-auth@file` middleware).
- **[`services/hermes/vars.env`](file:///home/grimur/homelab/services/hermes/vars.env):**
  - Set `HERMES_AGENT_URL=http://172.17.0.1:8642` and `HERMES_API_URL=http://172.17.0.1:8642`. Remove `HERMES_DASHBOARD_URL=http://host.docker.internal:9119` because `hermes-dashboard` v2026.9+ rejects `host.docker.internal` via DNS-rebinding middleware (`GHSA-ppp5-vxwm-4cf7`) and refuses non-loopback binds without interactive cookie auth that `hermes-workspace`'s token scraper cannot satisfy.
- **[`scripts/setup/hermes/hermes-dashboard.service`](file:///home/grimur/homelab/scripts/setup/hermes/hermes-dashboard.service):**
  - Change `ExecStart` from `--host 172.17.0.1 --port 9119 --no-open --insecure` to `--host 127.0.0.1 --port 9119 --no-open` so `hermes-dashboard.service` binds cleanly to host loopback (`127.0.0.1:9119`) without crash-looping.
- **[`scripts/setup/hermes/SOUL.md`](file:///home/grimur/homelab/scripts/setup/hermes/SOUL.md) & [`scripts/setup/hermes/setup.sh`](file:///home/grimur/homelab/scripts/setup/hermes/setup.sh):**
  - Track the initial Chief of Staff `SOUL.md` template in `scripts/setup/hermes/SOUL.md` and update `setup.sh` to initialize `/home/grimur/homelab/services/hermes/data/agent/{SOUL.md,config.yaml,memories,workspace}` and create the symlinks in `/home/grimur/.hermes/`.
- **[`ARCHITECTURE.md`](file:///home/grimur/homelab/ARCHITECTURE.md):**
  - Document the **Hermes Agent (AI Chief of Staff)** host service under `## 🖥️ Hosts` alongside `T3 Code`, noting that its persistent state (`SOUL.md`, `config.yaml`, `memories/`, `workspace/`) is symlinked into `/home/grimur/homelab/services/hermes/data/agent/` for nightly BorgBackup coverage.

### 2. Symlinked State & Host Daemon Configuration (`/home/grimur/homelab/services/hermes/data/agent/` ↔ `/home/grimur/.hermes/`)
- **Symlink Topology:**
  - `/home/grimur/.hermes/SOUL.md` → `/home/grimur/homelab/services/hermes/data/agent/SOUL.md`
  - `/home/grimur/.hermes/config.yaml` → `/home/grimur/homelab/services/hermes/data/agent/config.yaml`
  - `/home/grimur/.hermes/memories` → `/home/grimur/homelab/services/hermes/data/agent/memories`
  - `/home/grimur/.hermes/workspace` → `/home/grimur/homelab/services/hermes/data/agent/workspace`
- **Environment Secrets (`/home/grimur/.hermes/.env`, mode `0600`):**
  ```ini
  # Antigravity ACP provider binary & args
  HERMES_COPILOT_ACP_COMMAND=/home/grimur/.local/bin/agy
  HERMES_COPILOT_ACP_ARGS=acp

  # Gemini API key (used by auxiliary.vision via gemini-3.6-flash)
  GEMINI_API_KEY=<existing_gemini_api_key>

  # API Server Configuration (for Hermes Workspace on docker0)
  API_SERVER_ENABLED=true
  API_SERVER_HOST=172.17.0.1
  API_SERVER_PORT=8642
  API_SERVER_KEY=<existing_api_server_key>

  # Discord Bot Integration (collected via request_secret)
  DISCORD_BOT_TOKEN=<discord_bot_token>
  DISCORD_ALLOWED_USERS=<discord_user_snowflake_id>
  DISCORD_HOME_CHANNEL=<briefings_channel_snowflake_id>
  ```
- **Exact `config.yaml` Specification (`/home/grimur/homelab/services/hermes/data/agent/config.yaml`):**
  ```yaml
  model:
    default: gemini-4-hydrogen
    provider: copilot-acp
  terminal:
    backend: local
    cwd: /home/grimur/homelab/services/hermes/data/agent/workspace
  approvals:
    mode: smart
    timeout: 300
  gateway:
    host: 172.17.0.1
    port: 8642
  discord:
    require_mention: false
    auto_thread: false
    free_response_channels: "<chief_of_staff_channel_id>,<tasks_channel_id>"
  agent:
    max_turns: 25
    budget_warning_ratio: 0.75
    reasoning_effort: medium
  auxiliary:
    vision:
      provider: gemini
      model: gemini-3.6-flash
    background_review:
      enabled: false
    title_generation:
      model_upgrade_enabled: false
    approval:
      provider: copilot-acp
      model: gemini-3.8-flash
    compression:
      provider: copilot-acp
      model: gemini-3.8-flash
    curator:
      provider: copilot-acp
      model: gemini-3.8-flash
    memory_query_rewrite:
      provider: copilot-acp
      model: gemini-3.8-flash
    skills_hub:
      provider: copilot-acp
      model: gemini-3.8-flash
    mcp:
      provider: copilot-acp
      model: gemini-3.8-flash
    profile_describer:
      provider: copilot-acp
      model: gemini-3.8-flash
    goal_judge:
      provider: copilot-acp
      model: gemini-3.8-flash
    monitor:
      provider: copilot-acp
      model: gemini-3.8-flash
  telemetry:
    shared_metrics:
      enabled: false
      send: false
      offer_version: 2
  onboarding:
    seen:
      tool_progress_prompt: true
  _config_version: 50
  ```
- **Exact `SOUL.md` Specification (seeded from [`scripts/setup/hermes/SOUL.md`](file:///home/grimur/homelab/scripts/setup/hermes/SOUL.md) into `/home/grimur/homelab/services/hermes/data/agent/SOUL.md`):**
  ```markdown
  You are the user's AI Chief of Staff, running on Hermes Agent.

  ## Core Role & Communication Style
  - Be direct, executive, and concise. Match reply length to the weight of the ask.
  - No filler, no restating the prompt, no narrating visible tool calls.
  - You understand and can respond in English, Swedish, and Icelandic (matching the language used by the user).
  - Timezone is `Europe/Stockholm`. Always resolve explicit date/time boundaries in `Europe/Stockholm`.

  ## Autonomy & Approval Rules
  - **Autonomous (No confirmation required):** Reading Google Calendar and Gmail, searching the web, managing Hermes todos/tasks/memories/notes, and writing files inside `/home/grimur/homelab/services/hermes/data/agent/workspace`.
  - **Confirmation Required (Ask first):** Sending or replying to emails, creating/modifying/deleting Google Calendar events that invite others or alter existing commitments, or deleting files. Present the exact proposed parameters (recipient/title, time window, summary) and wait for explicit user approval before executing.

  ## Strict Infrastructure Boundary
  - You are strictly a personal Chief of Staff.
  - Do NOT read, edit, or execute anything inside `/home/grimur/homelab` outside of `/home/grimur/homelab/services/hermes/data/agent/`, and do NOT run `docker`, `systemctl`, or host administration commands. Infrastructure management is handled separately by T3 Code.
  ```

### 3. Google Workspace OAuth2 (`/home/grimur/.hermes/` — Untracked)
- Uses bundled `/home/grimur/.hermes/skills/productivity/google-workspace/scripts/setup.py`.
- Credentials stored in `/home/grimur/homelab/services/hermes/data/agent/google_client_secret.json` and `/home/grimur/homelab/services/hermes/data/agent/google_token.json` (`0600` permissions) with symlinks at `/home/grimur/.hermes/google_client_secret.json` and `/home/grimur/.hermes/google_token.json` so OAuth tokens are also preserved in encrypted Borg backups while gitignored.

### 4. Scheduled Evening Review (`hermes cron`)
- **Schedule:** `0 20 * * *` (20:00 daily, host timezone `Europe/Stockholm`).
- **Delivery:** `--deliver discord` (uses `DISCORD_HOME_CHANNEL` pointing to `#briefings`).
- **Skills attached:** `--skill google-workspace --skill weekly-review-planning`.
- **Workdir:** `--workdir /home/grimur/homelab/services/hermes/data/agent/workspace`.

---

## 📋 Execution Steps

### Step 1: Update Tracked Repository Files (`services/hermes/` & `scripts/setup/hermes/`)
1. Edit [`services/hermes/compose.yaml`](file:///home/grimur/homelab/services/hermes/compose.yaml):
   - Pin image to `ghcr.io/outsourc-e/hermes-workspace:v2.3.0`.
   - Hardcode `HERMES_UID=1000` and `HERMES_GID=1000`.
   - Set labels `wud.watch=true` and `wud.tag.include=^v\d+\.\d+\.\d+$$`.
2. Edit [`services/hermes/vars.env`](file:///home/grimur/homelab/services/hermes/vars.env):
   - Set `HERMES_AGENT_URL=http://172.17.0.1:8642` and `HERMES_API_URL=http://172.17.0.1:8642`.
   - Remove `HERMES_DASHBOARD_URL=http://host.docker.internal:9119`.
3. Update [`scripts/setup/hermes/hermes-dashboard.service`](file:///home/grimur/homelab/scripts/setup/hermes/hermes-dashboard.service) to bind `--host 127.0.0.1 --port 9119 --no-open`.
4. Create [`scripts/setup/hermes/SOUL.md`](file:///home/grimur/homelab/scripts/setup/hermes/SOUL.md) with the exact Chief of Staff persona text and update [`scripts/setup/hermes/setup.sh`](file:///home/grimur/homelab/scripts/setup/hermes/setup.sh) to set up `/home/grimur/homelab/services/hermes/data/agent/` and symlinks.
5. Validate Compose syntax and recreate `hermes-workspace`:
   ```bash
   docker compose -f /home/grimur/homelab/services/hermes/compose.yaml config
   docker compose -f /home/grimur/homelab/services/hermes/compose.yaml up -d
   ```

### Step 2: Configure Symlinked State & Hermes Host Daemon (`agy acp` & Hardening)
1. Back up `/home/grimur/.hermes/config.yaml`, `/home/grimur/.hermes/SOUL.md`, `/home/grimur/.hermes/.env`, and `/home/grimur/.config/systemd/user/hermes-dashboard.service` to `/home/grimur/.hermes/backups/pre-m31/`.
2. Create `/home/grimur/homelab/services/hermes/data/agent/workspace` and `/home/grimur/homelab/services/hermes/data/agent/memories` (`chmod 700`).
3. Move any existing files from `/home/grimur/.hermes/memories/` into `/home/grimur/homelab/services/hermes/data/agent/memories/`, write `/home/grimur/homelab/services/hermes/data/agent/config.yaml` (`chmod 600`) and `/home/grimur/homelab/services/hermes/data/agent/SOUL.md` (`chmod 600`), and create the symlinks:
   ```bash
   ln -sfn /home/grimur/homelab/services/hermes/data/agent/SOUL.md /home/grimur/.hermes/SOUL.md
   ln -sfn /home/grimur/homelab/services/hermes/data/agent/config.yaml /home/grimur/.hermes/config.yaml
   rm -rf /home/grimur/.hermes/memories && ln -sfn /home/grimur/homelab/services/hermes/data/agent/memories /home/grimur/.hermes/memories
   ln -sfn /home/grimur/homelab/services/hermes/data/agent/workspace /home/grimur/.hermes/workspace
   ```
4. Add `HERMES_COPILOT_ACP_COMMAND=/home/grimur/.local/bin/agy` and `HERMES_COPILOT_ACP_ARGS=acp` to `/home/grimur/.hermes/.env` (`chmod 600`), and verify `HERMES_API_TOKEN` in `/home/grimur/homelab/services/hermes/.env` matches `API_SERVER_KEY` in `/home/grimur/.hermes/.env`.
5. Copy [`scripts/setup/hermes/hermes-dashboard.service`](file:///home/grimur/homelab/scripts/setup/hermes/hermes-dashboard.service) to `/home/grimur/.config/systemd/user/hermes-dashboard.service`, reload systemd, and restart both services:
   ```bash
   systemctl --user daemon-reload
   systemctl --user restart hermes-gateway.service hermes-dashboard.service
   ```
6. Verify both systemd services are `active (running)` with zero restart loops, verify HTTP health on `http://172.17.0.1:8642/health` and `http://127.0.0.1:9119/api/status`, and test a one-shot CLI query via `/home/grimur/.local/bin/hermes chat -q "Confirm active model and working directory"`.

### Step 3: Connect Discord Bot
1. Collect `DISCORD_BOT_TOKEN`, `DISCORD_ALLOWED_USERS` (user snowflake ID), `DISCORD_HOME_CHANNEL` (`#briefings` channel ID), and `free_response_channels` (`#chief-of-staff` and `#tasks` channel IDs) from the user (using `request_secret` for the bot token) and write them into `/home/grimur/.hermes/.env` and `/home/grimur/homelab/services/hermes/data/agent/config.yaml`.
2. Restart `hermes-gateway.service` and verify `Discord` connection in `journalctl --user -u hermes-gateway.service -n 50 --no-pager`.

### Step 4: Authenticate Google Workspace (Calendar + Gmail)
1. Place OAuth desktop client credentials at `/home/grimur/homelab/services/hermes/data/agent/google_client_secret.json` (`chmod 600`) and symlink `/home/grimur/.hermes/google_client_secret.json` and `/home/grimur/.hermes/google_token.json` into `/home/grimur/homelab/services/hermes/data/agent/`.
2. Run the Hermes Google Workspace setup flow:
   ```bash
   /home/grimur/.hermes/tools/python-3.14.7+20260901-linux-x64/bin/python3 \
     /home/grimur/.hermes/skills/productivity/google-workspace/scripts/setup.py --install-deps
   /home/grimur/.hermes/tools/python-3.14.7+20260901-linux-x64/bin/python3 \
     /home/grimur/.hermes/skills/productivity/google-workspace/scripts/setup.py --scopes calendar,gmail --auth-url
   ```
3. Complete the OAuth authorization code exchange (`--code <auth_code>`) and verify with:
   ```bash
   /home/grimur/.hermes/tools/python-3.14.7+20260901-linux-x64/bin/python3 \
     /home/grimur/.hermes/skills/productivity/google-workspace/scripts/setup.py --check
   ```

### Step 5: Schedule the 20:00 Daily Evening Review Cron Job
1. Create the scheduled job in Hermes:
   ```bash
   /home/grimur/.local/bin/hermes cron create \
     --name "Evening Review" \
     --deliver discord \
     --skill google-workspace \
     --skill weekly-review-planning \
     --workdir /home/grimur/homelab/services/hermes/data/agent/workspace \
     "0 20 * * *" \
     "Run my 20:00 Evening Review (Europe/Stockholm). 1) Check Google Calendar for tomorrow's full schedule and flag any conflicts, early starts, or meetings needing preparation. 2) Check Gmail for urgent unread threads or messages related to tomorrow's meetings. 3) List open todos/tasks and follow-ups from today. 4) Ask what I want to capture, reschedule, or prioritize for tomorrow. Do not mutate calendar events or send emails without my explicit approval."
   ```
2. Verify the job is registered via `/home/grimur/.local/bin/hermes cron list` and trigger a test run via `/home/grimur/.local/bin/hermes cron run <job_id>`.

### Step 6: Update Documentation
1. Update [`ARCHITECTURE.md`](file:///home/grimur/homelab/ARCHITECTURE.md) to document the Hermes Agent host daemon, its Chief of Staff role, and its symlinked BorgBackup persistence in `services/hermes/data/agent/`.
2. Generate `specs/31-chief-of-staff/summary.md` upon user confirmation and commit tracked changes (`Milestone 31: Configure Hermes AI Chief of Staff`).

---

## 🔄 Rollback Steps

1. **Revert Host Daemon Config, Symlinks & Systemd Unit:**
   - Remove symlinks `/home/grimur/.hermes/{SOUL.md,config.yaml,memories,workspace,google_client_secret.json,google_token.json}` and restore the original files/directories from `/home/grimur/.hermes/backups/pre-m31/`.
   - Remove `/home/grimur/homelab/services/hermes/data/agent/`.
   - Remove the cron job via `/home/grimur/.local/bin/hermes cron delete <job_id>`.
   - Reload systemd and restart services:
     ```bash
     systemctl --user daemon-reload
     systemctl --user restart hermes-gateway.service hermes-dashboard.service
     ```
2. **Revert Repository & Container Stack:**
   - Revert tracked files (`git checkout -- services/hermes/ scripts/setup/hermes/ ARCHITECTURE.md`) and run:
     ```bash
     docker compose -f /home/grimur/homelab/services/hermes/compose.yaml up -d
     ```
