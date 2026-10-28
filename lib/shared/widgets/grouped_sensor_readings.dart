import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/sensor_node.dart';
import 'dashboard_surface.dart';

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
                  Row(
                    children: [
                      Icon(
                        Icons.graphic_eq_rounded,
                        size: 18,
                        color: ThemeColors.getPrimary(context),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Vibration pair (windowed RMS)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: ThemeColors.getTextPrimary(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (stacked) ...[
                    _VibrationReading(sensor: a, label: 'SENSOR A'),
                    const SizedBox(height: 16),
                    Divider(color: ThemeColors.getBorderColor(context)),
                    const SizedBox(height: 16),
                    _VibrationReading(sensor: b, label: 'SENSOR B'),
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _VibrationReading(
                            sensor: a,
                            label: 'SENSOR A',
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _VibrationReading(
                            sensor: b,
                            label: 'SENSOR B',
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
    sensor != null &&
    (sensor.isOnline || sensor.isSimulated) &&
    sensor.hasValue;

String _reading(SensorNode? sensor, {int precision = 1}) =>
    _shows(sensor) ? sensor!.lastValue!.toStringAsFixed(precision) : '—';

String _source(SensorNode? sensor) => sensor == null
    ? 'Unavailable'
    : sensor.isSimulated
    ? 'Simulated'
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
        Icon(icon, size: 22, color: ThemeColors.getPrimary(context)),
        const SizedBox(height: 14),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: ThemeColors.getTextSecondary(context),
          ),
        ),
        const SizedBox(height: 5),
        ReadingValue(
          value: _reading(sensor, precision: precision),
          unit: sensor?.unit ?? fallbackUnit,
        ),
        const SizedBox(height: 10),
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
    final simulated =
        (inlet?.isSimulated ?? false) || (outlet?.isSimulated ?? false);
    final tertiary = ThemeColors.getTextTertiary(context);
    return DashboardSurface(
      padding: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.compare_arrows_rounded,
            size: 22,
            color: ThemeColors.getPrimary(context),
          ),
          const SizedBox(height: 14),
          Text(
            'Flow difference (in − out)',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: ThemeColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 5),
          ReadingValue(
            value: difference == null
                ? '—'
                : '${difference >= 0 ? '+' : '−'}${difference.abs().toStringAsFixed(2)}',
            unit: 'L/min',
          ),
          const SizedBox(height: 10),
          Text(
            difference == null
                ? 'Unavailable'
                : simulated
                ? 'Simulated · same interval'
                : 'Derived · same interval',
            style: TextStyle(fontSize: 10, height: 1.4, color: tertiary),
          ),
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
      const SizedBox(height: 5),
      ReadingValue(
        value: _reading(sensor, precision: 2),
        unit: sensor?.unit ?? 'm/s²',
        size: 25,
      ),
      const SizedBox(height: 8),
      _ReadingSource(sensor: sensor),
    ],
  );
}

class _ReadingSource extends StatelessWidget {
  const _ReadingSource({required this.sensor});
  final SensorNode? sensor;
  @override
  Widget build(BuildContext context) {
    final source = _source(sensor);
    final available =
        sensor != null && (sensor!.isOnline || sensor!.isSimulated);
    final color = sensor != null && sensor!.isOnline && !sensor!.isSimulated
        ? ThemeColors.getPrimary(context)
        : ThemeColors.getTextTertiary(context);
    return Wrap(
      spacing: 4,
      runSpacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(
          sensor?.isSimulated == true
              ? Icons.science_outlined
              : available
              ? Icons.sensors_rounded
              : Icons.sensors_off_rounded,
          size: 11,
          color: color,
        ),
        Text(source, style: TextStyle(fontSize: 10, height: 1.4, color: color)),
        if (available)
          Text(
            '· ${Helpers.formatTime(sensor!.lastUpdated)}',
            style: TextStyle(
              fontSize: 10,
              height: 1.4,
              color: ThemeColors.getTextTertiary(context),
            ),
          ),
      ],
    );
  }
}
