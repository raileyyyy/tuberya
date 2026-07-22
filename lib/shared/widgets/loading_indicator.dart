import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

class LoadingIndicator extends StatelessWidget {
  final String? message;

  const LoadingIndicator({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: ThemeColors.getPrimary(context)),
          if (message != null) ...[
            const SizedBox(height: 12),
            Text(message!, style: TextStyle(color: ThemeColors.getTextSecondary(context))),
          ],
        ],
      ),
    );
  }
}
