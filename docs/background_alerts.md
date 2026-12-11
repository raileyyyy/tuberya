# Leak alerts on the phone (Android)

TuBerya can alert a resident's Android phone when the app is not on screen. This includes when the app has been swiped away and after the phone restarts. There is no server involved: the phone itself watches the sensors and posts the notification.

## How it works

- **Turning it on.** In Notifications, switch on **Leak alerts on this phone**. The app asks to allow notifications and to be exempt from battery optimisation. Turning the switch off, signing out, or an account that is not approved or not email-verified stops it.
- **Foreground service.** While leak alerts are on, an Android foreground service runs with a quiet, ongoing "TuBerya is monitoring" notification. Android requires this notification for an app that keeps working in the background. The service uses the `specialUse` type, because `dataSync` services are limited to six hours a day on Android 15 and later.
- **Two monitors, one active.** The app monitors while it is on screen, as before. When it leaves the screen, it pauses, saves its records and hands over to the service. When it returns, the service pauses and hands back. Both use the same detection code and the same local incident store, so an incident is recorded and announced once. If the app is killed while on screen, the service takes over after 60 seconds without the app's heartbeat.
- **Notifications.** Each new incident event (Suspected Leak, Leak Detected, escalation, recurrence) posts a high-priority notification on the **Leak alerts** channel. Notifications for the same incident replace each other instead of stacking. With **Show details** off, the notification is titled "TuBerya" and says only that a monitoring condition needs attention. Tapping it opens Notifications. While the app is on screen, the same events appear as snack bars, as before.
- **Restarts.** The service starts again after a reboot and after an app update, and monitors at once.

Code: `lib/services/background_monitor.dart` (service, handover), `lib/services/leak_alert_notifications.dart` (notifications), `lib/main.dart` (lifecycle). Tests: `test/background_alerts_test.dart`.

## Limits

- **Android only.** Web and Windows keep the in-app notices.
- **Force stop ends it.** Android stops all of an app's work after **Force stop** in its settings, and some phone makers stop background apps aggressively. Setting TuBerya's battery use to **Unrestricted** helps. The Notifications screen says so.
- **Per phone.** Each phone detects and alerts on its own, with its own incident records, as described in [detection_policy.md](detection_policy.md). Alerting other household members' phones from one detection still needs a server ([shared_alert_design.md](shared_alert_design.md)).
- **Battery and data.** The service holds a live connection to the Realtime Database, which reports about every 5 seconds. This uses more battery than an app that only runs when open.
- **Device check pending.** The handover and notification content are covered by unit tests. The full flow (service start, notification while closed, swipe-away, reboot) has not yet been run on a phone or emulator, nor with the real prototype over days. Use the steps below.

## Testing locally with a disposable database

Debug builds can talk to the Firebase emulators instead of the real project, so a test never touches real accounts or readings.

1. Start the Auth, Firestore and Realtime Database emulators:
   ```
   firebase emulators:start --only auth,firestore,database --project tuberya-b698f
   ```
   Their data is discarded when they stop. If a port is taken (Steam uses 8080 on some computers), change it in a copy of `firebase.json` and pass the matching `--dart-define` below.
2. Seed an approved, email-verified test resident (Auth emulator REST API, `profiles/{uid}` and `user_settings/{uid}` in Firestore) and write `/water_monitoring/current` frames in the firmware's shape (see `firmwareFrame` in `test/support/frames.dart`). Use `?ns=tuberya-b698f-default-rtdb` and the header `Authorization: Bearer owner` for emulator writes.
3. Build and install a debug APK that uses the emulators (10.0.2.2 is the computer, as seen from the Android emulator):
   ```
   flutter build apk --debug --no-pub --dart-define=USE_FIREBASE_EMULATORS=true
   ```
   Optional: `--dart-define=FIREBASE_EMULATOR_HOST=<ip>` for a phone on the same Wi-Fi, and `AUTH_EMULATOR_PORT`, `FIRESTORE_EMULATOR_PORT`, `DATABASE_EMULATOR_PORT` for other ports. Only debug builds allow the unencrypted connection to the emulators (`android/app/src/debug/AndroidManifest.xml`).
4. Sign in as the test resident, switch on **Leak alerts on this phone**, then press Home.
5. Feed matched inlet and outlet flow, then a flow loss (for example inlet 6, outlet 4 L/min) for at least 40 seconds. A **Suspected Leak** notification appears.
6. Swipe TuBerya away from Recents and repeat with a new condition: the service keeps running and alerts again. Check with `adb shell dumpsys activity services com.tuberya.app` and `adb shell dumpsys notification --noredact`.

Release builds ignore `USE_FIREBASE_EMULATORS` unless it is passed, and never allow unencrypted traffic.
