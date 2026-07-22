import 'package:flutter/material.dart';

/// The "Parameter Module" from the manuscript: lets a household configure
/// inactive hours during which sensing frequency is boosted (e.g. overnight,
/// when any flow is unexpected and more frequent sampling helps catch leaks
/// sooner).
class SensingSchedule {
  final String householdId;
  final TimeOfDay inactiveStart;
  final TimeOfDay inactiveEnd;
  final double boostMultiplier;
  final bool isEnabled;

  const SensingSchedule({
    required this.householdId,
    required this.inactiveStart,
    required this.inactiveEnd,
    this.boostMultiplier = 2.0,
    this.isEnabled = true,
  });

  factory SensingSchedule.defaults(String householdId) {
    return SensingSchedule(
      householdId: householdId,
      inactiveStart: const TimeOfDay(hour: 22, minute: 0),
      inactiveEnd: const TimeOfDay(hour: 6, minute: 0),
    );
  }

  SensingSchedule copyWith({
    String? householdId,
    TimeOfDay? inactiveStart,
    TimeOfDay? inactiveEnd,
    double? boostMultiplier,
    bool? isEnabled,
  }) {
    return SensingSchedule(
      householdId: householdId ?? this.householdId,
      inactiveStart: inactiveStart ?? this.inactiveStart,
      inactiveEnd: inactiveEnd ?? this.inactiveEnd,
      boostMultiplier: boostMultiplier ?? this.boostMultiplier,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }
}
