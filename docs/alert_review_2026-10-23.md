# Alert implementation review — 23 October 2026

The normal alert workflow works in the existing automated tests, but robustness checks reproduce failures that should be addressed before treating alerts as dependable during hardware validation. This review changes no application, firmware, deployment, or production data.

## Verification results

| Check | Result |
|---|---|
| Existing backend unit tests (`npm test` in `functions`) | 48 passed |
| Existing database-trigger integration suite (`npm run test:emulator`) | 6 passed |
| Existing Flutter suite (`flutter test --no-pub`) | 189 passed |
| Flutter static analysis, before adding review files | No issues found |
| Added backend robustness checks | 4 failed, reproducing the findings below |
| Added app robustness checks | 2 failed, reproducing the findings below |

The existing emulator suite actually writes firmware-shaped frames to demo Realtime Database, invokes the Cloud Function, and checks Firestore results. It confirms normal readings, spike suppression, sustained suspect creation, escalation without duplicate alerts, recurrence after resolution, and saved inactive-hours scheduling. The added backend checks call the real `processFrame` against the demo Firestore emulator to control delivery order and replay precisely; they do not depend on simulated transaction implementations.

## Findings

### P1 — Repeated or out-of-order deliveries corrupt the reading counters

Source: `functions/src/process.ts:86`, `functions/src/index.ts:36`.

`processFrame` advances counters for every invocation. Neither an event ID nor a last accepted frame timestamp is checked. The transaction protects concurrent database updates, but does not distinguish a new reading from a redelivery or preserve measurement order.

Reproductions:

- Feed the identical suspect frame, with an identical timestamp and uptime, three times: one alert is created despite there being only one distinct reading.
- Feed suspect frames at T+5 s and T+10 s, then an old normal frame at T, then suspect at T+15 s: no alert is created, although the three newer readings are consecutive and abnormal.

Recommended change: deduplicate event/frame identity and define a measurement-order policy inside the transaction. Persist the last accepted frame time independently of counter changes. Pass event identity through the trigger. Explicitly handle delayed data rather than assuming transaction order equals measurement order. Firebase recommends idempotent functions: <https://firebase.google.com/docs/functions/manage-functions>.

### P2 — A telemetry outage does not break the sustained-reading streak

Source: `functions/src/process.ts:86`, `functions/src/process.ts:127`.

Two suspect frames five seconds apart, followed by one an hour later, create an alert. Elapsed time is not considered, so the result is presented as sustained readings even though observation was interrupted. This is independent of duplicate delivery.

Recommended change: define a configurable maximum accepted frame gap appropriate to the five-second upload interval, reset continuity on larger gaps, and track sensor-data freshness separately from incident status. Do not automatically resolve an existing incident merely because telemetry stops.

### P2 — One malformed alert document breaks the entire list update

Source: `lib/models/leak_alert.dart:50`, `lib/services/alert_service.dart:69`.

A document with a valid trigger time but numeric `segment_label` throws a Dart type error because optional text fields are directly cast to `String?`. `fromDocuments` does not catch that failure, so a valid alert beside the malformed row is not returned. Existing tests only cover a missing or invalid trigger time.

Recommended change: validate optional field types or reject malformed rows individually, preserving other valid alerts. Apply this consistently to labels, explanation, suggested action, and creator/resolver fields.

### P2 — An open alert detail screen retains its initial severity and status

Source: `lib/features/resident/screens/alert_detail_screen.dart:19`.

The detail screen copies its initial argument into `_alert` and has no document subscription. A suspect alert escalated by the backend remains suspect on an already-open details page. Even rebuilding the screen with the same alert ID and updated severity leaves the old label, as the added widget check demonstrates. Resolution performed elsewhere is likewise not reflected live.

Recommended change: subscribe to the specific alert document by ID, preserve loading/error/deletion handling, and synchronize incoming widget updates if the widget continues to accept a complete alert. Retain the admin-only resolve action.

### P2 — Missing measurements can be classified or described as normal

Source: `functions/src/detection.ts:60`, `functions/src/detection.ts:205`, `lib/features/resident/screens/alerts_screen.dart:72`.

`{}` is accepted as a sensor frame with no indicators and evaluated as `normal`. This can reset detection counters without evidence of healthy readings. Separately, an empty alert query renders “Your pipeline is currently normal” without checking whether telemetry is fresh or sensors are available. The latter is a source-review finding; the added backend check reproduces the empty-frame evaluation.

Recommended change: distinguish unavailable/unknown telemetry from evaluated normal measurements. An empty alert list should say only that no active alerts are recorded, unless healthy, recent telemetry has also been established.

## Existing limitations relevant to the upcoming rig tests

- Alerts are in-app records; Firebase Cloud Messaging and background phone notifications are not implemented.
- Thresholds remain provisional, including the 70 PSI pressure baseline. Software tests establish behavior against those values, not physical leak-detection accuracy.
- `tuberya_final.ino` reports `pressureAvailable = true`; an unplugged pressure sensor may appear as a pressure drop.
- The backend targets one household and one pipe segment.
- Production Firestore/Realtime Database security rules are absent from this repository. Emulator tests run with permissive rules and therefore do not establish resident/admin authorization or prove that deployed clients can read/resolve alerts.
- No production deployment, signed-in device session, closed-app notification test, or physical leak experiment was performed.

## Reproduce the added checks

The failing checks are deliberately separate from the existing default suites, so they document defects without changing the normal test commands.

From `functions`:

```powershell
npm run build
firebase emulators:exec --project demo-tuberya --only firestore "node --test --test-concurrency=1 lib/test/review/alert_robustness.test.js"
```

From the repository root:

```powershell
flutter test --no-pub tool/alert_review_test.dart
```

Expected current result: four backend failures and two app failures. Turn these checks green when implementing the fixes; retain them as regression coverage.

## Status update — 29 October 2026

App-side findings are fixed and kept as regression tests; the backend findings remain open in the undeployed function.

| Finding | Status |
|---|---|
| P1 duplicate / out-of-order deliveries | Fixed in the app classifier (`lib/core/monitoring/frame_gate.dart`); covered by `test/monitoring/monitoring_engine_test.dart`. Backend unchanged. |
| P2 outage does not break the streak | Fixed in the app (`SustainedTracker`, continuity gap); covered by engine tests. Backend unchanged. |
| P2 malformed alert field breaks the list | Fixed (`LeakAlert.fromDocument` type-checks optional fields). `tool/alert_review_test.dart` passes; also in `test/alert_repository_test.dart`. |
| P2 open detail screen keeps old state | Fixed (`didUpdateWidget` plus per-record subscription). `tool/alert_review_test.dart` passes. |
| P2 missing measurements read as normal | Fixed in the app: an empty frame is never classified; empty lists no longer say the pipeline is normal. Backend `{}` evaluation unchanged. |

See `docs/detection_policy.md` and `docs/milestone_checklist.md`.
