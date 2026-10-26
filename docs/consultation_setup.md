# Consultation features

## Included changes

- Registration validation, approval restrictions, and administrator access checks.
- Phone-linking screens, browser support, readable errors, and SMS resend cooldown.
- Notification privacy preferences and a private inbox with read/unread tracking.
- Editable detection thresholds, pressure baseline, and inactive-hours settings.
- Alert timestamps, suggested actions, resolution handling, and location display.
- Dark/light appearance that switches immediately and persists on the device.

## Project delimitations

Billing remains disabled. Real verification SMS and automatic processing through
Firebase Cloud Functions are outside the current scope. Server-generated leak
alerts, inbox entries, and push delivery are therefore not operational. The
backend source is retained for reference and must not be deployed under this scope.

Browser push registration is configured; registration does not demonstrate
automatic notification delivery. Fictional Firebase phone numbers can be used
for development, but they do not verify ownership of a real number.

Physical sensor integration, calibration, and location accuracy remain deferred.
Thresholds are provisional. Reports and historical analytics belong to a groupmate.

## Configuration

- `firestore.rules` is the canonical permission file configured in `firebase.json`.
  It was merged with the published rules on 2026-10-27, preserving report access.
  Compare the latest published rules before future edits.
- The resident role is `user`; the administrator role is `admin`. New profiles
  remain pending until approved. Existing null household IDs use `household-1`.
- Email/password and phone sign-in are enabled. SMS regions allow PH. The messaging
  API and this computer's Android signing fingerprints are registered.
- Keep `.env` local. It contains the public `FIREBASE_WEB_PUSH_VAPID_KEY` used by
  browser registration. Run `node tool/configure_web_push.cjs` after configuring
  `.env` and before starting or building the web app. The generated worker config
  is ignored by Git. Restart the app fully after changing `.env`.
- Web push assumes deployment at the origin root over HTTPS or localhost.
  Windows supports the inbox; native phone authentication and FCM push are not
  supported on Windows in this project.

## Manual checks without IoT

1. Check invalid registration fields and duplicate email handling. Valid new
   accounts should remain pending, including requests for administrator access.
2. Switch dark/light mode from the dashboard and Settings, then restart. The
   selected appearance should remain.
3. Save valid detection settings and reload. Reject non-finite, non-positive,
   and reversed warning/leak thresholds. Calibration still needs experiments.
4. Confirm privacy preferences persist. Enable browser notifications and allow
   the browser prompt. An empty inbox is expected without stored notifications.
5. Open an existing alert and confirm its timestamp, suggested action, and status.
   Only approved administrators may resolve it. Segment-only records must not
   claim a precise location.

Report actual results before further behavior-dependent changes. These checks
do not verify real SMS, hardware behavior, or automatic notification delivery.
