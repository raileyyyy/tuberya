import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

/// A placeholder shown for empty lists (no alerts, no sensors, etc.) so
/// screens don't just render blank space while streams are still loading
/// or have no data yet.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;

  const EmptyState({super.key, required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(icon, color: ThemeColors.getTextTertiary(context)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
            ),
          ],
        ),
      ),
    );
  }
}
