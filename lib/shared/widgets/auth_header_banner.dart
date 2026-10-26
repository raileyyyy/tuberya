import 'package:flutter/material.dart';

class AuthHeaderBanner extends StatelessWidget {
  const AuthHeaderBanner({super.key, this.leading});
  final Widget? leading;
  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leading != null) ...[leading!, const SizedBox(height: 12)],
          Row(
            children: [
              Image.asset(
                'assets/branding/tuberya-mark.png',
                width: 52,
                height: 52,
              ),
              const SizedBox(width: 16),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TuBerya',
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 24,
                        height: 1.33,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Monitor your water system',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
