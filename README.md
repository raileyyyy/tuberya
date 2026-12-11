# TuBerya

A multi-sensor IoT system for water pipe leak detection and experimental localization using time difference of arrival (TDOA)

## Project Overview

**TuBerya** is a proof-of-concept academic project for monitoring a water pipe segment. An ESP32 collects inlet and outlet flow, water pressure, and vibration from two points along the pipe. A Flutter application displays the readings and evaluates them for signs of a leak. When paired vibration recordings pass timing and quality checks, the application can estimate where the signal originated between the two sensors using TDOA.

## Project Objectives

- Build an ESP32-based device that collects flow, pressure, and vibration readings from a pipe test rig.
- Stream live sensor readings over Wi-Fi to a monitoring application.
- Apply sustained, rule-based checks to identify possible leaks and record the evidence behind each alert.
- Use TDOA to estimate a leak's position from paired vibration recordings.
- Evaluate detection and localization on a controlled pipe test rig.

## System Architecture

1. **IoT Sensing Device**
   - Measures inlet and outlet flow, water pressure, and vibration at two points on the pipe.
   - Sends telemetry over Wi-Fi approximately every five seconds. The firmware also supports paired waveform capture and upload.
2. **Firebase Backend**
   - Realtime Database stores live telemetry and paired recordings.
   - Firebase Authentication handles sign-in. Cloud Firestore stores account profiles, settings, and resident reports.
3. **Flutter Monitoring Application**
   - Resident and administrator dashboards display live readings and monitoring status.
   - The app evaluates sensor data while it is visible and stores the incidents it generates locally for the signed-in account.
   - Administrators can review incidents and open **Analysis → Leak localization** to view TDOA results when compatible recordings and calibration are available.

## Technologies Used

### Monitoring Application

- **Flutter and Dart** for the Android, web, and Windows application.

### IoT & Embedded Systems

- **ESP32 and Arduino framework** for sensor acquisition and Wi-Fi communication.
- **Two pulse-output flow sensors** for inlet and outlet measurements.
- **An analog pressure sensor** for water pressure measurements.
- **Two MPU6050 accelerometers** for vibration monitoring and paired waveform capture.

### Cloud & Backend

- **Firebase Realtime Database, Cloud Firestore, and Firebase Authentication** for telemetry, application data, and user accounts.
- **Firebase Cloud Functions and Cloud Messaging** for server-side alerts and push delivery. The server-side alert pipeline remains undeployed.

## Features

- Live dashboards for flow, pressure, vibration, and sensor data availability.
- **Suspected Leak** alerts for sustained inlet-to-outlet flow loss. The **Leak Detected** classification requires abnormal vibration, consistent TDOA evidence, and sustained flow loss.
- In-app notifications, incident history, and details showing the readings behind each alert.
- Administrator analysis with experimental TDOA localization and incident analytics.
- Resident leak and repair reporting, with administrator review and PDF export.

## Installation Instructions

### Prerequisites

- Flutter SDK with Dart `>=3.10.4 <4.0.0`.
- Chrome for web development or an Android device or emulator with the Android SDK. Windows desktop development requires the Flutter Windows build tools.
- Access to a Firebase project configured with Authentication, Cloud Firestore, and Realtime Database.
- An ESP32 and the connected sensors for live telemetry.

### Clone the Repository

```bash
git clone https://github.com/raileyyyy/tuberya.git
cd tuberya
```

### Configure Firebase

Create a `.env` file at the repository root and fill in the values from your Firebase app configuration and Google OAuth client. The file is ignored by Git.

| Applies to | Required keys |
| --- | --- |
| All targets | `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_STORAGE_BUCKET`, `FIREBASE_DATABASE_URL`, `GOOGLE_SERVER_CLIENT_ID` |
| Android | `FIREBASE_ANDROID_API_KEY`, `FIREBASE_ANDROID_APP_ID` |
| Web | `FIREBASE_WEB_API_KEY`, `FIREBASE_WEB_APP_ID`, `FIREBASE_AUTH_DOMAIN` |
| Windows | `FIREBASE_WINDOWS_API_KEY`, `FIREBASE_WINDOWS_APP_ID`, `FIREBASE_AUTH_DOMAIN` |

For a new Firebase project, enable email and password sign-in and apply the project's Cloud Firestore rules. For Android, replace `android/app/google-services.json` with the file for your project's `com.tuberya.app` registration. [Cloud Firestore rules](firestore.rules)

For live readings, set the Wi-Fi credentials and the same Realtime Database URL in the ESP32 sketch before flashing it. Use an isolated test database for the rig because the firmware writes without authentication. [ESP32 sketch](tuberya_final.ino) · [Waveform capture guide](docs/waveform_capture.md)

To join Wi-Fi from a phone instead of typing credentials into the sketch, flash [tuberya_with_dynamic_wifi.ino](tuberya_with_dynamic_wifi.ino). It is the same firmware plus a Wi-Fi setup hotspot and needs the WiFiManager library. It has not been tested on the board yet. [Device Wi-Fi setup](docs/device_wifi_setup.md)

### Install Dependencies

```bash
flutter pub get
```

### Run the Application

```bash
flutter run -d chrome
```

For Android, connect a device or start an emulator, then run `flutter run`. For Windows, run `flutter run -d windows`. Sign in with an approved account to open the monitoring dashboard. [Account and platform setup](docs/consultation_setup.md)

## Project Scope & Limitations

- Testing is limited to a single pipe segment on a controlled rig. Detection thresholds are provisional, and physical detection accuracy remains unvalidated.
- TDOA requires compatible paired waveforms and calibration. The documented rig trials have yet to produce a usable location estimate.
- Automatic leak detection runs while the app is open. On Android it can also run in the background and post phone notifications ([background alerts](docs/background_alerts.md)); this stops if the app is force-stopped. Incidents stay on the device that detected them, and server push alerts to other phones are outside the current deployment.
- Live monitoring uses sensor readings. Synthetic recordings are used in automated tests.

## Technical Documentation

- [Leak detection rules and incident handling](docs/detection_policy.md)
- [How TDOA works](docs/tdoa_explanation.md) and [waveform data contract and calibration](docs/tdoa_data_contract.md)
- [Physical test plan](docs/physical_test_plan.md) and [project milestone checklist](docs/milestone_checklist.md)
- [Cloud alert function](docs/alert_function.md) and [shared alert design](docs/shared_alert_design.md)

Run the TDOA tests with `flutter test test/tdoa`.

## Contributors

- Project team members to be added.
- Professor to be added.

## Target Timeline

To be added.

## Contact

For questions or collaboration inquiries, please contact the project team.
