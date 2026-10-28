import '../../models/pipe_telemetry.dart';

/// What happened to one incoming frame.
enum FrameVerdict {
  /// A new, dated, fresh frame: it is classified.
  accepted,

  /// Same identity as a frame already seen (redelivery or replay).
  duplicate,

  /// Older than the newest frame already seen.
  outOfOrder,

  /// No server time and no trustworthy receipt time.
  undated,

  /// Older than the stale-after limit; shown as stale, never classified.
  stale,
}

/// Accepts each physical reading at most once, in measurement order.
///
/// Identity is the pair (server timestamp, board uptime). Ordering uses the
/// server timestamp when both frames have one, otherwise the observation
/// time. Rejected frames never touch the sustained-condition counters.
class FrameGate {
  FrameGate({this.memory = 64});

  /// How many recent frame identities are remembered for replay detection.
  final int memory;

  // Set literals keep insertion order, so the oldest identity is first.
  final _recent = <String>{};
  PipeTelemetry? _lastAccepted;
  PipeTelemetry? _newestSeen;

  PipeTelemetry? get lastAccepted => _lastAccepted;

  /// The newest dated frame seen, accepted or stale.
  PipeTelemetry? get newestSeen => _newestSeen;

  FrameVerdict consider(
    PipeTelemetry frame, {
    required DateTime now,
    required Duration staleAfter,
  }) {
    final at = frame.recordedAt;
    if (at == null) return FrameVerdict.undated;
    final identity = _identity(frame);
    if (_recent.contains(identity)) return FrameVerdict.duplicate;

    final newest = _newestSeen;
    if (newest != null) {
      final newestTs = newest.serverTimestamp;
      final frameTs = frame.serverTimestamp;
      if (newestTs != null && frameTs != null) {
        if (frameTs.isBefore(newestTs)) return FrameVerdict.outOfOrder;
        if (frameTs == newestTs) return FrameVerdict.duplicate;
      } else {
        if (frame.uptimeMs != null &&
            frame.uptimeMs == newest.uptimeMs &&
            frameTs == newestTs) {
          return FrameVerdict.duplicate;
        }
        if (at.isBefore(newest.recordedAt!)) return FrameVerdict.outOfOrder;
      }
    }

    _remember(identity);
    _newestSeen = frame;
    if (now.difference(at) > staleAfter) return FrameVerdict.stale;
    _lastAccepted = frame;
    return FrameVerdict.accepted;
  }

  /// Forgets ordering and pairing, e.g. when the telemetry source changes.
  void reset() {
    _recent.clear();
    _lastAccepted = null;
    _newestSeen = null;
  }

  void _remember(String identity) {
    _recent.add(identity);
    while (_recent.length > memory) {
      _recent.remove(_recent.first);
    }
  }

  static String _identity(PipeTelemetry frame) =>
      '${frame.serverTimestamp?.millisecondsSinceEpoch ?? '-'}|'
      '${frame.uptimeMs ?? '-'}|'
      '${frame.serverTimestamp == null ? frame.receivedAt?.millisecondsSinceEpoch : ''}';
}
