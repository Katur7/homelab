# HA-14: Person-Based Phone Targeting

## Context
Previously, changing phones required updating hardcoded `pixel_7a` device names, entity IDs, and device IDs across multiple Home Assistant files (`notify.yaml`, `secrets.yaml`, `automations.yaml`, `packages/battery_reminder.yaml`) and UI Person settings.

The new phone (`Pixel 7`, `device_tracker.pixel_7_2`) is now registered and assigned to the primary user's Person entity in **Settings → People**.

### Feasibility Analysis (Verified Against HA `2026.11.1`)
Home Assistant exposes `state_attr(person_entity, 'device_trackers')`, which allows Jinja templates to dynamically resolve:
1. **`device_id`** via `map('device_id')` — eliminates `phone_device_id` in `secrets.yaml` for NFC tag validation.
2. **Phone entities** (`*_battery_state*`, `*_wi_fi_connection*`, `*_battery_level*`) via `map('device_entities')` — eliminates `phone_charging_sensor`, `phone_wifi_sensor`, and hardcoded phone battery entity exclusions.
3. **Push notification targets** (`notify.mobile_app_<device_name | slugify>`) via `device_attr(dev_id, 'name') | slugify` inside a central notification script.

### Two Important Platform Constraints Found
1. **`notify.send_message` (`notify.pixel_7_2`) cannot replace `notify.mobile_app_*`:**
   - Inspected `homeassistant/components/mobile_app/notify.py`: `MobileAppNotifyEntity.async_send_message(self, message, title=None)` does **not** accept `data:` (action buttons, `channel`, `group`, `importance`, `priority`, `ttl`, `push.sound.critical`, or `clear_notification`).
   - Rich mobile notifications must continue calling `notify.mobile_app_<slug>`.
2. **`Pixel 7` Device Name collision in `mobile_app`:**
   - `push_registrations()` in `mobile_app/notify.py` keys `targets` by `entry.data["device_name"]`.
   - Both the existing household `Pixel 7` and the newly signed-in `Pixel 7` currently have `device_name: "Pixel 7"`, so `notify.mobile_app_pixel_7` collides (only one registration wins in `targets`, and `notify.mobile_app_pixel_7_2` does not exist).
   - **Resolution (Reused Hardware):** Since the new phone is the same physical `Pixel 7` previously registered under another household entry (last active July 2026), keeping the device name `"Pixel 7"` is safe **once the retired `Pixel 7` Mobile App entry (and retired `Pixel 7a` entry) are deleted** under **Settings → Devices & services → Mobile App**. That leaves a single `Pixel 7` registration and makes `notify.mobile_app_pixel_7` unambiguous.

---

## Intended Changes

### 1. Prerequisite (Manual — HA UI Cleanup)
1. Under **Settings → Devices & services → Mobile App**, delete the two retired entries (`Pixel 7a` and the older July `Pixel 7`), leaving only the newly signed-in `Pixel 7` (`device_tracker.pixel_7_2`).
2. Confirm `notify.mobile_app_pixel_7` delivers notifications to the phone via **Developer Tools → Actions**.

### 2. Gitignored Secrets (`services/home-assistant/config/secrets.yaml`)
- Add `phone_person: person.<primary_person_id>` (keeps personal identifier out of git-tracked YAML per `AI_INSTRUCTIONS.md`).
- Remove retired device-specific keys once migrated: `phone_charging_sensor`, `phone_wifi_sensor`, `phone_device_id`, `phone_notify_service` (retaining `home_wifi_ssid` and `medication_nfc_tag_id`).

### 3. Shared Dynamic Notification Package (`services/home-assistant/config/packages/mobile_notifications.yaml`)
- Create `script.notify_grimur` accepting `message` (required), `title` (optional), and `data` (optional object).
- Dynamically resolve all `mobile_app` devices linked to `!secret phone_person` via `device_trackers` → `device_id` → filter devices that expose a `notify.*` entity → build `notify.mobile_app_{{ device_attr(dev_id, 'name') | slugify }}`.
- Loop over resolved services (`continue_on_error: true`) forwarding `message`, `title` (when non-empty), and `data` (when provided).

### 4. Dynamic Battery Exclusions (`services/home-assistant/config/packages/battery_reminder.yaml`)
- Replace static phone entries in `group.battery_monitor_exclusions` (`entities: []`, kept for any future manual non-phone exclusions) with dynamic exclusion of all battery sensors belonging to devices linked to any `states.person` entity:
  `states.person | map(attribute='attributes.device_trackers') | reject('none') | sum(start=[]) | map('device_id') | reject('none') | unique | map('device_entities') | sum(start=[])`
- Point `script.battery_send_notification` at `script.notify_grimur`.

### 5. Dynamic Medication Sensors & NFC Guard (`services/home-assistant/config/packages/medication_reminder.yaml`)
- Add template sensor `sensor.grimur_phone_battery_state` resolving `^sensor\..*_battery_state(_\d+)?$` from `!secret phone_person`'s tracked devices, and trigger `medication_morning_off_charger` on `sensor.grimur_phone_battery_state` `to: "discharging"`.
- Update `binary_sensor.phone_at_home` to resolve `^sensor\..*_wi_?fi_connection(_\d+)?$` from `!secret phone_person`'s tracked devices (`true` if any matches `!secret home_wifi_ssid`).
- Update `medication_nfc_scanned` condition to check `trigger.event.data.device_id in (state_attr(target_person, 'device_trackers') | default([], true) | map('device_id') | reject('none') | list)`.
- Route `medication_mark_taken` (`clear_notification`) and `medication_send_reminder` through `script.notify_grimur`.

### 6. Maintenance & Water Leak Packages
- [`services/home-assistant/config/packages/maintenance_reminder.yaml`](../../config/packages/maintenance_reminder.yaml): replace `!secret phone_notify_service` calls with `script.notify_grimur`.
- [`services/home-assistant/config/packages/water_leak_alarm.yaml`](../../config/packages/water_leak_alarm.yaml): replace `notify.grimur_mobile_phones` calls with `script.notify_grimur`.

### 7. UI Automations (`services/home-assistant/config/automations.yaml`, gitignored)
- Update `Beszel Notifications` and `AutoUpdater Notifications` to call `script.notify_grimur`.
- Remove legacy `Medication Reminder` (`id: '1725909754047'`, superseded by `packages/medication_reminder.yaml`).

### 8. Uptime Kuma & `notify.yaml` (Option B Selected)
- Keep `notify.grimur_mobile_phones` in `services/home-assistant/config/notify.yaml` pointing to `mobile_app_pixel_7` solely for Uptime Kuma (`service=grimur_mobile_phones`), while all HA automations and packages use `script.notify_grimur`.

---

## Impact on Other Services
- **Beszel / AutoUpdater:** Webhook automations in `automations.yaml` continue using their existing webhook IDs; only the outbound action changes to `script.notify_grimur`.
- **Uptime Kuma:** Unchanged — continues calling `notify.grimur_mobile_phones` via `notify.yaml`.
- **Repo Privacy:** `person.<id>` and personal names remain strictly in gitignored `secrets.yaml` and `.storage/person`; git-tracked packages contain only `!secret phone_person` and generic `states.person` templates.

---

## Validation
1. Verify `notify.mobile_app_pixel_7` targets the active phone once the retired Mobile App entries are deleted.
2. Run `./scripts/ha-reload.sh` (validates YAML via `/api/config/core/check_config` and reloads).
3. Test `script.notify_grimur` via **Developer Tools → Actions** (plain message + interactive notification action + `clear_notification`).
4. Verify `sensor.grimur_phone_battery_state`, `binary_sensor.phone_at_home`, and `sensor.devices_with_low_battery` states via `/api/states`.
5. Trigger/verify Medication NFC scan guard, Maintenance reminder action, Water Leak test notification, Beszel/AutoUpdater webhook delivery, and Uptime Kuma test alert.

---

## Rollback
1. Revert tracked files via `git checkout HEAD -- services/home-assistant/config/packages/`.
2. Restore previous `services/home-assistant/config/secrets.yaml`, `notify.yaml`, and `automations.yaml` values (pointing directly to `mobile_app_<new_slug>` / new sensor IDs).
3. Run `./scripts/ha-reload.sh` to validate and reload configuration.
