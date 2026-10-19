import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final titleWidget = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 16,
              height: 1.5,
              fontWeight: FontWeight.w600,
              color: ThemeColors.getTextPrimary(context),
              letterSpacing: -0.25,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: TextStyle(
                color: ThemeColors.getTextSecondary(context),
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ],
        ],
      );
      if (constraints.maxWidth < 240 ||
          MediaQuery.textScalerOf(context).scale(16) > 24) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [titleWidget, ?trailing],
        );
      }
      return Row(
        children: [
          Expanded(child: titleWidget),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      );
    },
  );
}
