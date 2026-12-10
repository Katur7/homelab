# HA-15: Christmas Lights Automation

## Context
Christmas lights are currently piggybacked onto 4 UI-managed automations in `services/home-assistant/config/automations.yaml` (gitignored) alongside window lamps and outdoor lights:
- `Turn on lamps before sunset` (`sunset -00:30`, `21:00`)
- `Turn off window lamps at midnight` (`00:00`)
- `Turn on lights in the morning` (`06:00` if `before: sunrise`)
- `Turn lights off at 9` (`09:00` or `sunrise`)

Two limitations exist today:
1. Christmas lights turn off at `00:00` instead of `22:00`.
2. Existing actions call `light.turn_on` / `light.turn_off` on `label_id: christmas_lights`, which ignores raw `switch.*` plugs such as `switch.smart_plug_mini_3` (currently connected) and any future plugs not wrapped via `switch_as_x`.

### Current `christmas_lights` Entities (Snapshot)
- **Online (2):**
  - `light.wifi_outdoor_plug_1_socket_1` (*Christmas Reindeer 🦌*, `switch_as_x`)
  - `switch.smart_plug_mini_3` (*Smart Plug Mini*, raw `switch`)
- **Unavailable (3):**
  - `light.wifi_outdoor_plug_2_socket_1` (*Outdoor Christmas Lights*, `switch_as_x`)
  - `light.smart_plug_mini` (*Christmas tree*, `switch_as_x`)
  - `light.smart_plug_mini_2` (*Triangle light*, `switch_as_x`)

---

## Intended Changes

### 1. New Package (`services/home-assistant/config/packages/christmas_lights.yaml`)
Create a single git-tracked automation (`id: christmas_lights_schedule`, alias `Christmas Lights: Schedule`) targeting `label_id: christmas_lights` via `homeassistant.turn_on` / `homeassistant.turn_off` (handles both `light.*` and `switch.*` entities):

- **Morning ON:** `06:00:00`, guarded by `condition: sun` (`before: sunrise`)
- **Morning OFF:** `sunrise` or `09:00:00` (whichever comes first)
- **Evening ON:** `sunset` with offset `-00:30:00`, guarded by `condition: time` (`before: "22:00:00"` — prevents turning on after cutoff if left enabled in summer)
- **Evening OFF:** `22:00:00`
- **No `21:00:00` trigger** (dropped from the lamps pattern so manually switched-off lights stay off)
- **Trigger model:** Schedule-only (no HA startup sync), `mode: single`

### 2. Decouple UI Automations (`services/home-assistant/config/automations.yaml`, gitignored)
Remove the `christmas_lights` `light.turn_on` / `light.turn_off` action blocks from the 4 UI automations so Christmas lights are controlled solely by `packages/christmas_lights.yaml`:
- `Turn on lamps before sunset` (`id: '1725892697418'`)
- `Turn off window lamps at midnight` (`id: '1725893045868'`)
- `Turn on lights in the morning ` (`id: '1734537438904'`)
- `Turn lights off at 9` (`id: '1734537568425'`)

> Note: `automations.yaml` is owned by `root:root` (`644`) and contains live webhook IDs. Back up to the **gitignored** path `services/home-assistant/config/automations.yaml.bak` (`cp -p`) before editing, preserve ownership/permissions (`root:root`, `644`) when updating in-place via `sudo`, and remove the backup once verified.

### 3. Adding the Remaining 2 Plugs (Manual — HA UI, anytime)
When connecting the remaining 2 Christmas light plugs:
- Pair/plug them in and assign the **`christmas_lights`** label to the **entity** (not the whole device, to avoid hitting any diagnostic/config switches on future plugs).
- No YAML changes or `switch_as_x` conversion required.
- Optional cleanup: `WiFi Outdoor plug 2` currently has `christmas_lights` on the device rather than on `light.wifi_outdoor_plug_2_socket_1`; moving the label to the entity keeps labeling consistent.

---

## Impact on Other Services
- **Window lamps & outdoor lights:** Unchanged; their triggers, brightness, color temperature, transitions, and midnight cutoff remain intact in `automations.yaml`.
- **Other services / containers:** None. No `compose.yaml` or `.env` changes.

---

## Validation
1. Run `./scripts/ha-reload.sh automation` (validates YAML via `/api/config/core/check_config` and reloads automations).
2. Confirm `automation.christmas_lights_schedule` is loaded and `on` via `/api/states`.
3. Test `homeassistant.turn_on` and `homeassistant.turn_off` against `label_id: christmas_lights`, verify **both** `light.wifi_outdoor_plug_1_socket_1` and `switch.smart_plug_mini_3` respond, then restore them to their expected current state.
4. Confirm none of the 4 UI lamp automations still reference `christmas_lights`.

---

## Rollback
1. Delete `services/home-assistant/config/packages/christmas_lights.yaml` (or `git revert` the commit).
2. Restore `services/home-assistant/config/automations.yaml` from `services/home-assistant/config/automations.yaml.bak` (preserving ownership/permissions).
3. Run `./scripts/ha-reload.sh automation`.
