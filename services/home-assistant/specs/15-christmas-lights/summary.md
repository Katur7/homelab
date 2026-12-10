# HA-15: Christmas Lights Automation — Summary

## What Was Changed
- **Added [`services/home-assistant/config/packages/christmas_lights.yaml`](../../config/packages/christmas_lights.yaml):**
  - Single automation (`automation.christmas_lights_schedule`, alias `Christmas Lights: Schedule`) targeting `label_id: christmas_lights` via `homeassistant.turn_on` / `homeassistant.turn_off`.
  - Schedule:
    - Morning ON: `06:00:00` (only when `sun` is `before: sunrise`)
    - Morning OFF: `sunrise` or `09:00:00`
    - Evening ON: `sunset -00:30:00` (only when `time` is `before: "22:00:00"`)
    - Evening OFF: `22:00:00`
    - Dropped the `21:00:00` fallback trigger used by the regular lamps automation.
- **Updated `services/home-assistant/config/automations.yaml` (gitignored):**
  - Removed the 4 legacy `christmas_lights` `light.turn_on` / `light.turn_off` blocks from `Turn on lamps before sunset`, `Turn off window lamps at midnight`, `Turn on lights in the morning `, and `Turn lights off at 9`.
  - Removed pre-edit backup `services/home-assistant/config/automations.yaml.bak` after verification.

## Why It Was Changed
- Christmas lights previously shared the window lamps / outdoor lights UI automations, keeping them on until `00:00` instead of `22:00`.
- Legacy actions called `light.turn_on` / `light.turn_off`, which silently ignored raw `switch.*` plugs like `switch.smart_plug_mini_3` (and any future plugs not wrapped via `switch_as_x`). Using `homeassistant.turn_on` / `homeassistant.turn_off` on `label_id: christmas_lights` handles both `light.*` and `switch.*` entities automatically when new plugs are connected and tagged.
- Moving the logic into a git-tracked package under `packages/` brings it under version control and provides a single UI toggle to disable the schedule seasonally.

## Verification
- `./scripts/ha-reload.sh automation` validated configuration and reloaded automations cleanly.
- Verified `automation.christmas_lights_schedule` loaded with state `on`.
- Verified `homeassistant.turn_on` and `homeassistant.turn_off` on `label_id: christmas_lights` toggled both `light.wifi_outdoor_plug_1_socket_1` and `switch.smart_plug_mini_3`, and left both online plugs `on` for the evening window.

## New Secrets / Variables
- None.

## Documentation Impact
- **`ARCHITECTURE.md`:** No update needed.
- **`global.env`:** No update needed.
