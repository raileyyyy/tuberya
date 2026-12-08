/// The ESP32's Wi-Fi setup hotspot, as configured in
/// `tuberya_with_dynamic_wifi.ino`.
/// Keep these values in step with the sketch (docs/device_wifi_setup.md).
class DeviceWifi {
  DeviceWifi._();

  static const String setupPrefix = 'TuBerya-Setup-';

  /// Password of the setup hotspot (`SETUP_AP_PASSWORD`).
  static const String setupPassword = 'tuberya-setup';

  /// Address of the setup page while a phone is on the hotspot.
  static const String setupAddress = '192.168.4.1';

  /// The device opens the hotspot after its saved network has been
  /// unreachable this long (`WIFI_SETUP_AFTER_MS`).
  static const Duration opensAfter = Duration(minutes: 1);

  /// The hotspot closes after this long without a phone on it
  /// (`SETUP_PORTAL_TIMEOUT_S`).
  static const Duration closesAfter = Duration(minutes: 5);

  /// Where the app asks the device to open its hotspot
  /// (`WIFI_COMMAND_PATH`).
  static const String commandPath =
      'water_monitoring/device_commands/wifi_setup';

  /// `TuBerya-Setup-XXXX` for a `device_id` such as
  /// `tuberya-esp32-0a1b2c3d4e5f`, or null when the id is unknown.
  static String? hotspotName(String? deviceId) {
    final id = deviceId?.trim() ?? '';
    if (id.length < 4) return null;
    return '$setupPrefix${id.substring(id.length - 4).toUpperCase()}';
  }

  /// Plain-language signal strength for an RSSI in dBm.
  static String signalLabel(int rssi) {
    if (rssi >= -60) return 'Strong signal';
    if (rssi >= -70) return 'Good signal';
    if (rssi >= -80) return 'Weak signal';
    return 'Very weak signal';
  }
}
