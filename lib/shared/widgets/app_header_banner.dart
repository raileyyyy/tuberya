import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/theme_colors.dart';

/// The header and rounded sheet share one scroll surface, so large text
/// grows naturally rather than being clipped by a fixed header height.
class AppPageLayout extends StatelessWidget {
  const AppPageLayout({super.key, required this.header, required this.child});
  final Widget header;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      statusBarColor: Colors.transparent,
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            ThemeColors.getHeaderGradientStart(context),
            ThemeColors.getHeaderGradientEnd(context),
          ],
        ),
      ),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(child: header),
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final remaining =
                  constraints.viewportMainAxisExtent -
                  constraints.precedingScrollExtent;
              return SliverToBoxAdapter(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: remaining > 0 ? remaining : 0,
                  ),
                  child: child,
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}

class AppHeaderBanner extends StatelessWidget {
  const AppHeaderBanner({
    super.key,
    this.leading,
    this.actions = const [],
    this.title,
    this.subtitle,
    this.titleContent,
  }) : assert(titleContent != null || title != null);
  final Widget? leading;
  final List<Widget> actions;
  final String? title;
  final String? subtitle;
  final Widget? titleContent;
  @override
  Widget build(BuildContext context) {
    final hasToolbar = leading != null || actions.isNotEmpty;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, hasToolbar ? 8 : 28, 24, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasToolbar) ...[
              Row(children: [?leading, const Spacer(), ...actions]),
              const SizedBox(height: 16),
            ],
            titleContent ??
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title!,
                      style: const TextStyle(
                        fontFamily: 'Poppins',
                        color: Colors.white,
                        fontSize: 24,
                        height: 1.33,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
          ],
        ),
      ),
    );
  }
}

class AppHeaderBackButton extends StatelessWidget {
  const AppHeaderBackButton({super.key, required this.onPressed});
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => AppHeaderIconButton(
    icon: Icons.arrow_back_rounded,
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: onPressed,
  );
}

class AppHeaderIconButton extends StatelessWidget {
  const AppHeaderIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: tooltip,
    icon: Icon(icon, color: Colors.white, size: 22),
    style: IconButton.styleFrom(
      minimumSize: const Size(48, 48),
      backgroundColor: Colors.white.withValues(alpha: 0.09),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
    ),
  );
}

class AppHeaderAvatarTitle extends StatelessWidget {
  const AppHeaderAvatarTitle({
    super.key,
    required this.name,
    required this.subtitle,
  });
  final String name;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: const Icon(
          Icons.person_outline_rounded,
          color: Colors.white,
          size: 28,
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: const TextStyle(
                fontFamily: 'Poppins',
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ],
        ),
      ),
    ],
  );
}
