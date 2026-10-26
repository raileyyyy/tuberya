# Leak alert function

Cloud Functions processing is outside the current project scope because billing
is disabled. The code below is retained for reference and is not deployed.

`evaluateLeakAlerts` is a Firebase Cloud Function. It turns the ESP32's live readings into leak alerts that residents and admins see in the app. It needs no firmware change: it reads the frame `tuberya_final.ino` already writes every 5 s.

```
ESP32 ──every 5 s──▶ RTDB /water_monitoring/current
                         │  (write trigger)
                         ▼
              evaluateLeakAlerts (asia-southeast1)
                │ reads configs/{household}     (schedule, overrides)
                │ reads/writes alert_state/…    (consecutive-reading counters)
                ▼
              Firestore alerts/{id} ──live──▶ app: dashboard, Active Alerts,
                                                    Alert History, Settings
```

| Part | Location |
|---|---|
| Function source | `functions/src/` (`index.ts`, `process.ts`, `detection.ts`, `lifecycle.ts`, `alert_document.ts`, `config.ts`) |
| Function tests | `functions/test/unit/`, `functions/test/integration/` |
| Firebase project config | `firebase.json`, `.firebaserc` |
| App: reading and resolving alerts | `lib/services/alert_service.dart`, `LeakAlert.fromDocument` in `lib/models/leak_alert.dart` |
| App tests | `test/leak_alert_document_test.dart`, `test/alert_service_test.dart`, `test/alert_screens_test.dart` (shared helper `test/support/alert_fixture.dart`) |

---

## How it decides

**Per-sensor indicators.** These use the app's existing thresholds from `sensor_thresholds.dart`. All of them are placeholders that have not been calibrated against the rig.

| Indicator | Measured value | Suspect from | Leak from | When it is checked |
|---|---|---|---|---|
| Inlet flow | `flow_in.flow_rate_lpm` | 2.0 L/min | 5.0 L/min | Inactive hours only. Daytime flow is normal water use. |
| Pressure drop | 70 PSI − `pressure.pressure_psi` | 10 PSI | 25 PSI | Always. Skipped when `pressure.available` is false. |
| Vibration A / B | `vibration_x.rms_m_s2` | 0.8 m/s² | 2.0 m/s² | Always. Skipped when that MPU6050 is unavailable. |

During **inactive hours** (default 22:00–06:00 Asia/Manila), the pressure and vibration thresholds are divided by `boost_multiplier` (default 2). These are the same settings the System Config screen saves to `configs/{householdId}`.

**One reading's level.** A reading is **leak** when at least 2 *different* sensor types (flow, pressure, vibration) are at leak level at the same time. The two vibration sensors count as one type. If only one type is abnormal, even at leak level, the reading is **suspect**.

**Alert lifecycle:**
1. **Raise.** An alert is raised only after **3 consecutive** abnormal readings (about 15 s), so a single spike never raises one.
2. **One per segment.** If the condition worsens, an active `suspect` alert is upgraded to `leak_detected` (`escalated_at` is set) rather than duplicated.
3. **Resolving.** Alerts never resolve themselves. An admin resolves them in the app. If the condition is still going on when the alert is resolved, it is *not* raised again. It has to clear and come back first.
4. **Recurrence.** If the condition clears and comes back while the alert is still open, `last_triggered_at` is updated.

**Settings.** Optional per-household overrides go in `configs/{householdId}`. Invalid values are ignored and logged.

```json
{
  "inactive_start": "22:00", "inactive_end": "06:00",
  "boost_multiplier": 2.0, "is_enabled": true,
  "timezone": "Asia/Manila",
  "alert_thresholds": {
    "flow_suspect_lpm": 2.0, "flow_leak_lpm": 5.0,
    "pressure_baseline_psi": 70.0,
    "pressure_drop_suspect_psi": 10.0, "pressure_drop_leak_psi": 25.0,
    "vibration_suspect_m_s2": 0.8, "vibration_leak_m_s2": 2.0
  },
  "alert_policy": { "trigger_frames": 3, "min_groups_for_leak": 2 }
}
```

`functions/test/unit/parity.test.ts` reads the Dart source. It fails if the function's defaults drift from `sensor_thresholds.dart`, `SensingSchedule.defaults`, or the app's household and segment IDs.

---

## Data written

**`alerts/{alertId}`.** The function creates these, the app reads them, and admins resolve them. The shared example is `functions/test/fixtures/alert_document.json`, and both the function test and the Dart test check against it.

| Field | Meaning |
|---|---|
| `household_id`, `pipe_segment_id`, `segment_label` | `household-1`, `segment-1`, "Main Line (Sensor A - Sensor B)" |
| `severity` | `suspect` or `leak_detected` |
| `status` | `active` or `resolved` |
| `triggered_at`, `last_triggered_at`, `escalated_at` | Timestamps taken from the reading's server time |
| `explanation`, `suggested_action` | Plain-language text listing the readings that crossed a threshold |
| `indicators[]`, `readings`, `inactive_hours`, `detection` | Evidence behind the alert, with the thresholds that applied |
| `resolved_at`, `resolved_by` | Set by the app when an admin resolves the alert |
| `created_by`, `source` | `system`, `water_monitoring/current` |

**`alert_state/{householdId}_{segmentId}`** holds the consecutive-reading counters and the open alert's ID. Only the function uses it.

**Cost.** Each reading costs one Firestore read. Writes happen only when something changes, so a normal segment costs none. At one frame every 5 s that is about 17,300 invocations and reads per day, plus a config read once a minute.

---

## Firestore security rules (merge, don't overwrite)

The production rules were retrieved and merged into `firestore.rules` on 2026-10-27. The reports rules were preserved. `firebase.json` now points to that file. Before future rule changes, compare the current published rules and preserve unrelated modules. The following illustrates the alert permissions:

```
// Inside: match /databases/{database}/documents { ... }
function profile() {
  return get(/databases/$(database)/documents/profiles/$(request.auth.uid)).data;
}
function isApproved() {
  return request.auth != null && profile().status == 'approved';
}
function isAdmin() {
  return isApproved() && profile().role == 'admin';
}
// Residents without a household_id use the default household, as the app does.
function inMyHousehold(householdId) {
  let mine = profile().get('household_id', null);
  return householdId == mine || (mine == null && householdId == 'household-1');
}

match /alerts/{alertId} {
  allow read: if isAdmin() || (isApproved() && inMyHousehold(resource.data.household_id));
  // Admins may only resolve; the function (Admin SDK) does everything else.
  allow update: if isAdmin()
    && request.resource.data.diff(resource.data).affectedKeys()
         .hasOnly(['status', 'resolved_at', 'resolved_by'])
    && request.resource.data.status == 'resolved';
  allow create, delete: if false;
}
match /alert_state/{doc} {
  allow read, write: if false;
}
```

---

## Testing

```bash
cd functions
npm install
npm test               # Backend unit tests
npm run test:emulator  # Optional; only run when explicitly requested
cd ..
flutter test test/leak_alert_document_test.dart test/alert_service_test.dart test/alert_screens_test.dart
```

The emulator tests run against the `demo-tuberya` project and never touch real resources. They need Java 11+ and the Firebase CLI. The emulator only fires database triggers registered in `us-central1`, so the function picks that region when `FUNCTIONS_EMULATOR=true`. A unit test checks that the deployed definition stays in `asia-southeast1`.

---

## Deployment requirements (outside current scope)

Do not deploy while billing remains disabled.

1. Cloud Functions require the **Blaze (pay-as-you-go)** plan on `tuberya-b698f`.
2. Merge the security rules above.
3. Run `firebase deploy --only functions`. `--only functions` leaves the separately configured Firestore rules unchanged. The function runs on Node 22 in `asia-southeast1`, the same region as the Realtime Database.
4. Watch it with `firebase functions:log --only evaluateLeakAlerts`.

---

## Known limitations

- **Automatic cloud alerts and notifications are excluded.** The app has a notification inbox and Firebase Cloud Messaging registration. The server functions remain undeployed while billing is disabled.
- **Thresholds are placeholders.** In particular, the 70 PSI pressure baseline must be checked against the rig's real line pressure. If the normal pressure is well below 70 PSI, every reading will show a pressure drop.
- **The firmware always reports the pressure sensor as available** (`pressureAvailable = true`). An unplugged sensor reads 0 PSI, which looks like a large drop.
- **One household and one segment**, because the firmware does not send a device or household ID.
- **No location yet.** Alerts identify the segment, not a position along it. TDOA localization is separate work.
