# HA-13 Execution Log — Kids Bedroom Lights & Morning Routine Reliability

## Phase 4 Deviations & Live Findings

1. **Step 2 / T2 (`Scenes` cluster 5 & ZDO `NO_ENTRY`):**
   - Executed `zha/groups/unbind` (`Scenes` `0x0005`, `Identify` `0x0003`, `Groups` `0x0004` on `Shelly 1 - kids` EP 2 from Group `0x0002`) and `zha/devices/unbind` (from `Home Assistant Connect ZBT-1`), both returning WebSocket `success: true`.
   - Re-running the unbind requests with `zigpy.zdo` at `debug` returned `<Status.NO_ENTRY: 136>` for both `ep 2 cluster 5 -> group 0x0002` and `cluster 6 -> Coordinator`.
   - Across 14 T2 physical flips (7 ON / 7 OFF), ON latency averaged `0.424s` (`0.353–0.484s`, zero ~1s spikes), while OFF averaged `0.648s` (4 flips `0.383–0.436s`, 3 flips `0.951–0.970s`) because `ep 2 cluster 5 (Scenes) recall [2, 5]` still emitted on every flip.
   - Decision: Deferred deeper Zigbee binding-table (`Mgmt_Bind_req`) inspection and Shelly `2.0.3 -> 2.2.0` firmware update to the upcoming return-spring (*impulsfjäder*) milestone.

2. **Step 2b (`on_off_transition_time` probe):**
   - Live ZHA read of `cluster 0x0008`, `attr 0x0010` on `light.ikea_kids1` returned `'None'` (unset/unsupported on IKEA firmware `0x10021655`). Left all 3 bulbs at their default transition behavior.

3. **T1 (Pass):**
   - Dimmed `light.kids_bedroom_lights` to 10%, flipped physical wall switch OFF then ON: bulbs jumped straight to 100% (`on_level: 254`).
   - Triggered `script.kids_bedroom_morning_wakeup` from OFF: bulbs started visually dim at 1% (HA state shows the 900s transition target `brightness: 254` while fading).

4. **T5a Deviation (IKEA mid-transition suppressed state reporting):**
   - During the T5a test, flipping the wall switch OFF mid-900s fade sent Zigbee `cluster 6 off`, and live ZHA `cluster 6 attr 0` reads confirmed all 3 IKEA bulbs turned off (`Bool.false`).
   - However, all 3 bulbs suppressed their unsolicited Zigbee `off` attribute reports while the 900s transition was active, leaving `light.kids_bedroom_lights` and `light.ikea_kids1..3` as `on` in HA so `kids_bedroom_stop_music_on_lights_off` never triggered.
   - **Plan Deviation Applied:** Updated `kids_bedroom_stop_music_on_lights_off` in [`services/home-assistant/config/packages/kids_bedroom.yaml`](../../config/packages/kids_bedroom.yaml) to also trigger on `binary_sensor.kids_bedroom_shelly_switch_input_0` (`on -> off`, trigger ID `switch_off`), and added a guarded `light.turn_off` resync (`light.kids_bedroom_lights`) when triggered by `switch_off` while `binary_sensor.kids_bedroom_shelly_switch_input_0` is still `off` and `light.kids_bedroom_lights` is still `on`.

## Final Validation Pass

- **T5a (Re-test — Pass):** With `script.kids_bedroom_morning_wakeup` active and music playing, flipping the wall switch OFF immediately stopped `media_player.jukebox_jukebox` and `media_player.kids_bedroom_jukebox_jukebox` (`idle`), stopped the script (`off`), cleared `input_boolean.kids_bedroom_morning_active` (`off`), and resynced `light.kids_bedroom_lights` and `light.ikea_kids1..3` to `off`.
- **T5b (Post-07:15 stop — Pass):** With `input_boolean.kids_bedroom_morning_active == on` and `script.kids_bedroom_morning_wakeup == off`, turning `light.kids_bedroom_lights` off stopped both players (`idle`) and cleared `kids_bedroom_morning_active` (`off`).
- **T6 (Non-morning isolation — Pass):** With `kids_bedroom_morning_active == off`, turning `light.kids_bedroom_lights` off left both players `playing` uninterrupted.
- **T3 (HA-offline resilience — Pass):** With the `homeassistant` container stopped (`exited`), 5 physical ON/OFF wall-switch flips responded as fast as when HA is running (zero multi-second stalls). After `docker start homeassistant`, all kids bedroom entities recovered cleanly with zero `kids_bedroom` errors in container logs.
