import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/leak_classifier.dart';
import 'package:tuberya/core/monitoring/sustained_tracker.dart';

final _t0 = DateTime.utc(2026, 11, 1, 2);

SustainedTracker _tracker() => SustainedTracker(
  sustainedDuration: const Duration(seconds: 30),
  leakDuration: const Duration(seconds: 30),
  corroboratedLeakDuration: const Duration(seconds: 15),
  continuityGap: const Duration(seconds: 6),
  rearmAfter: const Duration(seconds: 60),
);

/// Observes [level] every 5 s for [frames] frames starting at [from]
/// seconds, and returns the steps.
List<SustainedStep> _run(
  SustainedTracker t,
  int from,
  int frames,
  MonitoringLevel level, [
  LeakRule rule = LeakRule.none,
]) => [
  for (var i = 0; i < frames; i++)
    t.observe(level, _t0.add(Duration(seconds: from + 5 * i)), leakRule: rule),
];

const _leak = MonitoringLevel.leakDetected;

void main() {
  test('V + T + F is established after 30 s', () {
    final t = _tracker();
    final steps = _run(t, 0, 7, _leak, LeakRule.flowSupported);
    expect(steps[5].sustainedLevel, isNot(_leak), reason: '25 s');
    expect(steps[6].sustainedLevel, _leak);
    expect(steps[6].leakEdge, isTrue);
    expect(steps[6].leakRule, LeakRule.flowSupported);
  });

  test('V + T + F + P is established after 15 s', () {
    final t = _tracker();
    final steps = _run(t, 0, 4, _leak, LeakRule.hydraulicCorroborated);
    expect(steps[2].sustainedLevel, isNull, reason: '10 s');
    expect(steps[3].sustainedLevel, _leak);
    expect(steps[3].leakRule, LeakRule.hydraulicCorroborated);
    expect(steps[3].abnormalEdge && steps[3].leakEdge, isTrue);
  });

  test('the 15 s rule never reuses time that lacked pressure support', () {
    final t = _tracker();
    _run(t, 0, 3, _leak, LeakRule.flowSupported); // 0–10 s without P
    final corroborated = _run(t, 15, 4, _leak, LeakRule.hydraulicCorroborated);
    // P from 15 s: at 25 s the corroborated run is only 10 s.
    expect(corroborated[2].corroboratedFor, const Duration(seconds: 10));
    expect(corroborated[2].sustainedLevel, isNull);
    expect(corroborated[3].sustainedLevel, _leak, reason: 'P for 15 s');
    expect(corroborated[3].leakRule, LeakRule.hydraulicCorroborated);
  });

  test('V + T + F time still counts toward the 30 s rule after P drops', () {
    final t = _tracker();
    _run(t, 0, 2, _leak, LeakRule.hydraulicCorroborated); // 0–5 s with P
    final flow = _run(t, 10, 5, _leak, LeakRule.flowSupported);
    expect(flow[3].sustainedLevel, isNull, reason: '25 s');
    expect(flow[4].sustainedLevel, _leak);
    expect(flow[4].leakRule, LeakRule.flowSupported);
  });

  test('an established leak stays established when P drops out', () {
    final t = _tracker();
    _run(t, 0, 4, _leak, LeakRule.hydraulicCorroborated);
    final after = _run(t, 20, 3, _leak, LeakRule.flowSupported);
    expect(after.every((s) => s.sustainedLevel == _leak), isTrue);
    expect(after.any((s) => s.leakEdge), isFalse);
  });

  test('losing V + T + F ends the leak and its timers', () {
    final t = _tracker();
    _run(t, 0, 4, _leak, LeakRule.hydraulicCorroborated);
    final suspect = t.observe(
      MonitoringLevel.suspect,
      _t0.add(const Duration(seconds: 20)),
    );
    expect(suspect.leakFor, isNull);
    expect(suspect.sustainedLevel, isNot(_leak));
    final back = _run(t, 25, 3, _leak, LeakRule.hydraulicCorroborated);
    expect(back[2].sustainedLevel, isNot(_leak), reason: 'restarted');
  });

  test('a gap above the continuity limit restarts every timer', () {
    final t = _tracker();
    _run(t, 0, 3, _leak, LeakRule.hydraulicCorroborated);
    final late = t.observe(
      _leak,
      _t0.add(const Duration(seconds: 17)),
      leakRule: LeakRule.hydraulicCorroborated,
    );
    expect(late.continuityBroken, isTrue);
    expect(late.corroboratedFor, Duration.zero);
  });

  test('advisory levels are sustained but never edge an incident', () {
    final t = _tracker();
    final steps = _run(t, 0, 8, MonitoringLevel.hydraulicWarning);
    expect(steps[6].sustainedLevel, MonitoringLevel.hydraulicWarning);
    expect(steps.any((s) => s.isEdge), isFalse);
    final other = t.observe(
      MonitoringLevel.vibrationAnomaly,
      _t0.add(const Duration(seconds: 40)),
    );
    expect(other.advisoryFor, Duration.zero, reason: 'a different advisory');
    expect(other.sustainedLevel, isNull);
  });

  test('advisory readings are not recovery for rearm', () {
    final t = _tracker()..armed = false;
    final steps = _run(t, 0, 20, MonitoringLevel.vibrationAnomaly);
    expect(steps.any((s) => s.rearmed), isFalse);
    expect(t.armed, isFalse);
  });

  test('a suspect after an advisory is a new incident edge', () {
    final t = _tracker();
    _run(t, 0, 8, MonitoringLevel.vibrationAnomaly);
    final suspect = _run(t, 40, 7, MonitoringLevel.suspect);
    expect(suspect.last.sustainedLevel, MonitoringLevel.suspect);
    expect(suspect.last.abnormalEdge, isTrue);
  });
}
