# HA-13: Kids Bedroom Lights & Morning Routine Reliability — Summary

## What Changed

1. **Home Assistant Package ([`services/home-assistant/config/packages/kids_bedroom.yaml`](../../config/packages/kids_bedroom.yaml)):**
   - Added `input_boolean.kids_bedroom_morning_active` (`initial: false`) to track the active morning wake-up music window beyond the 15-minute light/volume ramp (until playback stops for 2 minutes or the 09:00 safety cutoff).
   - Updated `script.kids_bedroom_morning_wakeup`:
     - Marks `input_boolean.kids_bedroom_morning_active` `on` when started.
     - Added `continue_on_error: true` on `media_player.volume_set` and `music_assistant.play_media` so speaker/Music Assistant issues never abort the wake-up light fade.
     - Removed the redundant `choose` block (`or true`).
     - Added a `250ms` delay between the `1% / 2700K` initialization call and the `900s` brightness ramp to separate color-temperature reset from level ramping on IKEA Trådfri bulbs.
     - Gated the 15-minute volume-ramp loop on `input_boolean.kids_bedroom_morning_active == "on"`.
   - Updated `script.kids_bedroom_stop_morning_routine` to clear `kids_bedroom_morning_active`, stop playback via `media_player.media_stop`, and fall back to `button.kids_bedroom_jukebox_stop_audio` if `media_player.kids_bedroom_jukebox_jukebox` remains `playing` after 2 seconds.
   - Added `automation.kids_bedroom_stop_music_on_lights_off`: triggers when `light.kids_bedroom_lights`, `light.ikea_kids1..3`, OR `binary_sensor.kids_bedroom_shelly_switch_input_0` transitions `on -> off` while `kids_bedroom_morning_active` is `on`; stops the wake-up script and music (with ESPHome stop-button fallback), and runs a guarded `light.turn_off` resync when triggered by the physical switch while HA still thinks `light.kids_bedroom_lights` is `on`.
   - Added `automation.kids_bedroom_clear_morning_active`: template trigger (`media_player.jukebox_jukebox != 'playing'` for 2 minutes) plus `09:00:00` daily cutoff.
2. **IKEA Trådfri Bulb Configuration (ZHA):**
   - Set `number.ikea_kids1_on_level`, `number.ikea_kids2_on_level`, and `number.ikea_kids3_on_level` from `255` (`0xFF`, restore previous level) to `254` (100%).
   - Probed `on_off_transition_time` (`cluster 0x0008, attr 0x0010`) on `light.ikea_kids1`; returned `None` (unset/unsupported on `0x10021655`), so bulbs were left at default.
3. **Shelly 1 Gen4 Zigbee Binding & Relay Hygiene (`Shelly 1 - kids`):**
   - Executed ZHA `zha/groups/unbind` (`Scenes` `0x0005`, `Identify` `0x0003`, `Groups` `0x0004` on EP 2 from Group `0x0002`) and `zha/devices/unbind` (from `Home Assistant Connect ZBT-1`), preserving EP 2 `OnOff` (`0x0006`) → Zigbee Group `0x0002` offline Direct Binding.
   - Updated `switch:0.initial_state` from `"restore_last"` to `"on"` (maintaining `in_mode: "detached"` and `output: true`).
4. **HA Entity Registry Cleanup:**
   - Removed 6 orphaned `unavailable` Spec 10 entities (`automation.shelly_kids_bedroom_keep_relay_power_on`, `automation.shelly_kids_bedroom_wall_switch_toggle`, `automation.kids_bedroom_sync_shelly_input_switch_and_lights`, `automation.kids_bedroom_wall_switch_out_of_sync_toggle`, `light.kids_bedroom_bulbs`, `binary_sensor.shelly_1_kids_input`).
5. **Documentation & Quirks:**
   - Documented live Phase 4 findings and the T5a trigger deviation in [`log.md`](./log.md).
   - Added **Q10** to [`QUIRKS.md`](../../../../QUIRKS.md).

## Why It Was Changed

- **Dimmed brightness after mid-fade turn-off:** IKEA bulbs had `on_level = 255` (`0xFF`), causing Direct Binding bare `On` commands to recall the partial fade brightness instead of 100%.
- **HA-offline & toggle stalls:** Unbinding `Shelly 1 - kids` EP 2 from the ZHA Coordinator eliminated multi-second unicast retry stalls when HA is offline (verified in **T3**). Note: `Shelly 1 - kids` (`fw 2.0.3`) still emits `cluster 0x0005` (`Scenes.recall [2, 5]`) on flips (ZDO `Unbind_req` returned `Status.NO_ENTRY`), yielding average latencies of `0.424s` ON / `0.648s` OFF (**T2**); deeper `Mgmt_Bind_req` inspection and Shelly `2.2.0` firmware update are deferred to the future return-spring (*impulsfjäder*) milestone.
- **Morning music failing to stop when lights turn off:** Previously there was no lights-off automation, and live testing (**T5a**) revealed that IKEA Trådfri bulbs suppress unsolicited ZCL `off` state reports during an active 900s transition. Triggering on both ZHA light states and `binary_sensor.kids_bedroom_shelly_switch_input_0` while gating on `kids_bedroom_morning_active` fixes both mid-fade and post-07:15 stops without affecting manual afternoon/evening playback.

## Validation Summary

All validation checks (**T1**, **T2**, **T3**, **T4**, **T5a**, **T5b**, **T6**, **T7**) passed; details recorded in [`log.md`](./log.md).

## New Secrets / Variables Created

- **None.**

## `ARCHITECTURE.md` & `global.env` Impact

- **Neither [`ARCHITECTURE.md`](../../../../ARCHITECTURE.md) nor [`global.env`](../../../../global.env) requires an update.**
