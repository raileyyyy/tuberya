import 'dart:async';
import 'package:flutter/material.dart';

mixin SmsCooldown<T extends StatefulWidget> on State<T> {
  Timer? _smsTimer;
  int resendSeconds = 0;
  bool get canResend => resendSeconds == 0;
  String get resendLabel =>
      canResend ? 'Resend Code' : 'Resend in ${resendSeconds}s';

  void startSmsCooldown() {
    _smsTimer?.cancel();
    resendSeconds = 60;
    _smsTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => resendSeconds--);
      if (resendSeconds <= 0) timer.cancel();
    });
  }

  @override
  void dispose() {
    _smsTimer?.cancel();
    super.dispose();
  }
}
