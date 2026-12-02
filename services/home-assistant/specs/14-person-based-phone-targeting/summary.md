# HA-14: Person-Based Phone Targeting — Summary

## What Changed

1. **Dynamic Notification Package ([`services/home-assistant/config/packages/mobile_notifications.yaml`](../../config/packages/mobile_notifications.yaml)):**
   - Added `script.notify_grimur` (`mode: parallel, max: 10`) resolving `notify.mobile_app_<device_name | slugify>` targets dynamically from `!secret phone_person`'s `device_trackers` (filtered to devices exposing a `notify.*` entity), preserving `title`, `message`, and full `data:` payloads (`actions`, `tag`, `group`, `channel`, `importance`, `priority`, `ttl`, `push`, `clear_notification`).
2. **Battery Exclusions & Alerts ([`services/home-assistant/config/packages/battery_reminder.yaml`](../../config/packages/battery_reminder.yaml)):**
   - Replaced hardcoded phone battery entities in `group.battery_monitor_exclusions` (`entities: []`) with dynamic exclusion of all entities attached to any `states.person`'s `device_trackers`, exposed via `excluded_entities` on `sensor.devices_with_low_battery`.
   - Routed `script.battery_send_notification` through `script.notify_grimur`.
3. **Medication Reminder ([`services/home-assistant/config/packages/medication_reminder.yaml`](../../config/packages/medication_reminder.yaml)):**
   - Added template sensor `sensor.grimur_phone_battery_state` resolving `^sensor\..*_battery_state(_\d+)?$` from `!secret phone_person`'s tracked devices, and updated `medication_morning_off_charger` to trigger on it with `not_from: ["unknown", "unavailable"]` and `trigger.from_state is not none`.
   - Updated `binary_sensor.phone_at_home` to resolve `^sensor\..*_wi_?fi_connection(_\d+)?$` from `!secret phone_person`'s tracked devices.
   - Updated `medication_nfc_scanned` to validate `trigger.event.data.device_id` against `device_id`s derived from `!secret phone_person`'s `device_trackers`.
   - Switched `medication_mark_taken` and `medication_send_reminder` to `script.notify_grimur`.
4. **Maintenance & Water Leak Packages:**
   - Updated [`services/home-assistant/config/packages/maintenance_reminder.yaml`](../../config/packages/maintenance_reminder.yaml) and [`services/home-assistant/config/packages/water_leak_alarm.yaml`](../../config/packages/water_leak_alarm.yaml) to call `script.notify_grimur`.
5. **Gitignored Local Config (`secrets.yaml`, `notify.yaml`, `automations.yaml`):**
   - `secrets.yaml`: replaced `phone_charging_sensor`, `phone_wifi_sensor`, `phone_notify_service`, and `phone_device_id` with `phone_person` (`person.<primary_person_id>`).
   - `notify.yaml`: updated `grimur_mobile_phones` to `mobile_app_pixel_7` for Uptime Kuma.
   - `automations.yaml`: removed legacy `Medication Reminder` (`1725909754047`) and switched `Beszel Notifications` (`1775551913301`) and `AutoUpdater Notifications` (`1775849100454`) to `script.notify_grimur`.

## Why It Was Changed

- Changing phones previously required updating hardcoded device names, sensor entity IDs, and device IDs across multiple HA config files. Deriving them from the Person entity under **Settings → People** centralizes phone swaps to a single UI update.
- `notify.send_message` (`notify.pixel_7_2`) was evaluated and rejected because `MobileAppNotifyEntity` does not accept `data:` payloads required for interactive notification buttons and critical water-leak alerts.
- Because `mobile_app` keys `targets` by `device_name`, reusing the `Pixel 7` hardware required removing the retired `Pixel 7` (and `Pixel 7a`) Mobile App integration entries so `notify.mobile_app_pixel_7` targets only the active registration.

## New Secrets / Variables Created

- **`phone_person`** in gitignored `services/home-assistant/config/secrets.yaml` (set to the primary user's `person.<id>` entity so no personal names are committed to tracked files).
- Removed retired `secrets.yaml` keys: `phone_charging_sensor`, `phone_wifi_sensor`, `phone_notify_service`, `phone_device_id`.

## `ARCHITECTURE.md` & `global.env` Impact

- **Neither [`ARCHITECTURE.md`](../../../../ARCHITECTURE.md) nor [`global.env`](../../../../global.env) requires an update.**
