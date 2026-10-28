# Software milestone checklist: app-side leak classification

Date: 29 October 2026. This checklist records software work and the tests that exercise it. It does not assign a completion percentage, claim ISO/IEC certification or conformity, or claim measured hardware accuracy. The categories below are the study's evaluation areas: the ISO/IEC 25010 quality characteristics selected in the manuscript (functional suitability, security, usability, reliability, maintainability) and the ISO/IEC 30141 architectural perspective (components and responsibilities, communication paths, measurement and integration).

Abbreviations: **FS** functional suitability, **SEC** security, **USE** usability, **REL** reliability, **MNT** maintainability (ISO/IEC 25010); **ARCH** components and responsibilities, **COMM** communication paths, **MEAS** measurement and integration (ISO/IEC 30141 perspective).

## Traceability

| ID | Objective or finding | Category | Existed before | Added in this milestone | Evidence | Remaining limitation | Deferred physical / infrastructure |
|---|---|---|---|---|---|---|---|
| M1 | Two G1 flow sensors before and after the segment | ARCH, FS | Firmware uploads `flow_in` and `flow_out`; parser read both rates; dashboard mapped one flow sensor | Inlet/outlet identity in `PipeSegment`, `SensorNode` and dashboard; inlet, outlet and signed difference shown | `test/pipe_telemetry_test.dart`, `test/dashboard_refresh_test.dart`, `test/monitoring/monitoring_status_card_test.dart` | Firmware sends no device or household ID; one segment only | Install-orientation check of both sensors |
| M2 | Missing readings must not read as zero | REL, MEAS | Missing flow defaulted to 0.0 | `Measurement` quality (missing, malformed, non-finite, negative, unavailable); valid zero preserved; raw payload kept | `test/pipe_telemetry_test.dart` (data quality group) | Firmware health flags for flow and pressure are hard-coded true | Detect disconnected sensors in firmware |
| M3 | Short 20 ms flow window is unsuitable as evidence | MEAS, COMM | Not addressed in the app | Interval-average flow from cumulative totals over board uptime; reboot, counter decrease, duplicate, gap and too-short intervals labelled and never averaged | `test/detection/flow_interval_test.dart` | 32-bit float totals lose resolution above ~8,000–16,000 L since boot | Flow calibration of both channels; timing trace of the sensor loop |
| M4 | Classify Normal / Suspect / Leak Detected from differential flow | FS | Server function (undeployed) used inlet flow at night and two-of-three | Pure Dart classifier: signed Qin − Qout, T = max(a, r·max(Qin,Qout)), explicit pressure baseline, vibration A/B as one modality, three-of-three for Leak Detected, separate availability, reasons, versions, provenance | `test/detection/leak_classifier_test.dart` (matched flow, imbalance, near-zero, outlet > inlet, boundaries, missing sensors, inactive hours, time zone) | Thresholds are provisional; policy not validated | Controlled leak/no-leak experiments to set thresholds and baseline pressure |
| M5 | Sustained condition separate from one reading | FS, REL | Server counted 3 invocations | Duration-based streak between server timestamps; continuity gap; settling window; Suspect/Leak only when sustained; "checking" state shown before | `test/monitoring/monitoring_engine_test.dart` | Only while the app is open | — |
| M6 | Review P1: duplicate or out-of-order deliveries | REL | Open in backend | Frame gate rejects repeats and older frames before any counter changes | Engine tests "replaying one abnormal frame…", "a late older frame…"; `tool/alert_review_test.dart` cases ported | Backend function unchanged (undeployed) | Fix backend if Option A is deployed |
| M7 | Review P2: outage must break a streak; stale data | REL, COMM | Open in backend | Gap breaks streak; stale frames on server-corrected time never classified; refresh never advances counters | Engine tests "a long telemetry outage…", "stale frames…", "refreshing never advances…" | — | — |
| M8 | Review P2: missing data treated as normal; empty list says "normal" | REL, USE | "Your pipeline is currently normal" on empty list | Empty frame → Insufficient Data / waiting; empty lists say no incidents are recorded, not that the pipe is normal; Offline/Stale/Insufficient never shown as Normal | Engine "empty object…", `test/alert_screens_test.dart`, status card tests | — | — |
| M9 | Settings: tolerances, sustained, gap, stale, rearm, settling; old configs | FS, MNT | Thresholds and inactive hours editable | `configs/{id}.detection` (schema 1); legacy absolute-flow thresholds kept and never reinterpreted; invalid maps fall back with a warning; two-step save reports rules rejection | `test/detection/detection_settings_test.dart`; emulator rules check | Saving the detection map needs the updated rules deployed | Deploy `firestore.rules` (manual, outside this task) |
| M10 | Inactive hours across midnight, explicit time zone | FS | Window stored; server used Asia/Manila | Household zone (Asia/Manila, fixed UTC+08:00) for the window; sensitivity divides tolerances and thresholds; daytime detection remains | Classifier tests "inactive hours…", "household zone…" | Fixed offset only (no DST support) | — |
| M11 | Incidents: one per segment, escalation, admin-only resolution, rearm, no auto-resolve, persistence | FS, REL, SEC | Server-function design; in-memory mock alerts | Device-local incidents per account/household/source; deterministic decisions; persisted rearm state; restart cannot continue a streak | Engine "resolution, recovery and rearm" group; `test/monitoring/monitoring_service_test.dart` | Device-local: not shared between devices; residents' device incidents need an admin on that device | Shared design in `docs/shared_alert_design.md`; Blaze billing for Option A |
| M12 | Inbox and notification privacy | SEC, USE | Server inbox (read/unread); privacy toggle for push previews | Device inbox entries (deduplicated by event ID), in-app previews obey the details setting; local entries labelled and kept apart from FCM | Service tests "inbox entries…", "generic previews…" | No system notification or push for device incidents | FCM push needs a server |
| M13 | Dashboard explains the condition | USE | Readings and alert list | Status card (green/yellow/red; neutral offline/stale/waiting/insufficient), reasons, missing evidence, diagnostics, versions, open incident shown separately, simulation label; 320 px at 2× text | `test/monitoring/monitoring_status_card_test.dart`, `test/navigation_alignment_test.dart` | — | Usability evaluation with residents |
| M14 | History, analytics and periods | FS | Seeded incident, in-memory readings, "Custom" not working | Persisted incidents only; Today/7/30 days/custom range in household days; counts, resolution rate, previous-period change; simulated excluded by default; hourly pressure aggregates of accepted frames only | `test/analytics_test.dart` | Pressure history covers only time the app was open on this device | — |
| M15 | PDF report evidence | FS, MNT | Template with eight fields | Same template; inlet/outlet, signed difference, flow basis, pressure/vibration evidence, reasons, source, algorithm and configuration versions; simulated labelled and excluded from "Select all" | `test/report_generator_test.dart` | — | — |
| M16 | Review P2: malformed alert row; stale detail screen | REL | Open | Optional fields type-checked; detail screen adopts updated records | `test/alert_repository_test.dart`; `tool/alert_review_test.dart` now passes | — | — |
| M17 | Self-service display name; fixed roles; account isolation | SEC, USE | Admin could edit residents; rules allowed owner name change | Name editing for residents and admins with validation; phone still only via SMS verification; local data scoped by account | Service test "records are isolated by account…"; emulator rules check (owner name allowed; role/household/other users denied) | — | — |
| M18 | Firestore rules consistency for changed config | SEC | Rules rejected unknown config keys | `isValidDetection` with types and ranges; alerts and inbox creation still denied; reports unchanged | `tool/firestore_rules_check.mjs` (23 checks, emulator) | Not deployed | Rules deployment and review |
| M19 | TDOA scope: segment only | FS | Live panel waited for recordings; alerts showed "segment only" | Segment identity and TDOA status shown separately in alerts and reports; unvalidated estimates labelled; detection independent of TDOA | `test/alert_repository_test.dart` (localization group), existing `test/tdoa/` | Live waveform capture absent in firmware | Paired-waveform firmware, rig calibration, position accuracy tests |
| M20 | Offline ML compared with the threshold baseline | FS, MEAS | Grouped split; majority baseline; LR and RF | Static threshold baseline scored on the same folds and held-out trials; precision, recall, F1, confusion counts, false-alarm rate, sustained false alarms per hour; simulation labelled | `ml/test_workflow.py` (12 tests) | Template lacks cumulative totals; simulated data cannot validate hardware | Independently labelled field trials |
| M21 | Simulation without hardware | USE, MNT | TDOA simulation panel | Explicit per-account simulation mode with labelled firmware-shaped frames; stored apart from live | Service test "simulation mode is labelled…" | — | — |
| C1 | Consultation: approval, verification, roles, privacy, thresholds, inactive hours, alert details, dark mode | SEC, USE, FS | Implemented earlier | Preserved; inactive-hours and threshold wording updated | Full Flutter suite | — | Real SMS needs billing |
| C2 | Panel comment: device power and physical security | ARCH | Not addressed | Not addressed (out of software scope) | — | — | Enclosure, power supply, tamper protection |

## Software acceptance commands

| Check | Command |
|---|---|
| Static analysis | `flutter analyze --no-pub` |
| All Flutter tests | `flutter test --no-pub` |
| Earlier review checks | `flutter test --no-pub tool/alert_review_test.dart` |
| Formatting of files changed here | `dart format --output=none --set-exit-if-changed <files>` |
| Firestore rules (emulator only) | `firebase emulators:exec --only firestore --project demo-tuberya "node tool/firestore_rules_check.mjs"` |
| ML workflow | `python -m unittest test_workflow` from `ml/` with `ml/requirements.txt` installed |

Backend tests were not run: no files under `functions/` changed.

## Demonstration without hardware

1. Sign in with an approved account. The dashboard shows **Waiting for readings** or **Stale** when the ESP32 is off — never Normal.
2. Open Settings (resident) or the Settings tab (admin) → **Simulation mode (demo)** → turn it on. A **SIMULATION** chip appears on the dashboard; frames arrive about every 5 s.
3. Scenario **Normal household use (matched flow)**: inlet and outlet about 6 L/min, difference near zero, status **Normal**. Tap **Why this condition?** to see the three evidence lines and the configuration version.
4. Scenario **Flow imbalance without corroboration**: status shows **Checking unusual reading** with progress, then **Suspect** after 30 s. An inbox entry and an in-app notice appear; with "Show details in push previews" off, the notice is generic.
5. Scenario **Leak with flow, pressure and vibration evidence**: the open incident escalates to **Leak Detected** (no duplicate). Open it from the dashboard to see evidence, segment identity and "TDOA localization unavailable".
6. Scenario **Outlet reads higher than inlet** or **Outlet sensor and Sensor B missing**: **Insufficient Data**, with the diagnostic or missing evidence listed.
7. Switch back to **Normal household use**: the condition returns to Normal while the incident stays open until an admin resolves it (admin: **Mark as Resolved**).
8. Admin → Analysis: switch periods and a custom range; simulated incidents appear only with **Include simulated incidents**. Admin → Reports → export: simulated incidents are listed separately and labelled SIMULATED in the PDF.
9. Turn simulation off. Simulated records stay separate from live ones.

## Deferred physical validation and infrastructure

- Calibrate both flow channels (pulses per litre), verify sensor direction, and measure the rig's normal line pressure to replace the 70 PSI placeholder baseline.
- Run controlled, independently labelled leak and no-leak trials with ordinary use, pump and valve changes, knocks, sensor disconnection and network interruption; set thresholds from development trials and report precision, recall, F1 and false alarms on separate test trials.
- Firmware (not changed here): report real sensor health, add device/household identity, consider authenticated RTDB writes, and add paired-waveform capture for TDOA.
- Deploy the updated `firestore.rules` after review; Cloud Functions and FCM push for closed-app alerts require billing (see `docs/shared_alert_design.md`).
- Usability evaluation with residents and administrators.
