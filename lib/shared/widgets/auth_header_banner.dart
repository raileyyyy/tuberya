import 'package:flutter/material.dart';
import 'app_header_banner.dart';

class AuthHeaderBanner extends StatelessWidget {
  const AuthHeaderBanner({super.key, this.leading});
  final Widget? leading;
  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leading != null) ...[leading!, const SizedBox(height: 12)],
          Row(
            children: [
              Image.asset(
                'assets/branding/tuberya-mark.png',
                width: 44,
                height: 44,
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
                        fontSize: 22,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Water leak monitoring',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              const HeaderThemeButton(),
            ],
          ),
        ],
      ),
    ),
  );
}
