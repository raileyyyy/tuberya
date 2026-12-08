import 'package:flutter/material.dart';
import '../../core/theme/app_styles.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/sensor_node.dart';
import 'dashboard_surface.dart';
import 'device_wifi_card.dart';

/// Inlet and outlet flow, their signed difference, pressure and the
/// vibration pair. Missing or invalid readings show "—", never zero.
class GroupedSensorReadings extends StatelessWidget {
  const GroupedSensorReadings({super.key, required this.sensors});
  final List<SensorNode> sensors;

  SensorNode? _find(String type, [String? position]) {
    for (final s in sensors) {
      if (s.type == type && (position == null || s.position == position)) {
        return s;
      }
    }
    return null;
  }

  /// The inlet sensor; an unpositioned flow sensor counts as the inlet.
  SensorNode? get _inlet =>
      _find(SensorNode.typeFlow, SensorNode.positionInlet) ??
      sensors
          .where((s) => s.type == SensorNode.typeFlow && s.position == null)
          .firstOrNull;

  @override
  Widget build(BuildContext context) {
    final inlet = _inlet;
    final outlet = _find(SensorNode.typeFlow, SensorNode.positionOutlet);
    final pressure = _find(SensorNode.typePressure);
    final a = _find(SensorNode.typeVibration, 'a');
    final b = _find(SensorNode.typeVibration, 'b');
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 280 ||
            MediaQuery.textScalerOf(context).scale(14) > 21;
        Widget pair(Widget first, Widget second) => stacked
            ? Column(children: [first, const SizedBox(height: 12), second])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: first),
                  const SizedBox(width: 12),
                  Expanded(child: second),
                ],
              );
        return Column(
          children: [
            _DeviceStatusLine(sensors: sensors),
            const SizedBox(height: 12),
            pair(
              _ReadingTile(
                sensor: inlet,
                label: 'Inlet flow',
                icon: Icons.login_rounded,
                fallbackUnit: 'L/min',
                precision: 2,
              ),
              _ReadingTile(
                sensor: outlet,
                label: 'Outlet flow',
                icon: Icons.logout_rounded,
                fallbackUnit: 'L/min',
                precision: 2,
              ),
            ),
            const SizedBox(height: 12),
            pair(
              _DifferenceTile(inlet: inlet, outlet: outlet),
              _ReadingTile(
                sensor: pressure,
                label: 'Pressure',
                icon: Icons.speed_outlined,
                fallbackUnit: 'PSI',
              ),
            ),
            const SizedBox(height: 12),
            DashboardSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TileLabel(
                    icon: Icons.graphic_eq_rounded,
                    label: 'Vibration',
                  ),
                  const SizedBox(height: 12),
                  if (stacked) ...[
                    _VibrationReading(sensor: a, label: 'Sensor A'),
                    const SizedBox(height: 16),
                    Divider(color: ThemeColors.getBorderColor(context)),
                    const SizedBox(height: 16),
                    _VibrationReading(sensor: b, label: 'Sensor B'),
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _VibrationReading(
                            sensor: a,
                            label: 'Sensor A',
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _VibrationReading(
                            sensor: b,
                            label: 'Sensor B',
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

bool _shows(SensorNode? sensor) =>
    sensor != null && sensor.isOnline && sensor.hasValue;

String _reading(SensorNode? sensor, {int precision = 1}) =>
    _shows(sensor) ? sensor!.lastValue!.toStringAsFixed(precision) : '—';

String _source(SensorNode? sensor) => sensor == null
    ? 'Unavailable'
    : sensor.isOnline
    ? 'Online'
    : 'Offline';

class _ReadingTile extends StatelessWidget {
  const _ReadingTile({
    required this.sensor,
    required this.label,
    required this.icon,
    required this.fallbackUnit,
    this.precision = 1,
  });
  final SensorNode? sensor;
  final String label, fallbackUnit;
  final IconData icon;
  final int precision;
  @override
  Widget build(BuildContext context) => DashboardSurface(
    padding: 16,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _TileLabel(icon: icon, label: label),
        const SizedBox(height: 8),
        ReadingValue(
          value: _reading(sensor, precision: precision),
          unit: sensor?.unit ?? fallbackUnit,
        ),
        _ReadingSource(sensor: sensor),
      ],
    ),
  );
}

/// Signed inlet − outlet. Positive means more water entered the segment
/// than left it; negative is an inconsistency, not a leak.
class _DifferenceTile extends StatelessWidget {
  const _DifferenceTile({required this.inlet, required this.outlet});
  final SensorNode? inlet, outlet;

  @override
  Widget build(BuildContext context) {
    final available = _shows(inlet) && _shows(outlet);
    final difference = available
        ? inlet!.lastValue! - outlet!.lastValue!
        : null;
    final tertiary = ThemeColors.getTextTertiary(context);
    return DashboardSurface(
      padding: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _TileLabel(
            icon: Icons.compare_arrows_rounded,
            label: 'Inlet − outlet',
          ),
          const SizedBox(height: 8),
          ReadingValue(
            value: difference == null
                ? '—'
                : '${difference >= 0 ? '+' : '−'}${difference.abs().toStringAsFixed(2)}',
            unit: 'L/min',
          ),
          if (difference == null) ...[
            const SizedBox(height: 6),
            Text(
              'Unavailable',
              style: AppText.caption(context, color: tertiary),
            ),
          ],
        ],
      ),
    );
  }
}

class _VibrationReading extends StatelessWidget {
  const _VibrationReading({required this.sensor, required this.label});
  final SensorNode? sensor;
  final String label;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      DashboardEyebrow(label),
      const SizedBox(height: 4),
      ReadingValue(
        value: _reading(sensor, precision: 2),
        unit: sensor?.unit ?? 'm/s²',
        size: 22,
      ),
      _ReadingSource(sensor: sensor),
    ],
  );
}

/// Shown under a reading only when that sensor is not reporting. A working
/// sensor needs no badge: the device line above the cards covers it.
class _ReadingSource extends StatelessWidget {
  const _ReadingSource({required this.sensor});
  final SensorNode? sensor;
  @override
  Widget build(BuildContext context) {
    if (sensor?.isOnline ?? false) return const SizedBox.shrink();
    final color = ThemeColors.getTextTertiary(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(Icons.sensors_off_rounded, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              _source(sensor),
              style: AppText.caption(context, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _TileLabel extends StatelessWidget {
  const _TileLabel({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 18, color: ThemeColors.getPrimary(context)),
      const SizedBox(width: 6),
      Expanded(child: Text(label, style: AppText.label(context))),
    ],
  );
}

/// One line for the whole device: whether readings are coming in and when
/// the newest one arrived.
class _DeviceStatusLine extends StatelessWidget {
  const _DeviceStatusLine({required this.sensors});
  final List<SensorNode> sensors;
  @override
  Widget build(BuildContext context) {
    final online = sensors.where((s) => s.isOnline).toList();
    final offline = sensors.length - online.length;
    DateTime? latest;
    for (final s in online) {
      final t = s.lastUpdated;
      if (latest == null || t.isAfter(latest)) latest = t;
    }
    final up = online.isNotEmpty;
    final color = up
        ? (offline == 0
              ? ThemeColors.getNormal(context)
              : ThemeColors.getSuspect(context))
        : ThemeColors.getTextTertiary(context);
    final text = sensors.isEmpty
        ? 'No sensor readings yet'
        : !up
        ? 'Device offline'
        : [
            offline == 0
                ? 'Device online'
                : '$offline of ${sensors.length} sensors not reporting',
            if (latest != null) 'updated ${Helpers.formatTime(latest)}',
          ].join(' · ');
    return Semantics(
      container: true,
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: AppText.secondary(context))),
          if (sensors.isNotEmpty && !up)
            TextButton(
              onPressed: () => showDeviceWifiGuide(context),
              child: const Text('Wi-Fi help'),
            ),
        ],
      ),
    );
  }
}
