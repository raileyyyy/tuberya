import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

class DashboardSurface extends StatelessWidget {
  const DashboardSurface({
    super.key,
    required this.child,
    this.padding = 18,
    this.color,
    this.borderColor,
  });
  final Widget child;
  final double padding;
  final Color? color, borderColor;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: color ?? ThemeColors.getCardBackground(context),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(
        color: borderColor ?? ThemeColors.getBorderColor(context),
      ),
    ),
    child: child,
  );
}

class DashboardEyebrow extends StatelessWidget {
  const DashboardEyebrow(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.5,
      height: 1.5,
      color: color ?? ThemeColors.getTextTertiary(context),
    ),
  );
}

class ReadingValue extends StatelessWidget {
  const ReadingValue({
    super.key,
    required this.value,
    required this.unit,
    this.size = 30,
  });
  final String value, unit;
  final double size;
  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.end,
    spacing: 5,
    children: [
      AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        child: Text(
          value,
          key: ValueKey(value),
          style: TextStyle(
            fontSize: size,
            height: 1.15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.9,
            color: ThemeColors.getTextPrimary(context),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Text(
          unit,
          style: TextStyle(
            fontSize: 11,
            height: 1.4,
            color: ThemeColors.getTextSecondary(context),
          ),
        ),
      ),
    ],
  );
}

class DashboardSectionTitle extends StatelessWidget {
  const DashboardSectionTitle(this.title, {super.key, this.action});
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final text = Text(
      title,
      style: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 16,
        height: 1.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        color: ThemeColors.getTextPrimary(context),
      ),
    );
    if (MediaQuery.textScalerOf(context).scale(16) > 24) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [text, ?action],
      );
    }
    return Row(
      children: [
        Expanded(child: text),
        ?action,
      ],
    );
  }
}

class DashboardMessage extends StatelessWidget {
  const DashboardMessage({
    super.key,
    required this.title,
    required this.message,
    required this.icon,
  });
  final String title, message;
  final IconData icon;
  @override
  Widget build(BuildContext context) => DashboardSurface(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: ThemeColors.getTextSecondary(context), size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: ThemeColors.getTextPrimary(context),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                message,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: ThemeColors.getTextSecondary(context),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
