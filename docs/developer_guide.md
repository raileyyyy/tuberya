# TuBerya developer guide

TuBerya monitors one pipe segment using ESP32 telemetry, Firebase and a Flutter client. The [documentation index](README.md) points to the detailed policies and rig procedures.

## Local setup

1. From the repository root, check your Flutter installation with `flutter doctor`. The app's [package manifest](../pubspec.yaml) specifies Dart `>=3.10.4 <4.0.0`. Use Chrome for web, an Android SDK and device or emulator for Android, or the Flutter Windows toolchain for a Windows build.
2. Copy [.env.example](../.env.example) to `.env`. The file is a bundled Flutter asset and is ignored by Git. An untouched copy supplies the asset for tests that bypass app startup. To launch the full app, fill in the shared keys and the keys for your target using a Firebase project you can use for development. Keep private keys, service-account credentials and Wi-Fi passwords out of the asset. See [runtime validation](../lib/core/config/env.dart).
3. Configure Firebase Authentication, Cloud Firestore and Realtime Database in the chosen project. For Android, use the project's `google-services.json` for the `com.tuberya.app` package. Accounts need approval to reach monitoring. New resident profiles use the `user` role. Use an approved test `admin` profile to check administrator views. See [account setup and checks](consultation_setup.md).
4. Run `flutter pub get` and choose a target. Fully restart the app after editing `.env`. To check browser push registration, fill in the optional public VAPID key and run `node tool/configure_web_push.cjs` before starting or building for web. See [web push setup](consultation_setup.md#configuration).

| Target | Command |
| --- | --- |
| Web | `flutter run -d chrome` |
| Android | `flutter devices`, then `flutter run -d <device-id>` with the ID from the list |
| Windows | `flutter run -d windows` |

Use the [Android emulator walkthrough](background_alerts.md#testing-locally-with-a-disposable-database) for end-to-end app checks without a rig. The emulator flag is `USE_FIREBASE_EMULATORS`. The default host, `10.0.2.2`, is for an Android emulator. Confirm the app's project ID, emulator host and ports match the servers before seeding data. See [emulator settings](../lib/core/config/firebase_emulators.dart).

## Runtime and storage

| Where | What it does |
| --- | --- |
| Realtime Database `water_monitoring/current` and `water_monitoring/history` | Both sketches publish the latest frame and append to history about every five seconds. Live monitoring subscribes to `current`. |
| Realtime Database `water_monitoring/tdoa/latest` and `water_monitoring/tdoa/calibration` | The capture tool or supported firmware writes a paired recording to `latest`. Calibration holds the pipe geometry, timing correction and optional detection baselines. |
| Flutter monitoring | `MonitoringService` feeds the pure Dart engine. The engine gates frames, calculates interval flow from cumulative totals and board uptime, applies the classifier and tracks sustained conditions. |
| Device storage | The local store keeps device-generated incidents, inbox entries and analytics per account and household. Android can hand monitoring to a foreground service while the app is hidden. |
| Firestore | `profiles`, `user_settings`, `configs` and `reports` hold application records. The alert feed can also read Firestore alerts alongside local incidents. Client rules prohibit creating shared alerts and inbox entries. |
| Cloud Functions | The TypeScript source contains the separate server alert pipeline and FCM delivery path. Automatic cloud alerts remain outside the documented deployment scope. |

## Code and test map

| Area | Start in | Focused checks |
| --- | --- | --- |
| App startup, roles and navigation | [App entry](../lib/main.dart), [routes](../lib/routes/app_routes.dart), [auth service](../lib/features/auth/auth_service.dart), [shells](../lib/shared/layouts/) | `flutter test test/navigation_alignment_test.dart test/frontend_layout_test.dart` and the [account walkthrough](consultation_setup.md#manual-checks-without-iot) |
| Dashboards and telemetry | [Telemetry service](../lib/services/telemetry_service.dart), [frame model](../lib/models/pipe_telemetry.dart), [shared dashboard](../lib/shared/widgets/monitoring_dashboard.dart) | `flutter test test/pipe_telemetry_test.dart test/dashboard_refresh_test.dart` |
| Classification, incident lifecycle and settings | [Detection](../lib/core/detection/), [monitoring engine](../lib/core/monitoring/monitoring_engine.dart), [monitoring service](../lib/services/monitoring_service.dart), [config service](../lib/services/config_service.dart) | `flutter test test/detection test/monitoring test/incident_evidence_test.dart` |
| Alerts, notifications and background handover | [Alert repository](../lib/services/alert_repository.dart), [local store](../lib/services/local_monitoring_store.dart), [background monitor](../lib/services/background_monitor.dart), [phone notifications](../lib/services/leak_alert_notifications.dart) | `flutter test test/alert_repository_test.dart test/alert_screens_test.dart test/background_alerts_test.dart` and the [Android walkthrough](background_alerts.md#testing-locally-with-a-disposable-database) |
| TDOA and waveform capture | [TDOA processor and parsers](../lib/core/tdoa/), [TDOA service](../lib/services/tdoa_service.dart), [rig tools](../tool/rig/) | `flutter test test/tdoa` and `python -I -m unittest discover -s tool/rig/tests` |
| Device Wi-Fi | [Fixed-credentials sketch](../tuberya_final.ino), [setup hotspot sketch](../tuberya_with_dynamic_wifi.ino), [Wi-Fi service](../lib/services/device_wifi_service.dart) | `flutter test test/device_wifi_test.dart` and the [on-board checks](device_wifi_setup.md#checks-on-the-board) |
| Reports and analytics | [Report service](../lib/services/report_service.dart), [PDF generator](../lib/core/utils/report_generator.dart), [analytics](../lib/core/analytics/incident_analytics.dart) | `flutter test test/report_entry_test.dart test/report_generator_test.dart test/analytics_test.dart` |
| Firestore rules and cloud alerts | [Rules](../firestore.rules), [Functions entry](../functions/src/index.ts), [Functions tests](../functions/test/) | See [verification commands](#verification) |

## Verification

Run the commands from the repository root after installing the dependencies for the component you changed.

| Check | Command |
| --- | --- |
| Flutter analysis and full suite | `flutter analyze`, then `flutter test` |
| Dart formatting | `dart format --output=none --set-exit-if-changed <changed-dart-files>` with the actual file paths |
| Firestore permission checks | `firebase emulators:exec --only firestore --project demo-tuberya "node tool/firestore_rules_check.mjs"` |
| Cloud Functions build and unit tests | `npm --prefix functions install`, then `npm --prefix functions test` |
| Cloud Functions integration tests | `npm --prefix functions run test:emulator` uses the `demo-tuberya` project |

The Functions package targets Node.js 22. Firebase emulator commands require Firebase CLI and a compatible Java runtime. Live serial capture needs `pyserial` and the rig. Compile each ESP32 sketch in its own Arduino sketch folder. Keep upload tests on an isolated database because the firmware uses unauthenticated writes. See [rig setup and validation](waveform_capture.md) and [device Wi-Fi setup](device_wifi_setup.md).

Use the test fixtures to reproduce logic changes. A passing fixture test verifies software behavior for the supplied inputs. Use the [physical test plan](physical_test_plan.md) for rig accuracy and the Android walkthrough for service lifecycle checks. Record the firmware version, target and observed result when reporting those checks.

## Reusing this context with AI tools

Open the repository root in the tool. If it uses a different instruction-file convention, attach or point it to [AGENTS.md](../AGENTS.md). Include the task, target platform, observed behavior and any local logs or fixtures you can share.

> Read AGENTS.md and follow the relevant route in docs/README.md. Trace the behavior from the input through the code to the UI or stored record. Make the requested change, run the closest checks and report the results.
