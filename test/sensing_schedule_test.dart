import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/models/sensing_schedule.dart';

void main() {
  group('SensingSchedule.fromDocument', () {
    test('reads a saved configuration', () {
      final schedule = SensingSchedule.fromDocument('household-1', {
        'inactive_start': '23:30',
        'inactive_end': '05:15',
        'boost_multiplier': 3,
        'is_enabled': false,
      });

      expect(schedule.householdId, 'household-1');
      expect(schedule.inactiveStart, const TimeOfDay(hour: 23, minute: 30));
      expect(schedule.inactiveEnd, const TimeOfDay(hour: 5, minute: 15));
      expect(schedule.boostMultiplier, 3.0);
      expect(schedule.isEnabled, isFalse);
    });

    test('falls back to the defaults for anything missing or malformed', () {
      final defaults = SensingSchedule.defaults('household-1');

      for (final row in <Map<String, dynamic>>[
        <String, dynamic>{},
        {'inactive_start': '25:00', 'inactive_end': '06:61'},
        {'inactive_start': 'midnight', 'inactive_end': 42},
        {'inactive_start': '22:00:00', 'inactive_end': ''},
      ]) {
        final schedule = SensingSchedule.fromDocument('household-1', row);

        expect(schedule.inactiveStart, defaults.inactiveStart);
        expect(schedule.inactiveEnd, defaults.inactiveEnd);
        expect(schedule.boostMultiplier, defaults.boostMultiplier);
        expect(schedule.isEnabled, defaults.isEnabled);
      }
    });
  });

  group('SensingSchedule.toDocument', () {
    test('writes zero-padded times', () {
      final schedule = SensingSchedule.defaults('household-1').copyWith(
        inactiveStart: const TimeOfDay(hour: 9, minute: 5),
        inactiveEnd: const TimeOfDay(hour: 0, minute: 0),
      );

      final stored = schedule.toDocument();

      expect(stored['inactive_start'], '09:05');
      expect(stored['inactive_end'], '00:00');
    });

    test('round-trips', () {
      final schedule = SensingSchedule.defaults('household-1');
      final restored = SensingSchedule.fromDocument(
        'household-1',
        schedule.toDocument(),
      );

      expect(restored.inactiveStart, schedule.inactiveStart);
      expect(restored.inactiveEnd, schedule.inactiveEnd);
      expect(restored.boostMultiplier, schedule.boostMultiplier);
      expect(restored.isEnabled, schedule.isEnabled);
    });
  });
}
