import 'package:firebase_database/firebase_database.dart';

import '../core/constants/device_wifi.dart';
import '../features/auth/auth_service.dart';

/// Asks the ESP32 to open its Wi-Fi setup hotspot.
///
/// The device checks [DeviceWifi.commandPath] about every 10 seconds while
/// it is online, clears the request and opens the hotspot. It ignores a
/// request more than two minutes old, so a device that was offline does not
/// act on it later. No Wi-Fi password passes through the database.
class DeviceWifiService {
  DeviceWifiService._();
  static final instance = DeviceWifiService._();

  Future<void> requestSetupHotspot() async {
    // The Realtime Database rules are open, so this check is in the app
    // only; residents are not offered the action.
    AuthService.instance.requireAdmin();
    await FirebaseDatabase.instance.ref(DeviceWifi.commandPath).set({
      'requested_at': ServerValue.timestamp,
      'requested_by': AuthService.instance.currentUser!.id,
    });
  }
}
