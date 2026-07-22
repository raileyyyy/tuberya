import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

/// The TuBerya wordmark + water-drop icon, used on the splash and auth
/// screens in place of a static image asset.
class TuBeryaLogo extends StatelessWidget {
  final double iconSize;
  final double fontSize;

  const TuBeryaLogo({super.key, this.iconSize = 56, this.fontSize = 32});

  @override
  Widget build(BuildContext context) {
    final primary = ThemeColors.getPrimary(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: iconSize + 44,
          height: iconSize + 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: primary.withValues(alpha: 0.15),
          ),
          child: Icon(Icons.water_drop_rounded, size: iconSize, color: primary),
        ),
        const SizedBox(height: 16),
        Text(
          'TuBerya',
          style: TextStyle(
            color: primary,
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }
}
