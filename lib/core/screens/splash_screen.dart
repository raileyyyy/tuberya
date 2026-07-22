import 'package:flutter/material.dart';
import '../../shared/widgets/tuberya_logo.dart';
import '../theme/theme_colors.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const TuBeryaLogo(),
            const SizedBox(height: 40),
            Text(
              'Leak Detection & Localization',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: ThemeColors.getTextSecondary(context),
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 48),
            SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: ThemeColors.getPrimary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
