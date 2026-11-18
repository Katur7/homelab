# HA-12: Terminal YAML Validation & Live Reload Script — Summary

## What Changed
- Added [`scripts/ha-reload.sh`](../../../../scripts/ha-reload.sh) (`0755`) to validate Home Assistant YAML configuration and trigger live reloads via the local REST API (`http://127.0.0.1:8123`), with `--offline-check` fallback via `docker exec homeassistant hass --script check_config -c /config`.
- Added [`services/home-assistant/.env.example`](../../.env.example) documenting `HA_TOKEN`.
- Updated [`ARCHITECTURE.md`](../../../../ARCHITECTURE.md) under `Operational Utilities` to document `scripts/ha-reload.sh`.
- Added milestone plan in [`services/home-assistant/specs/12-cli-yaml-reload/plan.md`](./plan.md).

## Why
Home Assistant runs as **Home Assistant Container** (`network_mode: host`), which does not include the Supervisor `ha` CLI, and `hass --script check_config` only performs offline validation. Calling HA's REST API endpoints (`/api/config/core/check_config` and `/api/services/<domain>/reload` or `homeassistant/reload_all`) enables validating and reloading YAML directly from the terminal without opening the web UI.

## Secrets & Architecture Updates
- **New secrets / environment variables:**
  - `HA_TOKEN`: Long-Lived Access Token stored in gitignored [`services/home-assistant/.env`](../../.env) (`chmod 600`), passed to `curl` via process substitution (`-K <(...)`) to stay out of process arguments. Not injected into [`services/home-assistant/compose.yaml`](../../compose.yaml).
  - `HA_URL` *(optional override)*: Defaults to `http://127.0.0.1:8123`.
- **`ARCHITECTURE.md` updates:** Updated `Operational Utilities` to document [`scripts/ha-reload.sh`](../../../../scripts/ha-reload.sh).
- **`global.env` updates:** None required.
