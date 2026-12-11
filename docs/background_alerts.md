# Leak alerts on the phone (Android)

TuBerya's Android background service watches sensor readings and posts notifications on the phone. The service is designed to continue after the app is swiped away and to restart when the phone reboots. On-device verification is pending.

## How it works

- **Turning it on.** In Notifications, switch on **Leak alerts on this phone**. The app asks to allow notifications and to be exempt from battery optimisation. Turning the switch off, signing out, or an account that is not approved or not email-verified stops it.
- **Foreground service.** While leak alerts are on, an Android foreground service runs with a quiet, ongoing "TuBerya is monitoring" notification. Android requires this notification for an app that keeps working in the background. The service uses the `specialUse` type, because `dataSync` services are limited to six hours a day on Android 15 and later.
- **Two monitors, one active.** The app monitors while it is on screen, as before. When it leaves the screen, it pauses, saves its records and hands over to the service. When it returns, the service pauses and hands back. Both use the same detection code and the same local incident store, so an incident is recorded and announced once. If the app is killed while on screen, the service takes over after 60 seconds without the app's heartbeat.
- **Notifications.** Each new incident event (Suspected Leak, Leak Detected, escalation, recurrence) posts a high-priority notification on the **Leak alerts** channel. Notifications for the same incident replace each other instead of stacking. With **Show details** off, the notification is titled "TuBerya" and says only that a monitoring condition needs attention. Tapping it opens Notifications. While the app is on screen, the same events appear as snack bars, as before.
- **Restarts.** The service is configured to start again after a reboot or app update.

Code: `lib/services/background_monitor.dart` (service, handover), `lib/services/leak_alert_notifications.dart` (notifications), `lib/main.dart` (lifecycle). Tests: `test/background_alerts_test.dart`.

## Limits

- **Android only.** Web and Windows keep the in-app notices.
- **Force stop ends it.** Android stops all of an app's work after **Force stop** in its settings, and some phone makers stop background apps aggressively. Setting TuBerya's battery use to **Unrestricted** helps. The Notifications screen says so.
- **Per phone.** Each phone detects and alerts on its own, with its own incident records, as described in [detection_policy.md](detection_policy.md). Alerting other household members' phones from one detection still needs a server ([shared_alert_design.md](shared_alert_design.md)).
- **Battery and data.** The service holds a live connection to the Realtime Database, which reports about every 5 seconds. This uses more battery than an app that only runs when open.
- **Device check pending.** The handover and notification content are covered by unit tests. The full flow (service start, notification while closed, swipe-away, reboot) has not yet been run on a phone or emulator, nor with the real prototype over days. Use the steps below.

## Testing locally with a disposable database

Use the local Firebase emulators for this walkthrough. Start with the [Android developer setup](developer_guide.md#local-setup) and use the same development project in `.env`, `google-services.json` and the CLI command.

1. Replace `YOUR_TEST_PROJECT_ID` with your development project ID and start the three emulators.
   ```
   firebase emulators:start --only auth,firestore,database --project YOUR_TEST_PROJECT_ID
   ```
   Their data is discarded when they stop. If a port is in use, change it in a copy of `firebase.json`, pass that file to the Firebase CLI with `--config` and use the matching `--dart-define` below.
2. Seed an email-verified user in the Auth emulator. In the Firestore emulator, use the same UID for `profiles/{uid}` with `role: user` and `status: approved`, and for any test preferences at `user_settings/{uid}`. Send firmware-shaped frames to the local Realtime Database emulator at `/water_monitoring/current` using the emulator-only header `Authorization: Bearer owner`. The namespace in the REST query `?ns=...` must match the database name in `.env` (for example, `YOUR_TEST_PROJECT_ID-default-rtdb`). See the [test frame builder](../test/support/frames.dart).
3. Build and install a debug APK that uses the emulators. Android emulators reach the computer at `10.0.2.2`.
   ```
   flutter build apk --debug --no-pub --dart-define=USE_FIREBASE_EMULATORS=true
   ```
   Optional: `--dart-define=FIREBASE_EMULATOR_HOST=<ip>` for a phone on the same Wi-Fi, and `AUTH_EMULATOR_PORT`, `FIRESTORE_EMULATOR_PORT`, `DATABASE_EMULATOR_PORT` for other ports. Only debug builds allow the unencrypted connection to the emulators (`android/app/src/debug/AndroidManifest.xml`).
4. Sign in as the test resident, switch on **Leak alerts on this phone**, then press Home.
5. Feed frames about every five seconds with a current Unix timestamp in milliseconds, increasing `device.uptime_ms` and cumulative inlet and outlet `total_liters`. Start with matched flow, then simulate flow loss for at least 40 seconds. For 6 L/min in and 4 L/min out, increase the totals by about 0.500 L and 0.333 L respectively per five-second frame. Check for a **Suspected Leak** notification.
6. Swipe TuBerya away from Recents and repeat with a new condition: the service keeps running and alerts again. Check with `adb shell dumpsys activity services com.tuberya.app` and `adb shell dumpsys notification --noredact`.

Emulator routing is off by default. Use a debug build for the emulators' HTTP connections.
