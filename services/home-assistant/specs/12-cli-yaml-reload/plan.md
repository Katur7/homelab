# HA-12: Terminal YAML Validation & Live Reload Script

## Context
Home Assistant runs as **Home Assistant Container** (`ghcr.io/home-assistant/home-assistant:2026.11.1`, `network_mode: host`) defined in [`services/home-assistant/compose.yaml`](../../compose.yaml). Because it is not Home Assistant OS or Supervised, the `ha` Supervisor CLI does not exist, and `hass` inside the container only supports offline config checking (`hass --script check_config -c /config`) — it cannot signal the running process to reload YAML.

Currently, reloading YAML changes requires opening the web UI (**Developer Tools → YAML**). Adding a small host-side utility calling HA's local REST API (`http://127.0.0.1:8123`) lets YAML validation and live reloads run directly from the terminal.

---

## Changes

### 1. [`services/home-assistant/.env.example`](../../.env.example) *(new, git-tracked)*
Document the required secret variable without storing any credential:

```dotenv
# Long-Lived Access Token for Home Assistant REST API (used by scripts/ha-reload.sh)
# Create in HA UI: Profile -> Security -> Long-Lived Access Tokens
HA_TOKEN=
```

- The live token is stored by the operator in [`services/home-assistant/.env`](../../.env) (`chmod 600`), which is gitignored by [`.gitignore`](../../../../.gitignore) (`.env`) and included in BorgBackup.
- [`services/home-assistant/compose.yaml`](../../compose.yaml) is **not** modified; `HA_TOKEN` is never injected into any container environment.

### 2. [`scripts/ha-reload.sh`](../../../../scripts/ha-reload.sh) *(new, executable `0755`)*
Bash script (`set -euo pipefail`) using `curl` and `jq` (plus `docker` only for `--offline-check`):

- **Path & token resolution:**
  1. Resolve repo root via `REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"` so the script works from any working directory, targeting `${REPO_ROOT}/services/home-assistant/.env`.
  2. Dispatch `-h`/`--help` and `--offline-check` **before** requiring `HA_TOKEN`.
  3. Uses `$HA_TOKEN` from the caller's environment if non-empty; otherwise reads `HA_TOKEN=` via `grep -m1 '^HA_TOKEN=' ... || true` (guarded against `set -e`), strips `\r` and optional matching surrounding single/double quotes.
  4. Rejects empty tokens or tokens containing `"` or newline/control characters, exiting non-zero with setup instructions.
- **Target endpoint:** Defaults `HA_URL` to `http://127.0.0.1:8123` (direct host loopback via `network_mode: host`, bypassing Traefik/Authelia). Overridable via `HA_URL` environment variable.
- **Token protection:** Passes the bearer header to `curl` via process substitution (`-K <(printf 'header = "Authorization: Bearer %s"\n' "$HA_TOKEN")`) rather than `-H`, keeping `HA_TOKEN` out of `/proc/<pid>/cmdline` and `ps` output. Never prints or logs the token.
- **Subcommands & flags:**
  - Rejects unknown flags, multiple positional targets, or conflicting combinations (e.g., `--skip-check` with `--check`/`check`/`--offline-check`) with a non-zero exit.
  - Matches explicit subcommands (`all`, `check`, `core`, `custom-templates`) **before** the generic `<domain>` branch:
  - `./scripts/ha-reload.sh` or `./scripts/ha-reload.sh all` — validates config via `POST /api/config/core/check_config` (aborts before reloading if `result != "valid"`), then calls `POST /api/services/homeassistant/reload_all`.
  - `./scripts/ha-reload.sh <domain>` — validates config via `POST /api/config/core/check_config`, then reloads a single domain:
    - `core` → `POST /api/services/homeassistant/reload_core_config`
    - `custom-templates` → `POST /api/services/homeassistant/reload_custom_templates`
    - `<domain>` matching `^[a-z0-9_]+$` (e.g., `automation`, `template`, `script`, `scene`, `group`) → `POST /api/services/<domain>/reload`
  - `./scripts/ha-reload.sh --check` (`check`) — runs `POST /api/config/core/check_config` only and prints any non-null `.warnings // empty` and `.errors // empty`.
  - `./scripts/ha-reload.sh --offline-check` — runs `docker exec homeassistant hass --script check_config -c /config` (requires no `HA_TOKEN` and works even when HA HTTP API is down).
  - `--skip-check` — skips the pre-reload `check_config` API call when combined with a reload target.
  - `-h` / `--help` — prints usage.
- **HTTP & error handling:** Runs `curl` with `--connect-timeout 5 --max-time 30` and `-sS -w "\n%{http_code}"` (omitting `-f` so `set -e` does not swallow response bodies on `4xx`/`5xx`); handles `curl` transport failures, `401 Unauthorized`, invalid YAML, and HTTP `>= 400` with explicit diagnostics on stderr and non-zero exit.
- **Known limitation:** Just like the HA UI, adding a brand-new integration or changing certain top-level settings in [`services/home-assistant/config/configuration.yaml`](../../config/configuration.yaml) still requires a container restart (`docker restart homeassistant`).

### 3. [`ARCHITECTURE.md`](../../../../ARCHITECTURE.md) *(update)*
Add the following bullet under `## 🔧 Scripts & Automation` → `### Operational Utilities`:

```markdown
- **`scripts/ha-reload.sh`:** Validates Home Assistant YAML configuration and triggers live reloads via the local REST API.
```

---

## Impact on Other Services
- **None.** No containers, compose files, Traefik labels, networks, or Home Assistant YAML configs are modified.
- `scripts/ha-reload.sh` communicates read/reload requests strictly to `http://127.0.0.1:8123` on the NAS host.

---

## Validation
1. Syntax check script: `bash -n scripts/ha-reload.sh` and `shellcheck scripts/ha-reload.sh` (if installed).
2. Confirm [`services/home-assistant/.env`](../../.env) is ignored by Git: `git check-ignore -v services/home-assistant/.env`.
3. Create Long-Lived Access Token in HA UI, write `HA_TOKEN=...` to `services/home-assistant/.env` (`chmod 600`).
4. Run `./scripts/ha-reload.sh --offline-check` and `./scripts/ha-reload.sh --check` — verify valid config output and exit code `0`.
5. Run `./scripts/ha-reload.sh template` and `./scripts/ha-reload.sh` (`all`) — verify HTTP 200 reload and no errors in `docker logs --tail 30 homeassistant`.
6. Verify error handling: run with invalid `HA_TOKEN=invalid ./scripts/ha-reload.sh --check` and confirm non-zero exit with clear `401` error message.

---

## Rollback
1. If uncommitted, delete new files and revert [`ARCHITECTURE.md`](../../../../ARCHITECTURE.md):
   ```bash
   rm -f scripts/ha-reload.sh services/home-assistant/.env.example
   git checkout HEAD -- ARCHITECTURE.md
   ```
   If already committed, revert the milestone commit with `git revert <commit-sha>`.
2. Optionally remove the local [`services/home-assistant/.env`](../../.env) file and revoke the Long-Lived Access Token in the HA UI (**Profile → Security → Long-Lived Access Tokens**).
