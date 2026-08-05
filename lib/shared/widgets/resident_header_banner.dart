import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

const kResidentHeaderContentHeight = 152.0;

const kResidentCardOverlap = 24.0;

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
