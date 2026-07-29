import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

/// Banner content height below the status bar inset — top padding (28) +
/// icon row height (52, the tallest sibling in the row) + bottom padding
/// (40). Used by auth screens to position the overlapping [AuthContentCard]
/// in a [Stack]. Keep in sync with the padding/sizes in [AuthHeaderBanner]
/// below if either changes.
const kAuthHeaderContentHeight = 120.0;

/// How far [AuthContentCard] overlaps up into the banner.
const kAuthCardOverlap = 24.0;

/// The blue gradient background layer shared by the login and registration
/// screens: logo, "TuBerya" title, and subtitle only — nothing else lives
/// here. It's a plain rectangle (no rounding of its own); [AuthContentCard]
/// is what supplies the rounded seam where it overlaps this banner in a
/// [Stack]. Draws edge-to-edge behind the status bar — place this outside
/// any top [SafeArea], not inside one.
class AuthHeaderBanner extends StatelessWidget {
  const AuthHeaderBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(30, topInset + 28, 30, 40),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ThemeColors.getPrimary(context), ThemeColors.getPrimaryDark(context)],
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.water_drop_rounded, color: Colors.white, size: 26),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'TuBerya',
                  style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 2),
                Text(
                  'Monitor your water system',
                  style: TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
