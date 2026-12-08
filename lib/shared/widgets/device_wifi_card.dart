import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/device_wifi.dart';
import '../../core/monitoring/monitoring_engine.dart';
import '../../core/theme/app_styles.dart';
import '../../core/theme/theme_colors.dart';
import '../../services/device_wifi_service.dart';
import 'dashboard_surface.dart';

/// Which Wi-Fi network the ESP32 is on, with the steps to move it to
/// another one through its setup hotspot. Administrators can also ask an
/// online device to open the hotspot.
class DeviceWifiCard extends StatelessWidget {
  const DeviceWifiCard({
    super.key,
    required this.snapshot,
    this.canRequestSetup = false,
    this.onRequestSetup,
  });

  final MonitoringSnapshot snapshot;

  /// Shows "Change network" (administrators only).
  final bool canRequestSetup;

  /// Replaces the database request, for tests.
  final Future<void> Function()? onRequestSetup;

  @override
  Widget build(BuildContext context) {
    final frame = snapshot.latestFrame;
    final online =
        snapshot.connection == MonitoringConnection.receiving && frame != null;
    final checking = switch (snapshot.connection) {
      MonitoringConnection.idle ||
      MonitoringConnection.waiting ||
      MonitoringConnection.paused => true,
      _ => false,
    };
    final ssid = frame?.wifiSsid;
    final rssi = frame?.wifiRssi;
    final hotspot = DeviceWifi.hotspotName(frame?.deviceId);

    final String title;
    final String? detail;
    if (online) {
      title = ssid == null ? 'Connected to Wi-Fi' : 'Connected to $ssid';
      detail = rssi == null ? null : DeviceWifi.signalLabel(rssi);
    } else if (checking) {
      title = 'Checking the device connection';
      detail = null;
    } else {
      title = 'Device not reporting';
      detail =
          'If it was moved or its Wi-Fi changed, it opens its setup hotspot '
          'about a minute after losing Wi-Fi. Follow the setup steps to '
          'connect it.';
    }

    return DashboardSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                online ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                size: 22,
                color: online
                    ? ThemeColors.getNormal(context)
                    : ThemeColors.getTextTertiary(context),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Device Wi-Fi', style: AppText.label(context)),
                    const SizedBox(height: 2),
                    Text(title, style: AppText.cardTitle(context)),
                    if (detail != null) ...[
                      const SizedBox(height: 4),
                      Text(detail, style: AppText.secondary(context)),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => showDeviceWifiGuide(context, hotspot: hotspot),
                icon: const Icon(Icons.help_outline_rounded, size: 18),
                label: const Text('Setup steps'),
              ),
              if (canRequestSetup && online)
                TextButton.icon(
                  onPressed: () => _confirmRequest(context, hotspot),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: const Text('Change network'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmRequest(BuildContext context, String? hotspot) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Open the setup hotspot?'),
        content: Text(
          'The device keeps using its current network until you save a new '
          'one. If no phone joins the hotspot within '
          '${DeviceWifi.closesAfter.inMinutes} minutes, it closes again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Open hotspot'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await (onRequestSetup ??
          DeviceWifiService.instance.requestSetupHotspot)();
    } catch (_) {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text(
            'Could not reach the device. Check your connection and try again.',
          ),
        ),
      );
      return;
    }
    if (!context.mounted) return;
    await showDeviceWifiGuide(context, hotspot: hotspot, requested: true);
  }
}

/// Step-by-step guide to moving the device to another Wi-Fi network.
Future<void> showDeviceWifiGuide(
  BuildContext context, {
  String? hotspot,
  bool requested = false,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) => DeviceWifiGuide(hotspot: hotspot, requested: requested),
);

class DeviceWifiGuide extends StatelessWidget {
  const DeviceWifiGuide({super.key, this.hotspot, this.requested = false});

  /// The device's hotspot name, when its device_id is known.
  final String? hotspot;

  /// The hotspot was just requested from this screen.
  final bool requested;

  @override
  Widget build(BuildContext context) {
    final network = hotspot ?? '${DeviceWifi.setupPrefix}…';
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Connect the device to Wi-Fi',
            style: AppText.sectionTitle(context),
          ),
          const SizedBox(height: 6),
          Text(
            requested
                ? 'The device opens its setup hotspot within about 10 '
                      'seconds.'
                : 'No need to open the enclosure. The device opens a setup '
                      'hotspot when it cannot reach its saved Wi-Fi for about '
                      'a minute.',
            style: AppText.secondary(context),
          ),
          const SizedBox(height: 16),
          const _Step(
            number: 1,
            text:
                'Stay near the device and open the Wi-Fi settings on this '
                'phone.',
          ),
          _Step(
            number: 2,
            text: hotspot == null
                ? 'Join the network whose name starts with '
                      '${DeviceWifi.setupPrefix}.'
                : 'Join this network:',
            copy: hotspot == null
                ? null
                : _CopyValue(label: 'Network', value: network),
            extra: const _CopyValue(
              label: 'Password',
              value: DeviceWifi.setupPassword,
            ),
          ),
          const _Step(
            number: 3,
            text:
                'A "Sign in to network" page opens. If it does not, open a '
                'browser and go to this address:',
            copy: _CopyValue(label: 'Address', value: DeviceWifi.setupAddress),
          ),
          const _Step(
            number: 4,
            text:
                'Tap "Configure WiFi", choose the Wi-Fi network for the '
                'device, enter its password and tap Save.',
          ),
          const _Step(
            number: 5,
            text:
                'Reconnect this phone to your usual Wi-Fi or mobile data. '
                'Readings return in the app within about a minute.',
          ),
          const SizedBox(height: 8),
          Text(
            'The device works with 2.4 GHz Wi-Fi only, and not with networks '
            'that need a login page (such as school or mall Wi-Fi). A phone '
            'hotspot works. If no phone joins within '
            '${DeviceWifi.closesAfter.inMinutes} minutes, the hotspot closes '
            'and the device goes back to its saved network.',
            style: AppText.caption(context),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.number,
    required this.text,
    this.copy,
    this.extra,
  });
  final int number;
  final String text;
  final _CopyValue? copy;
  final _CopyValue? extra;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: ThemeColors.getPrimary(context).withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Text(
            '$number',
            style: AppText.label(
              context,
              color: ThemeColors.getPrimary(context),
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(text, style: AppText.body(context)),
              ),
              if (copy != null) ...[const SizedBox(height: 6), copy!],
              if (extra != null) ...[const SizedBox(height: 6), extra!],
            ],
          ),
        ),
      ],
    ),
  );
}

class _CopyValue extends StatelessWidget {
  const _CopyValue({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.only(left: 12),
    decoration: BoxDecoration(
      color: ThemeColors.getCardBackgroundAlt(context),
      borderRadius: AppRadius.mediumAll,
      border: Border.all(color: ThemeColors.getBorderColor(context)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppText.caption(context)),
              SelectableText(
                value,
                style: AppText.body(
                  context,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Copy ${label.toLowerCase()}',
          icon: const Icon(Icons.copy_rounded, size: 18),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (!context.mounted) return;
            ScaffoldMessenger.maybeOf(
              context,
            )?.showSnackBar(SnackBar(content: Text('$label copied')));
          },
        ),
      ],
    ),
  );
}
