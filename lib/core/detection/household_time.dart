/// The household's clock, used for inactive hours and day boundaries.
///
/// A fixed UTC offset is used instead of a time-zone database. This is exact
/// for Asia/Manila, which has not observed daylight saving time since 1978;
/// a household in a zone with daylight saving would need a tz database.
class HouseholdTimeZone {
  const HouseholdTimeZone(this.name, this.utcOffset);

  static const HouseholdTimeZone manila = HouseholdTimeZone(
    'Asia/Manila',
    Duration(hours: 8),
  );

  final String name;
  final Duration utcOffset;

  /// [instant]'s wall-clock time in this zone, as a UTC-flagged DateTime
  /// whose fields read as local wall time. Never compare it to instants.
  DateTime wallClock(DateTime instant) => instant.toUtc().add(utcOffset);

  /// Minutes after local midnight at [instant].
  int minuteOfDay(DateTime instant) {
    final wall = wallClock(instant);
    return wall.hour * 60 + wall.minute;
  }

  /// The instant of local midnight on [instant]'s local day.
  DateTime startOfDay(DateTime instant) {
    final wall = wallClock(instant);
    return DateTime.utc(wall.year, wall.month, wall.day).subtract(utcOffset);
  }

  /// The instant of local midnight on the given local calendar date.
  DateTime startOfDate(int year, int month, int day) =>
      DateTime.utc(year, month, day).subtract(utcOffset);

  /// Whether [instant] falls in [startMinute, endMinute). A window whose end
  /// is earlier than its start wraps past midnight. Equal bounds mean an
  /// empty window.
  bool isWithin(DateTime instant, int startMinute, int endMinute) {
    if (startMinute == endMinute) return false;
    final minute = minuteOfDay(instant);
    return startMinute < endMinute
        ? minute >= startMinute && minute < endMinute
        : minute >= startMinute || minute < endMinute;
  }

  String get offsetLabel {
    final minutes = utcOffset.inMinutes;
    final sign = minutes < 0 ? '−' : '+';
    final abs = minutes.abs();
    final h = (abs ~/ 60).toString().padLeft(2, '0');
    final m = (abs % 60).toString().padLeft(2, '0');
    return 'UTC$sign$h:$m';
  }

  String get label => '$name ($offsetLabel)';

  @override
  bool operator ==(Object other) =>
      other is HouseholdTimeZone &&
      other.name == name &&
      other.utcOffset == utcOffset;

  @override
  int get hashCode => Object.hash(name, utcOffset);
}
