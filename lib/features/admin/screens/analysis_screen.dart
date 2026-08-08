import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/theme/theme_colors.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/admin_shell.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/app_section_header.dart';

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  static const _periods = ['Today', '7 Days', '30 Days', 'Custom'];

  String _selectedPeriod = '7 Days';

  @override
  Widget build(BuildContext context) {
    final summary = MockDataService.instance.getAnalyticsSummary(_selectedPeriod);
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kAppHeaderContentHeight - kAppCardOverlap;

    return SizedBox.expand(
      child: Stack(
        children: [
          AppHeaderBanner(
            leading: AppHeaderBackButton(onPressed: () => AdminShell.switchTab(context, 0)),
            title: 'Analysis',
            subtitle: 'System analytics and insights',
          ),
          Positioned(
            top: cardTop,
            left: 0,
            right: 0,
            bottom: 0,
            child: AppContentCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      for (final period in _periods) ...[
                        if (period != _periods.first) const SizedBox(width: 8),
                        Expanded(
                          child: _PeriodChip(
                            label: period,
                            selected: period == _selectedPeriod,
                            onTap: () => setState(() => _selectedPeriod = period),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: _AnalysisStatCard(
                          label: 'Total Incidents',
                          value: '${summary.totalIncidents}',
                          badgeIcon: Icons.history_rounded,
                          badgeColor: ThemeColors.getLeakDetected(context),
                          trendText: '+${summary.newIncidentsThisPeriod} this week',
                          trendColor: ThemeColors.getLeakDetected(context),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _AnalysisStatCard(
                          label: 'Resolved',
                          value: '${summary.resolvedIncidents}',
                          badgeIcon: Icons.check_circle_outline_rounded,
                          badgeColor: ThemeColors.getNormal(context),
                          trendText: '${(summary.resolutionRate * 100).round()}% resolution rate',
                          trendColor: ThemeColors.getNormal(context),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 26),
                  const AppSectionHeader(title: 'Leak Incidents'),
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
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _BarChartPainter(
                        values: summary.leakIncidentCounts,
                        color: ThemeColors.getPrimary(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                  const AppSectionHeader(title: 'Average Pressure (PSI)'),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 120,
                    width: double.infinity,
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _TrendLinePainter(
                        values: summary.averagePressureTrend,
                        color: ThemeColors.getPressureColor(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                  const AppSectionHeader(title: 'System Insights'),
                  const SizedBox(height: 12),
                  // Illustrative, same convention as the seeded placeholder
                  // stats on the resident Settings screen — pending a real
                  // pattern-detection backend.
                  _InsightCard(
                    icon: Icons.graphic_eq_rounded,
                    color: ThemeColors.getPrimary(context),
                    title: 'Peak Leak Hours',
                    description: 'Most incidents occur between 2:00 AM and 4:00 AM when system pressure is highest.',
                  ),
                  const SizedBox(height: 12),
                  _InsightCard(
                    icon: Icons.warning_amber_rounded,
                    color: ThemeColors.getLeakDetected(context),
                    title: 'Vulnerable Location',
                    description: 'North Grid Sector 4 accounts for 42% of all reported anomalies this month.',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PeriodChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PeriodChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? ThemeColors.getPrimary(context) : ThemeColors.getCardBackground(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? Colors.transparent : ThemeColors.getBorderColor(context)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : ThemeColors.getTextSecondary(context),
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
                  style: TextStyle(color: ThemeColors.getTextSecondary(context), fontSize: 13, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(color: badgeColor.withValues(alpha: 0.15), shape: BoxShape.circle),
                child: Icon(badgeIcon, color: badgeColor, size: 14),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(value, style: TextStyle(color: ThemeColors.getTextPrimary(context), fontSize: 26, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.trending_up_rounded, size: 14, color: trendColor),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  trendText,
                  style: TextStyle(color: trendColor, fontSize: 11.5, fontWeight: FontWeight.w600),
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

class _InsightCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String description;

  const _InsightCard({required this.icon, required this.color, required this.title, required this.description});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ThemeColors.getCardBackground(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ThemeColors.getBorderColor(context)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.15), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: ThemeColors.getTextPrimary(context), fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(description, style: TextStyle(color: ThemeColors.getTextSecondary(context), fontSize: 12.5)),
              ],
            ),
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
      final barHeight = maxValue == 0 ? 0.0 : (values[i] / maxValue) * size.height;
      final rect = Rect.fromLTWH(i * (barWidth + gap), size.height - barHeight, barWidth, barHeight);
      final rrect = RRect.fromRectAndCorners(rect, topLeft: const Radius.circular(6), topRight: const Radius.circular(6));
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
    final range = (maxValue - minValue).abs() < 0.0001 ? 1.0 : maxValue - minValue;
    final stepX = size.width / (values.length - 1);

    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(i * stepX, size.height - ((values[i] - minValue) / range) * size.height),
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
