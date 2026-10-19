import 'package:flutter/material.dart';

class TuBeryaLogo extends StatelessWidget {
  const TuBeryaLogo({super.key, this.iconSize = 72, this.fontSize = 32});
  final double iconSize;
  final double fontSize;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Image.asset(
        'assets/branding/tuberya-mark.png',
        width: iconSize + 44,
        height: iconSize + 44,
      ),
      const SizedBox(height: 24),
      Text(
        'TuBerya',
        style: TextStyle(
          fontFamily: 'Poppins',
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          letterSpacing: -0.7,
        ),
      ),
    ],
  );
}
