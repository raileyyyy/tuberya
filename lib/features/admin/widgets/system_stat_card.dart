import 'package:flutter/material.dart';
import '../../../core/theme/theme_colors.dart';

class SystemStatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const SystemStatCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: ThemeColors.getPrimary(context)),
            const SizedBox(height: 10),
            Text(value, style: Theme.of(context).textTheme.displaySmall),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(color: ThemeColors.getTextSecondary(context), fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
