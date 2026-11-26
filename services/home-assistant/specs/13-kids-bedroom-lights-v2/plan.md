# HA-13: Kids Bedroom Lights & Morning Routine Reliability

## Context
Follow-up to [`services/home-assistant/specs/10-kids-bedroom-lights/plan.md`](../10-kids-bedroom-lights/plan.md) for the kids' bedroom lighting and morning wake-up routine defined in [`services/home-assistant/config/packages/kids_bedroom.yaml`](../../config/packages/kids_bedroom.yaml).

Devices involved:
- **Wall Switch Relay**: `Shelly 1 - kids` (Shelly 1 Gen4, firmware `2.0.3`, Wi-Fi + Zigbee ZHA, detached mode)
- **ZHA Light Group**: `light.kids_bedroom_lights` (`Kids bedroom lights`, Zigbee Group `0x0002`)
- **Bulbs**: `light.ikea_kids1`, `light.ikea_kids2`, `light.ikea_kids3` (3× IKEA Trådfri E27 CWS 806lm, firmware `0x10021655`)
- **Speaker**: `media_player.jukebox_jukebox` (Music Assistant player) wrapping `media_player.kids_bedroom_jukebox_jukebox` (ESPHome player, which also exposes `button.kids_bedroom_jukebox_stop_audio`)
- **Zigbee Coordinator**: `Home Assistant Connect ZBT-1` (ZHA, Zigbee channel 25; Shelly Wi-Fi on channel 1 — no 2.4 GHz channel overlap)

### Phase 1 Measured Root Causes

1. **Toggle lag (~0.4–1.0s) & multi-second / HA-offline stalls (Issues #1 & #2):**
   - Across 68 recorded wall-switch flips in `home-assistant_v2.db`, Shelly 1 Gen4 exhibits ~300 ms internal Zigbee dispatch latency from physical input (`binary_sensor.kids_bedroom_shelly_switch_input_0`) to Zigbee event emission, plus ~60–150 ms bulb execution/reporting.
   - **Smoking gun:** On every switch flip, Shelly Endpoint 2 fires **two** Zigbee clusters to **both** the ZHA Coordinator (unicast, requiring APS ACK) and Zigbee Group `0x0002` (multicast):
     - `cluster 0x0005` (`Scenes`): `recall(group_id=2, scene_id=5)`
     - `cluster 0x0006` (`OnOff`): `on` / `off`
   - When `cluster 0x0005` transmits first or retries (retries up to 3.56 s observed), `cluster 0x0006` stalls by ~590 ms (~1.0 s total lag; on one recorded flip, `cluster 0x0006` never arrived).
   - Shelly's RX LQI from the Coordinator is weak (LQI 30, routed via `light.ikea_kids3`). When Home Assistant / ZHA Coordinator is offline, unicast APS retries + route discovery to the Coordinator stall Shelly's Zigbee TX queue for multiple seconds before or during Group `0x0002` multicast delivery.
   - Removing Coordinator unicast bindings and `cluster 0x0005` (`Scenes`) bindings while **keeping** EP 2 `cluster 0x0006` (`OnOff`) → Group `0x0002` (`Kids bedroom lights`) preserves 100% offline Direct Binding without unicast retry stalls.
   - Optional bulb fade factor: `on_off_transition_time` (`cluster 0x0008`, `attr 0x0010`) currently reads `None` on all 3 IKEA bulbs.

2. **Morning music does not stop when lights turn off (Issue #3):**
   - [`services/home-assistant/config/packages/kids_bedroom.yaml`](../../config/packages/kids_bedroom.yaml) currently has **no automation** listening for the lights turning off — only the manual `script.kids_bedroom_stop_morning_routine`.
   - Two subtle failure modes observed in recorder history must be handled:
     - **Dropped group state report:** If one bulb misses a Zigbee state report when turned off via Direct Binding, `light.kids_bedroom_lights` can remain `on` even though member bulbs (`light.ikea_kids1..3`) reported `off`.
     - **Post-07:15 playback:** `script.kids_bedroom_morning_wakeup` finishes its 15-minute loop at ~07:15, while the morning playlist keeps playing afterward (e.g., until 07:32). Gating solely on `script.kids_bedroom_morning_wakeup == 'on'` fails after 07:15.

3. **Dimmed brightness after turning off mid-fade (Issue #4):**
   - All 3 IKEA bulbs currently have ZCL LevelControl `on_level` (`cluster 0x0008`, `attr 0x0011`) set to `255` (`0xFF`, restore previous brightness on bare `On`/`Toggle` from Direct Binding). Turning the lights off mid-fade caches that dim level for the next physical switch-on.
   - Setting `number.ikea_kids{1,2,3}_on_level` to `254` (100%, avoiding the `0xFF` restore-last behavior and known IKEA `255` max-value quirk) resets physical switch-on brightness to full without affecting explicit `brightness_pct: 1` calls in `script.kids_bedroom_morning_wakeup`.

### Explicitly Out of Scope
- **Physical return springs (*impulsfjäder*) and `Button` / `SwitchActions.Toggle` mode:** Deferred until the physical return springs are installed in the wall switch. Shelly EP 2 `SwitchConfig` (`cluster 0x0007`) remains `SwitchType.Toggle` / `SwitchActions.OnOff` for this milestone.
- **Shelly 1 Gen4 firmware upgrade (`2.0.3` → `2.2.0`):** Intentionally decoupled from this milestone so Zigbee binding latency measurements are not confounded by a firmware change.

---

## Ordered Implementation Steps (One Variable at a Time)

### Step 1 — Bulb `on_level` Fix (Issue #4)
1. Set all three ZHA `number` entities from `255` to `254` via HA `number.set_value` service (or HA UI):
   - `number.ikea_kids1_on_level` → `254`
   - `number.ikea_kids2_on_level` → `254`
   - `number.ikea_kids3_on_level` → `254`
2. Verify via HA `/api/states` and ZHA cluster attribute read (`cluster_id: 8`, `attribute: 17` / `0x0011`) that all three bulbs report `254`.

### Step 2 — Zigbee Binding Cleanup on `Shelly 1 - kids` EP 2 (Issues #1 & #2)
1. Inspect and record the full existing binding table on `Shelly 1 - kids` (Endpoint 2, including clusters `0x0003`, `0x0004`, `0x0005`, `0x0006`) via HA UI (**Settings → Devices & Services → ZHA → Shelly 1 - kids → Manage Zigbee Device → Bindings**) or ZHA WebSocket API (`zha/devices/bindings` if supported, or Zigbee ZDO `Mgmt_Bind_req`).
2. Perform the following exact binding changes on **Endpoint 2**:
   - **Unbind** `cluster 0x0005` (`Scenes`) from Zigbee Group `0x0002` (`Kids bedroom lights`) AND from the ZHA Coordinator (`Home Assistant Connect ZBT-1`).
   - **Unbind** `cluster 0x0003` (`Identify`) and `cluster 0x0004` (`Groups`) if bound to Group `0x0002` or the ZHA Coordinator.
   - **Unbind** `cluster 0x0006` (`OnOff`) from the ZHA Coordinator (`Home Assistant Connect ZBT-1`) **only**.
   - **Preserve** `cluster 0x0006` (`OnOff`) → Zigbee Group `0x0002` (`Kids bedroom lights`) so physical wall switch Direct Binding continues working 100% offline without Home Assistant.
3. **Do NOT modify:**
   - Endpoint 1 (`switch.shelly_1_kids` relay server cluster).
   - Endpoint 2 `cluster 0x0007` (`SwitchConfig`, stays `SwitchType.Toggle` / `SwitchActions.OnOff`).
4. *(Optional isolated probe — Step 2b)*: First read `on_off_transition_time` (`cluster 0x0008`, `attr 0x0010`) directly from `light.ikea_kids1` via **Manage Zigbee Device → Clusters → LevelControl → `on_off_transition_time` → Read Attribute** and record its raw hardware value (or confirm `UNSUPPORTED_ATTRIBUTE`). Only if supported, test writing `value: 2` (0.2 s) or `0` via `zha.set_zigbee_cluster_attribute`, and apply to `light.ikea_kids2` and `light.ikea_kids3` only if it visibly reduces toggle fade without flicker. If unsupported or ineffective, leave at the recorded default and document in [`QUIRKS.md`](../../../../QUIRKS.md).

### Step 3 — Shelly Relay Default State Hygiene
1. On `Shelly 1 - kids` (via Shelly Web UI from HA's Shelly integration **Visit** link → **Settings → Input/Output settings**, or local HTTP RPC `/rpc/Switch.SetConfig` with `{"id": 0, "config": {"initial_state": "on"}}`), change `switch:0.initial_state` from `"restore_last"` to `"on"`.
2. Confirm via `/rpc/Shelly.GetConfig` and `/rpc/Shelly.GetStatus` that `switch:0.in_mode` remains `"detached"` and `switch:0.output` remains `true` so AC mains power to the IKEA bulbs stays continuously ON across power outages.

### Step 4 — Morning Music Stop & Fade Robustness (`kids_bedroom.yaml`)
Replace the contents of [`services/home-assistant/config/packages/kids_bedroom.yaml`](../../config/packages/kids_bedroom.yaml) with the exact YAML below:

```yaml
# Package: Kids Bedroom Lighting & Morning Wake-Up
# Spec: services/home-assistant/specs/13-kids-bedroom-lights-v2/plan.md

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

input_boolean:
  kids_bedroom_automations:
    name: "Kids Bedroom Automations"
    icon: mdi:bell-ring
    initial: true

  kids_bedroom_morning_active:
    name: "Kids Bedroom Morning Routine Active"
    icon: mdi:weather-sunset-up
    initial: false

# ---------------------------------------------------------------------------
# Scripts
# ---------------------------------------------------------------------------

script:
  kids_bedroom_morning_wakeup:
    alias: "Kids Bedroom: Morning Wake-Up"
    description: "Ramps light brightness from 1% to 100% (2700K) using native 15m transition and ramps music volume from 5% to 35%."
    icon: mdi:weather-sunset-up
    mode: restart
    sequence:
      # 1. Check master automation toggle
      - condition: state
        entity_id: input_boolean.kids_bedroom_automations
        state: "on"

      # 2. Mark morning routine active (persists past 07:15 while playlist plays)
      - action: input_boolean.turn_on
        target:
          entity_id: input_boolean.kids_bedroom_morning_active

      # 3. Set initial speaker volume low (5%) — continue_on_error so speaker issues never abort light fade
      - action: media_player.volume_set
        continue_on_error: true
        target:
          entity_id: media_player.jukebox_jukebox
        data:
          volume_level: 0.05

      # 4. Start Music Assistant Playlist (Library ID 19)
      - action: music_assistant.play_media
        continue_on_error: true
        target:
          entity_id: media_player.jukebox_jukebox
        data:
          media_type: playlist
          media_id: "19"

      # 5. Turn on lights at minimum brightness (1%) and reset color temperature to 2700K
      - action: light.turn_on
        target:
          entity_id: light.kids_bedroom_lights
        data:
          brightness_pct: 1
          color_temp_kelvin: 2700

      # Brief pause so IKEA Trådfri firmware separates color-temp reset from level ramp
      - delay:
          milliseconds: 250

      # 6. Native 15-minute (900s) hardware transition to 100% brightness
      - action: light.turn_on
        target:
          entity_id: light.kids_bedroom_lights
        data:
          brightness_pct: 100
          transition: 900

      # 7. Volume ramp over 15 minutes (0.05 to 0.35)
      - repeat:
          count: 15
          sequence:
            - delay:
                seconds: 60

            # Abort ramp if master toggle or morning-active flag was switched off
            - condition: state
              entity_id: input_boolean.kids_bedroom_automations
              state: "on"
            - condition: state
              entity_id: input_boolean.kids_bedroom_morning_active
              state: "on"

            # Check if music is still playing; if stopped/paused manually, stop volume ramp
            - condition: template
              value_template: "{{ states('media_player.jukebox_jukebox') == 'playing' }}"

            # Step speaker volume (+0.02 per minute up to 0.35)
            - action: media_player.volume_set
              target:
                entity_id: media_player.jukebox_jukebox
              data:
                volume_level: "{{ [0.35, ((0.05 + (repeat.index * 0.02)) | round(2))] | min }}"

  kids_bedroom_stop_morning_routine:
    alias: "Kids Bedroom: Stop Routine & Turn Off"
    description: "Stops music playback and turns off the bedroom lights."
    icon: mdi:stop-circle-outline
    mode: single
    sequence:
      - action: input_boolean.turn_off
        target:
          entity_id: input_boolean.kids_bedroom_morning_active
      - action: script.turn_off
        target:
          entity_id: script.kids_bedroom_morning_wakeup
      - action: media_player.media_stop
        target:
          entity_id: media_player.jukebox_jukebox
      - wait_template: "{{ states('media_player.kids_bedroom_jukebox_jukebox') != 'playing' }}"
        timeout: "00:00:02"
        continue_on_timeout: true
      - if:
          - condition: template
            value_template: "{{ states('media_player.kids_bedroom_jukebox_jukebox') == 'playing' }}"
        then:
          - action: button.press
            target:
              entity_id: button.kids_bedroom_jukebox_stop_audio
      - action: light.turn_off
        target:
          entity_id: light.kids_bedroom_lights

# ---------------------------------------------------------------------------
# Automations
# ---------------------------------------------------------------------------

automation:
  # 1. Morning Wake-Up Trigger: Weekdays at 07:00
  - id: kids_bedroom_morning_wakeup_auto
    alias: "Kids Bedroom: Morning Wake-Up Routine"
    description: "Triggers the 15-minute fade-in light and music wake-up routine Monday to Friday at 07:00."
    triggers:
      - trigger: time
        at: "07:00:00"
    conditions:
      - condition: state
        entity_id: input_boolean.kids_bedroom_automations
        state: "on"
      - condition: time
        weekday:
          - mon
          - tue
          - wed
          - thu
          - fri
    actions:
      - action: script.kids_bedroom_morning_wakeup

  # 2. Stop morning music when kids bedroom lights are turned off
  - id: kids_bedroom_stop_music_on_lights_off
    alias: "Kids Bedroom: Stop Morning Music on Lights Off"
    description: "Stops the morning wake-up script and music when the group or any member bulb turns off while the morning routine is active."
    mode: single
    max_exceeded: silent
    triggers:
      - trigger: state
        entity_id:
          - light.kids_bedroom_lights
          - light.ikea_kids1
          - light.ikea_kids2
          - light.ikea_kids3
        from: "on"
        to: "off"
    conditions:
      - condition: state
        entity_id: input_boolean.kids_bedroom_morning_active
        state: "on"
    actions:
      - action: input_boolean.turn_off
        target:
          entity_id: input_boolean.kids_bedroom_morning_active
      - action: script.turn_off
        target:
          entity_id: script.kids_bedroom_morning_wakeup
      - action: media_player.media_stop
        target:
          entity_id: media_player.jukebox_jukebox
      - wait_template: "{{ states('media_player.kids_bedroom_jukebox_jukebox') != 'playing' }}"
        timeout: "00:00:02"
        continue_on_timeout: true
      - if:
          - condition: template
            value_template: "{{ states('media_player.kids_bedroom_jukebox_jukebox') == 'playing' }}"
        then:
          - action: button.press
            target:
              entity_id: button.kids_bedroom_jukebox_stop_audio

  # 3. Clear morning-active flag once music finishes or at 09:00 safety cutoff
  - id: kids_bedroom_clear_morning_active
    alias: "Kids Bedroom: Clear Morning Active Flag"
    description: "Clears kids_bedroom_morning_active after music is not playing for 2 minutes or at 09:00."
    mode: single
    triggers:
      - trigger: template
        value_template: "{{ states('media_player.jukebox_jukebox') != 'playing' }}"
        for:
          minutes: 2
      - trigger: time
        at: "09:00:00"
    conditions:
      - condition: state
        entity_id: input_boolean.kids_bedroom_morning_active
        state: "on"
    actions:
      - action: input_boolean.turn_off
        target:
          entity_id: input_boolean.kids_bedroom_morning_active
```

Note on `kids_bedroom_stop_music_on_lights_off`: it intentionally does **not** call `light.turn_off` so it never collides with physical Direct Binding commands or causes popcorn/re-trigger loops if a single bulb reports `off` slightly ahead of the group.

Validate and reload Home Assistant configuration:
1. Run `./scripts/ha-reload.sh --check` and confirm `Configuration is valid.`.
2. Run `./scripts/ha-reload.sh` (`all`) and verify `input_boolean.kids_bedroom_morning_active` exists in `/api/states`. If `reload_all` does not register a newly added package `input_boolean`, run `docker restart homeassistant` and wait for healthy startup.

### Step 5 — Remove 6 Stale `unavailable` Entities from HA Entity Registry
1. Verify via `git grep` and `.storage/lovelace*` inspection that none of the 6 orphaned Spec 10 entity IDs are referenced anywhere:
   - `automation.shelly_kids_bedroom_keep_relay_power_on`
   - `automation.shelly_kids_bedroom_wall_switch_toggle`
   - `automation.kids_bedroom_sync_shelly_input_switch_and_lights`
   - `automation.kids_bedroom_wall_switch_out_of_sync_toggle`
   - `light.kids_bedroom_bulbs`
   - `binary_sensor.shelly_1_kids_input`
2. Remove all 6 from the Home Assistant entity registry (via HA UI **Settings → Devices & Services → Entities** or HA WebSocket `config/entity_registry/remove`).

---

## Impact on Other Services
- **Scoped solely to:** Home Assistant (`services/home-assistant/config/packages/kids_bedroom.yaml`, ZHA bindings/attributes on `Shelly 1 - kids` and `light.ikea_kids1..3`, HA entity registry) and `Shelly 1 - kids` local configuration.
- **No changes to:** Docker Compose files, `.env` files, Traefik routing, `global.env`, `ARCHITECTURE.md`, or other rooms/services.
- **Planned brief downtime:** Validation test T3 stops the `homeassistant` container for ~60 seconds to test offline Zigbee Direct Binding behavior; no other containers are affected.

---

## Validation Matrix

Run each test after its corresponding step and confirm pass criteria:

| ID | Step | Test Procedure | Expected Pass Result |
|----|------|----------------|----------------------|
| **T1** | Step 1 | Ensure `input_boolean.kids_bedroom_automations == "on"`. Set `light.kids_bedroom_lights` to `brightness_pct: 10`, flip physical wall switch OFF then ON, verify `brightness: 254`. Then turn lights OFF, briefly run `script.kids_bedroom_morning_wakeup`, and stop after 5 s. | Physical ON restores `brightness: 254` on all 3 bulbs (`ikea_kids1..3`). Morning script from OFF starts cleanly at `brightness_pct: 1` (`brightness ~3`) without flashing `254`. |
| **T2** | Step 2 | Perform 10 physical wall-switch flips; inspect `home-assistant_v2.db` timestamps (`binary_sensor.kids_bedroom_shelly_switch_input_0` vs `light.ikea_kids*`) and `zha_event`. (Note: after unbinding `0x0006` from the Coordinator, absence of `cluster 6` `zha_event` is expected unless the Coordinator is subscribed to Group `0x0002`.) | Zero `cluster 5` (`Scenes`) `recall` events in `zha_event`. Consistent toggle latency (~0.35–0.50 s); zero ~1.0 s dual-cluster stalls. |
| **T3** | Step 2 | Run `docker stop homeassistant`, wait 15 s, perform 5 physical OFF/ON flips, then `docker start homeassistant` and wait for `/api/` healthy. | Lights switch cleanly and snappily on every flip with HA stopped (zero multi-second stalls). HA restarts cleanly with no new errors. |
| **T4** | Step 4 | Run `./scripts/ha-reload.sh` (which runs `check_config` first, then `reload_all`). | `Configuration is valid.`, exit code `0`, `input_boolean.kids_bedroom_morning_active` and new automations present in `/api/states`. |
| **T5a** | Step 4 | Ensure `input_boolean.kids_bedroom_automations == "on"`. Trigger `script.kids_bedroom_morning_wakeup`; verify `kids_bedroom_morning_active == "on"` and `media_player.jukebox_jukebox == "playing"`; turn lights OFF via physical wall switch during the fade. | Music stops within ~3 s (`media_player.kids_bedroom_jukebox_jukebox != "playing"`), `script.kids_bedroom_morning_wakeup == "off"`, and `kids_bedroom_morning_active == "off"`. |
| **T5b** | Step 4 | Simulate post-07:15 state (`kids_bedroom_morning_active == "on"`, `script.kids_bedroom_morning_wakeup == "off"`, music playing); turn lights OFF. | Music stops within ~3 s and `kids_bedroom_morning_active == "off"`. |
| **T6** | Step 4 | With `kids_bedroom_morning_active == "off"`, start music manually on `media_player.jukebox_jukebox`, turn lights ON then OFF. | Music continues playing uninterrupted. |
| **T7** | Steps 3 & 5 | Query HA `/api/states` for the 6 removed entities and query `/rpc/Shelly.GetConfig` / `/rpc/Shelly.GetStatus`. | All 6 stale entities absent (404/not listed). `switch:0.initial_state == "on"`, `in_mode == "detached"`, `output == true`. |

---

## Rollback Plan

1. **Step 1 (`on_level`):** Set `number.ikea_kids{1,2,3}_on_level` back to `255` via HA UI or `number.set_value`.
2. **Step 2 (Zigbee bindings):** Via ZHA **Manage Zigbee Device → Bindings**, restore the pre-change EP 2 bindings recorded in Step 2.1 (`0x0006`, `0x0005`, and any `0x0003`/`0x0004` bindings to Group `0x0002` and Coordinator `Home Assistant Connect ZBT-1`). If `on_off_transition_time` (`0x0010`) was modified in Step 2b, restore its recorded raw hardware value via `zha.set_zigbee_cluster_attribute`.
3. **Step 3 (Shelly `initial_state`):** Revert `switch:0.initial_state` to `"restore_last"` via Shelly Web UI or RPC `/rpc/Switch.SetConfig`.
4. **Step 4 (`kids_bedroom.yaml`):**
   ```bash
   git checkout HEAD -- services/home-assistant/config/packages/kids_bedroom.yaml
   ./scripts/ha-reload.sh
   ```
   (Or `git revert <commit-sha>` + `./scripts/ha-reload.sh` if already committed.)
5. **Step 5 (Removed entities):** None needed for removed orphaned entities; restoring `kids_bedroom.yaml` (or old definitions) automatically recreates active entities if ever required.
