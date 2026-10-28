import 'package:flutter/material.dart';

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

  factory SensingSchedule.fromDocument(
    String householdId,
    Map<String, dynamic> row,
  ) {
    final fallback = SensingSchedule.defaults(householdId);

    return SensingSchedule(
      householdId: householdId,
      inactiveStart: _parseTime(row['inactive_start']) ?? fallback.inactiveStart,
      inactiveEnd: _parseTime(row['inactive_end']) ?? fallback.inactiveEnd,
      boostMultiplier: (row['boost_multiplier'] as num?)?.toDouble() ??
          fallback.boostMultiplier,
      isEnabled: row['is_enabled'] as bool? ?? fallback.isEnabled,
    );
  }

  Map<String, dynamic> toDocument() {
    return {
      'inactive_start': _formatTime(inactiveStart),
      'inactive_end': _formatTime(inactiveEnd),
      'boost_multiplier': boostMultiplier,
      'is_enabled': isEnabled,
    };
  }

  int get inactiveStartMinute => inactiveStart.hour * 60 + inactiveStart.minute;
  int get inactiveEndMinute => inactiveEnd.hour * 60 + inactiveEnd.minute;

  static String _formatTime(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  static TimeOfDay? _parseTime(Object? value) {
    if (value is! String) return null;

    final parts = value.split(':');
    if (parts.length != 2) return null;

    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;

    return TimeOfDay(hour: hour, minute: minute);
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
