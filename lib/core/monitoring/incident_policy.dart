import '../detection/leak_classifier.dart';
import 'sustained_tracker.dart';

/// The open local incident for a segment, as the policy needs to see it.
class OpenIncidentRef {
  const OpenIncidentRef({
    required this.id,
    required this.isLeak,
    required this.lastObservedAt,
  });

  final String id;
  final bool isLeak;
  final DateTime lastObservedAt;
}

enum IncidentAction {
  none,

  /// Open a new incident.
  create,

  /// Upgrade the open suspect incident to Leak Detected.
  escalate,

  /// The condition returned after recovery while the incident is still open.
  recur,

  /// The condition continues; refresh the incident's last observation.
  touch,
}

class IncidentDecision {
  const IncidentDecision._(this.action, {this.incidentId, this.isLeak = false});

  static const none = IncidentDecision._(IncidentAction.none);

  final IncidentAction action;
  final String? incidentId;

  /// Severity for [IncidentAction.create].
  final bool isLeak;

  /// Whether this decision produces a notification entry.
  bool get notifies =>
      action == IncidentAction.create ||
      action == IncidentAction.escalate ||
      action == IncidentAction.recur;
}

/// One active incident per segment; no duplicates for an unchanged
/// condition; never resolves on its own.
class IncidentPolicy {
  IncidentPolicy._();

  /// The minimum spacing between "still observed" updates, so a sustained
  /// condition does not cause a storage write for every frame.
  static const Duration touchInterval = Duration(minutes: 1);

  static IncidentDecision decide({
    required SustainedStep step,
    required OpenIncidentRef? open,
    required bool armed,
    required DateTime at,
  }) {
    final level = step.sustainedLevel;
    final isLeak = level == MonitoringLevel.leakDetected;
    if (step.isEdge) {
      if (open == null) {
        // A worsening to Leak Detected is a changed condition, so it opens
        // an incident even if an earlier suspect one was just resolved.
        if (armed || (step.leakEdge && isLeak)) {
          return IncidentDecision._(IncidentAction.create, isLeak: isLeak);
        }
        return IncidentDecision.none;
      }
      if (isLeak && !open.isLeak) {
        return IncidentDecision._(
          IncidentAction.escalate,
          incidentId: open.id,
          isLeak: true,
        );
      }
      return IncidentDecision._(
        armed ? IncidentAction.recur : IncidentAction.touch,
        incidentId: open.id,
        isLeak: open.isLeak,
      );
    }
    if (open != null &&
        level != null &&
        level.isAbnormal &&
        at.difference(open.lastObservedAt) >= touchInterval) {
      return IncidentDecision._(
        IncidentAction.touch,
        incidentId: open.id,
        isLeak: open.isLeak,
      );
    }
    return IncidentDecision.none;
  }
}
