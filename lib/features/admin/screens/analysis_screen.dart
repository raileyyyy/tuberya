import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/analytics/incident_analytics.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/helpers.dart';
import '../../../core/utils/report_generator.dart';
import '../../../models/analytics_summary.dart';
import '../../../services/alert_repository.dart';
import '../../../services/monitoring_service.dart';
import '../../../services/tdoa_service.dart';
import '../../../shared/layouts/admin_shell.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/tdoa_localization_panel.dart';

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  AnalyticsPeriod _period = AnalyticsPeriod.last7Days;
  DateTimeRange? _custom;
  bool _includeSimulated = false;

  // Created once so period changes do not resubscribe the live streams.
  late final _tdoaStates = TdoaService.instance.watchLive();
  late final _sensors = MonitoringService.instance.watchSensorNodes();
  late final _incidents = AlertRepository.instance.watch();

  Future<void> _select(AnalyticsPeriod period) async {
    if (period != AnalyticsPeriod.custom) {
      setState(() => _period = period);
      return;
    }
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: now.subtract(const Duration(days: 366)),
      lastDate: now,
      initialDateRange:
          _custom ??
          DateTimeRange(start: now.subtract(const Duration(days: 6)), end: now),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _custom = picked;
      _period = AnalyticsPeriod.custom;
    });
  }

  @override
  Widget build(BuildContext context) {
    final zone = MonitoringService.instance.current.config.timeZone;
    final range = IncidentAnalytics.rangeFor(
      _period,
      now: DateTime.now(),
      zone: zone,
      customStart: _custom?.start,
      customEnd: _custom?.end,
    );

    return SizedBox.expand(
      child: AppPageLayout(
        header: AppHeaderBanner(
          leading: AppHeaderBackButton(
            onPressed: () => AdminShell.switchTab(context, 0),
          ),
          title: 'Analysis',
          subtitle: 'Leak localization and system analytics',
        ),
        child: AppContentCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppSectionHeader(
                title: 'Leak Localization',
                subtitle: 'Time difference of arrival between Sensor A and B',
              ),
              const SizedBox(height: 12),
              TdoaLocalizationPanel(
                liveStates: _tdoaStates,
                initialLive: TdoaService.instance.current,
                sensorNodes: _sensors,
                initialSensorNodes: MonitoringService.instance.sensorNodes(),
              ),
              const SizedBox(height: 26),
              const AppSectionHeader(
                title: 'Incident Analytics',
                subtitle: 'Server alerts and incidents recorded on this device',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final period in AnalyticsPeriod.values)
                    _PeriodChip(
                      label: period == AnalyticsPeriod.custom && _custom != null
                          ? '${Helpers.formatDate(_custom!.start)} – ${Helpers.formatDate(_custom!.end)}'
                          : period.label,
                      selected: period == _period,
                      onTap: () => _select(period),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              FilterChip(
                label: const Text('Include simulated incidents'),
                selected: _includeSimulated,
                onSelected: (value) =>
                    setState(() => _includeSimulated = value),
              ),
              const SizedBox(height: 16),
              StreamBuilder<AlertFeed>(
                stream: _incidents,
                builder: (context, snapshot) {
                  final feed = snapshot.data;
                  final summary = IncidentAnalytics.summarize(
                    incidents: feed?.alerts ?? const [],
                    range: range,
                    includeSimulated: _includeSimulated,
                    observations: MonitoringService.instance
                        .hourlyObservations(),
                  );
                  return _AnalyticsBody(
                    summary: summary,
                    loading: feed == null,
                    serverUnavailable: feed?.serverUnavailable ?? false,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnalyticsBody extends StatelessWidget {
  const _AnalyticsBody({
    required this.summary,
    required this.loading,
    required this.serverUnavailable,
  });

  final AnalyticsSummary summary;
  final bool loading;
  final bool serverUnavailable;

  @override
  Widget build(BuildContext context) {
    final secondary = ThemeColors.getTextSecondary(context);
    final rate = summary.resolutionRate;
    final change = summary.changeFromPrevious;
    final note = TextStyle(color: secondary, fontSize: 12, height: 1.5);
    if (loading) {
      return Text('Loading incidents…', style: note);
    }
    final average = summary.averageResolution;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (serverUnavailable)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Server alerts could not be loaded; figures include only '
              'incidents recorded on this device.',
              style: note,
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _AnalysisStatCard(
                label: 'Incidents',
                value: '${summary.totalIncidents}',
                badgeIcon: Icons.history_rounded,
                badgeColor: ThemeColors.getLeakDetected(context),
                trendText:
                    '${change >= 0 ? '+' : '−'}${change.abs()} vs previous period',
                trendColor: secondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _AnalysisStatCard(
                label: 'Resolved',
                value: '${summary.resolvedIncidents}',
                badgeIcon: Icons.check_circle_outline_rounded,
                badgeColor: ThemeColors.getNormal(context),
                trendText: rate == null
                    ? 'No incidents to resolve'
                    : '${(rate * 100).round()}% resolved · ${summary.openIncidents} open',
                trendColor: ThemeColors.getNormal(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '${summary.range.label}: ${Helpers.formatDateTime(summary.range.start)} – '
          '${Helpers.formatDateTime(summary.range.end)}. '
          '${summary.leakIncidents} Leak Detected · ${summary.suspectIncidents} Suspect'
          '${average == null ? '' : ' · average time to resolve ${ReportGenerator.formatDuration(average)}'}'
          '${summary.excludedSimulated == 0 ? '' : ' · ${summary.excludedSimulated} simulated excluded'}.',
          style: note,
        ),
        const SizedBox(height: 26),
        const AppSectionHeader(title: 'Incidents Over Time'),
        const SizedBox(height: 12),
        Container(
          height: 160,
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: ThemeColors.getCardBackground(context),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: ThemeColors.getBorderColor(context)),
          ),
          child: summary.isEmpty
              ? Center(
                  child: Text(
                    'No incidents were detected in this period.',
                    style: note,
                    textAlign: TextAlign.center,
                  ),
                )
              : Semantics(
                  label:
                      '${summary.totalIncidents} incidents across ${summary.buckets.length} intervals',
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _BarChartPainter(
                      values: [
                        for (final b in summary.buckets) b.count.toDouble(),
                      ],
                      color: ThemeColors.getPrimary(context),
                    ),
                  ),
                ),
        ),
        if (summary.buckets.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${summary.buckets.length} intervals from '
              '${Helpers.formatDateTime(summary.buckets.first.start)}',
              style: note,
            ),
          ),
        const SizedBox(height: 26),
        const AppSectionHeader(title: 'Average Pressure (PSI)'),
        const SizedBox(height: 12),
        Container(
          height: 140,
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: ThemeColors.getCardBackground(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ThemeColors.getBorderColor(context)),
          ),
          child: summary.pressureTrend.length < 2
              ? Center(
                  child: Text(
                    summary.pressureTrend.isEmpty
                        ? 'No accepted readings were recorded on this device in this period.'
                        : 'Only one interval of accepted readings in this period '
                              '(${summary.pressureTrend.first.meanPsi.toStringAsFixed(1)} PSI).',
                    style: note,
                    textAlign: TextAlign.center,
                  ),
                )
              : CustomPaint(
                  size: Size.infinite,
                  painter: _TrendLinePainter(
                    values: [for (final p in summary.pressureTrend) p.meanPsi],
                    color: ThemeColors.getPressureColor(context),
                  ),
                ),
        ),
        const SizedBox(height: 26),
        Text(
          'Incidents come from server alert records and from incidents this '
          'app classified on this device for your account; device incidents '
          'are not synchronized between devices. Simulated incidents are '
          'excluded unless included above. Pressure averages use only fresh, '
          'deduplicated frames received while the app was open, stored as '
          'hourly aggregates for the current telemetry source.',
          style: note,
        ),
      ],
    );
  }
}

class _PeriodChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PeriodChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? ThemeColors.getPrimary(context)
              : ThemeColors.getCardBackground(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? Colors.transparent
                : ThemeColors.getBorderColor(context),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected
                ? Colors.white
                : ThemeColors.getTextSecondary(context),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _AnalysisStatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData badgeIcon;
  final Color badgeColor;
  final String trendText;
  final Color trendColor;

  const _AnalysisStatCard({
    required this.label,
    required this.value,
    required this.badgeIcon,
    required this.badgeColor,
    required this.trendText,
    required this.trendColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ThemeColors.getCardBackground(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ThemeColors.getBorderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: ThemeColors.getTextSecondary(context),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(badgeIcon, color: badgeColor, size: 14),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(
              color: ThemeColors.getTextPrimary(context),
              fontSize: 26,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.trending_up_rounded, size: 14, color: trendColor),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  trendText,
                  style: TextStyle(
                    color: trendColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BarChartPainter extends CustomPainter {
  final List<double> values;
  final Color color;

  _BarChartPainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    final maxValue = values.reduce(max);
    const gap = 8.0;
    final barWidth = (size.width - gap * (values.length - 1)) / values.length;
    final paint = Paint()..color = color;

    for (var i = 0; i < values.length; i++) {
      final barHeight = maxValue == 0
          ? 0.0
          : (values[i] / maxValue) * size.height;
      final rect = Rect.fromLTWH(
        i * (barWidth + gap),
        size.height - barHeight,
        barWidth,
        barHeight,
      );
      final rrect = RRect.fromRectAndCorners(
        rect,
        topLeft: const Radius.circular(6),
        topRight: const Radius.circular(6),
      );
      canvas.drawRRect(rrect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter oldDelegate) {
    return oldDelegate.values != values || oldDelegate.color != color;
  }
}

/// A smoothed trend line (each vertex rounded off via a quadratic bezier to
/// the midpoint of its segment) with a soft fill underneath.
class _TrendLinePainter extends CustomPainter {
  final List<double> values;
  final Color color;

  _TrendLinePainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;

    final minValue = values.reduce(min);
    final maxValue = values.reduce(max);
    final range = (maxValue - minValue).abs() < 0.0001
        ? 1.0
        : maxValue - minValue;
    final stepX = size.width / (values.length - 1);

    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(
          i * stepX,
          size.height - ((values[i] - minValue) / range) * size.height,
        ),
    ];

    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      line.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    line.lineTo(points.last.dx, points.last.dy);

    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.12));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _TrendLinePainter oldDelegate) {
    return oldDelegate.values != values || oldDelegate.color != color;
  }
}
