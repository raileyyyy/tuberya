import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

/// Content height below the status bar inset — top padding (14) + top row
/// (32, sized by the header's 32x32 leading/action buttons) + spacing (10)
/// + title (34) + spacing (6) + subtitle (16) + bottom padding (40). Used to
/// position the overlapping content card (e.g. [AuthContentCard]) in a
/// [Stack] for the simple title/subtitle screens (Dashboard, Sensors,
/// Reports). Account Settings' avatar header is taller and computes its own
/// card offset locally. Keep this in sync with the padding/sizes below — and
/// with the leading/action button size in the screen that supplies them —
/// if either changes.
const kResidentHeaderContentHeight = 152.0;

/// How far the overlapping content card reaches up into the banner.
const kResidentCardOverlap = 24.0;

/// The blue gradient header shared by resident-facing screens: an optional
/// leading widget (e.g. a back button), a row of trailing action icons, and
/// either a title/subtitle pair or a fully custom [titleContent] (e.g. the
/// avatar + name/role row on Account Settings). Same gradient and layered
/// [Stack]-over-rounded-card pattern as [AuthHeaderBanner], adapted for
/// screens that need in-place navigation/actions instead of a logo. Draws
/// edge-to-edge behind the status bar — place this outside any top
/// [SafeArea], not inside one.
class ResidentHeaderBanner extends StatelessWidget {
  final Widget? leading;
  final List<Widget> actions;
  final String? title;
  final String? subtitle;
  final Widget? titleContent;

  const ResidentHeaderBanner({
    super.key,
    this.leading,
    this.actions = const [],
    this.title,
    this.subtitle,
    this.titleContent,
  }) : assert(
         titleContent != null || title != null,
         'Provide either title (with optional subtitle) or titleContent.',
       );

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(20, topInset + 14, 12, 40),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ThemeColors.getPrimary(context), ThemeColors.getPrimaryDark(context)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leading != null || actions.isNotEmpty) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                leading ?? const SizedBox.shrink(),
                if (actions.isNotEmpty) Row(children: actions),
              ],
            ),
            const SizedBox(height: 10),
          ],
          titleContent ??
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title!,
                    style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      subtitle!,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13),
                    ),
                  ],
                ],
              ),
        ],
      ),
    );
  }
}

/// The back-arrow affordance used by resident sub-pages (Sensors, Reports,
/// Account Settings) in [ResidentHeaderBanner.leading].
class ResidentHeaderBackButton extends StatelessWidget {
  final VoidCallback onPressed;

  const ResidentHeaderBackButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onPressed,
      child: const Padding(
        padding: EdgeInsets.all(4),
        child: Icon(Icons.arrow_back_rounded, color: Colors.white, size: 22),
      ),
    );
  }
}
