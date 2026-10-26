import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

class TuBeryaNavigationBar extends StatelessWidget {
  const TuBeryaNavigationBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
  });
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<BottomNavigationBarItem> items;
  @override
  Widget build(BuildContext context) => Material(
    color: ThemeColors.getCardBackground(context),
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: ThemeColors.getBorderColor(context)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: Semantics(
                    selected: i == currentIndex,
                    button: true,
                    label: items[i].label,
                    onTap: () => onTap(i),
                    excludeSemantics: true,
                    child: Tooltip(
                      message: items[i].label ?? '',
                      child: InkWell(
                        onTap: () => onTap(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 3,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedContainer(
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 180),
                                width: 48,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: i == currentIndex
                                      ? ThemeColors.getPrimary(
                                          context,
                                        ).withValues(alpha: 0.13)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: IconTheme(
                                  data: IconThemeData(
                                    size: 21,
                                    color: i == currentIndex
                                        ? ThemeColors.getPrimary(context)
                                        : ThemeColors.getTextTertiary(context),
                                  ),
                                  child: i == currentIndex
                                      ? items[i].activeIcon
                                      : items[i].icon,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                items[i].label ?? '',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10,
                                  height: 1.3,
                                  fontWeight: i == currentIndex
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: i == currentIndex
                                      ? ThemeColors.getPrimary(context)
                                      : ThemeColors.getTextTertiary(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
