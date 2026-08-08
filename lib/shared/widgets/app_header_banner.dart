import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

const kAppHeaderContentHeight = 152.0;

const kAppCardOverlap = 24.0;

const kAppAvatarHeaderContentHeight = 140.0;

class AppHeaderBanner extends StatelessWidget {
  final Widget? leading;
  final List<Widget> actions;
  final String? title;
  final String? subtitle;
  final Widget? titleContent;

  const AppHeaderBanner({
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
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [ThemeColors.getHeaderGradientStart(context), ThemeColors.getHeaderGradientEnd(context)],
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

class AppHeaderBackButton extends StatelessWidget {
  final VoidCallback onPressed;

  const AppHeaderBackButton({super.key, required this.onPressed});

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

/// The avatar + name/role row used as [AppHeaderBanner.titleContent] on the
/// resident and admin Settings screens — pair with
/// [kAppAvatarHeaderContentHeight], not [kAppHeaderContentHeight], when
/// positioning the overlapping [AppContentCard].
class AppHeaderAvatarTitle extends StatelessWidget {
  final String name;
  final String subtitle;

  const AppHeaderAvatarTitle({super.key, required this.name, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.18),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.person_outline, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12.5),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A compact 32x32 icon button for [AppHeaderBanner]'s action row —
/// smaller than Material's default 48x48 [IconButton] tap target so
/// several icons fit the header row at the height
/// [kAppHeaderContentHeight] assumes.
class AppHeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const AppHeaderIconButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, color: Colors.white, size: 20),
      iconSize: 20,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      visualDensity: VisualDensity.compact,
    );
  }
}