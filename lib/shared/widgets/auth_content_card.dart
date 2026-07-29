import 'package:flutter/material.dart';

/// The rounded-top foreground card that overlaps [AuthHeaderBanner] in a
/// [Stack] on the login/registration screens — this is the actual content
/// container (heading, fields, button, bottom link), positioned by the
/// caller to overlap the banner using [kAuthHeaderContentHeight] and
/// [kAuthCardOverlap].
class AuthContentCard extends StatelessWidget {
  const AuthContentCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(36),
          topRight: Radius.circular(36),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: child,
        ),
      ),
    );
  }
}
