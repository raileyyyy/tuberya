import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/detection/leak_classifier.dart';
import '../models/app_notification.dart';
import '../models/leak_alert.dart';

/// Isolates device-local records by signed-in account and household.
/// Records from one scope are never visible in another.
class StorageScope {
  const StorageScope({required this.accountId, required this.householdId});

  final String accountId;
  final String householdId;

  /// The trailing `live` segment predates the removal of simulation mode
  /// and is kept so records already on the device stay readable.
  String get prefix =>
      'tuberya.v1/${Uri.encodeComponent(accountId)}/'
      '${Uri.encodeComponent(householdId)}/live';

  @override
  bool operator ==(Object other) =>
      other is StorageScope &&
      other.accountId == accountId &&
      other.householdId == householdId;

  @override
  int get hashCode => Object.hash(accountId, householdId);
}

/// Hourly aggregate of accepted (fresh, deduplicated) frames. Only these
/// aggregates are stored, so analytics never re-record stale values and a
/// sustained session costs about one write per hour.
class HourlyObservation {
  HourlyObservation(this.hourStart);

  final DateTime hourStart;
  int frames = 0;
  double pressureSum = 0;
  int pressureCount = 0;
  double differenceSum = 0;
  int differenceCount = 0;
  double inletSum = 0;
  int inletCount = 0;
  double outletSum = 0;
  int outletCount = 0;

  double? get pressureMean =>
      pressureCount == 0 ? null : pressureSum / pressureCount;
  double? get differenceMean =>
      differenceCount == 0 ? null : differenceSum / differenceCount;
  double? get inletMean => inletCount == 0 ? null : inletSum / inletCount;
  double? get outletMean => outletCount == 0 ? null : outletSum / outletCount;

  void add(EvaluatedReadings r) {
    frames++;
    if (r.pressurePsi != null) {
      pressureSum += r.pressurePsi!;
      pressureCount++;
    }
    if (r.differenceLpm != null) {
      differenceSum += r.differenceLpm!;
      differenceCount++;
    }
    if (r.inletLpm != null) {
      inletSum += r.inletLpm!;
      inletCount++;
    }
    if (r.outletLpm != null) {
      outletSum += r.outletLpm!;
      outletCount++;
    }
  }

  void merge(HourlyObservation other) {
    frames += other.frames;
    pressureSum += other.pressureSum;
    pressureCount += other.pressureCount;
    differenceSum += other.differenceSum;
    differenceCount += other.differenceCount;
    inletSum += other.inletSum;
    inletCount += other.inletCount;
    outletSum += other.outletSum;
    outletCount += other.outletCount;
  }

  Map<String, Object> toJson() => {
    'h': hourStart.millisecondsSinceEpoch,
    'n': frames,
    'ps': pressureSum,
    'pn': pressureCount,
    'ds': differenceSum,
    'dn': differenceCount,
    'is': inletSum,
    'in': inletCount,
    'os': outletSum,
    'on': outletCount,
  };

  static HourlyObservation? fromJson(Object? value) {
    if (value is! Map || value['h'] is! int) return null;
    double d(String k) => value[k] is num ? (value[k] as num).toDouble() : 0;
    int i(String k) => value[k] is int ? value[k] as int : 0;
    return HourlyObservation(
        DateTime.fromMillisecondsSinceEpoch(value['h'] as int),
      )
      ..frames = i('n')
      ..pressureSum = d('ps')
      ..pressureCount = i('pn')
      ..differenceSum = d('ds')
      ..differenceCount = i('dn')
      ..inletSum = d('is')
      ..inletCount = i('in')
      ..outletSum = d('os')
      ..outletCount = i('on');
  }
}

/// Device-local incidents, inbox entries, rearm state and hourly
/// observations, stored in SharedPreferences under a [StorageScope].
///
/// Nothing here is synchronized to other devices or to Firestore.
class LocalMonitoringStore {
  LocalMonitoringStore(this._prefs);

  static const int maxIncidents = 200;
  static const Duration incidentRetention = Duration(days: 180);
  static const int maxInboxEntries = 100;
  static const int maxHourlyBuckets = 24 * 31;

  final SharedPreferences _prefs;
  final Map<String, StreamController<void>> _changes = {};

  // ── Incidents ──────────────────────────────────────────────────────────

  List<LeakAlert> incidents(StorageScope scope) {
    final raw = _prefs.getString('${scope.prefix}/incidents');
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [for (final row in decoded) ?LeakAlert.fromLocalJson(row)]
        ..sort((a, b) => b.triggeredAt.compareTo(a.triggeredAt));
    } on FormatException {
      return [];
    }
  }

  LeakAlert? incident(StorageScope scope, String id) {
    for (final incident in incidents(scope)) {
      if (incident.id == id) return incident;
    }
    return null;
  }

  /// The single active incident for [segmentId], if any.
  LeakAlert? openIncident(StorageScope scope, String segmentId) {
    for (final incident in incidents(scope)) {
      if (incident.isActive && incident.pipeSegmentId == segmentId) {
        return incident;
      }
    }
    return null;
  }

  /// Inserts or replaces [incident] by id, then applies retention: open
  /// incidents are always kept; resolved ones older than
  /// [incidentRetention] are dropped, then the oldest resolved beyond
  /// [maxIncidents].
  Future<void> saveIncident(
    StorageScope scope,
    LeakAlert incident, {
    required DateTime now,
  }) async {
    final all = incidents(scope)
      ..removeWhere((existing) => existing.id == incident.id)
      ..add(incident);
    all.removeWhere(
      (i) =>
          i.isResolved &&
          now.difference(i.resolvedAt ?? i.triggeredAt) > incidentRetention,
    );
    all.sort((a, b) => b.triggeredAt.compareTo(a.triggeredAt));
    while (all.length > maxIncidents) {
      final index = all.lastIndexWhere((i) => i.isResolved);
      if (index == -1) break;
      all.removeAt(index);
    }
    await _prefs.setString(
      '${scope.prefix}/incidents',
      jsonEncode([for (final i in all) i.toLocalJson()]),
    );
    _notify(scope, 'incidents');
  }

  Stream<List<LeakAlert>> watchIncidents(StorageScope scope) async* {
    yield incidents(scope);
    yield* _controller(scope, 'incidents').stream.map((_) => incidents(scope));
  }

  // ── Rearm state ────────────────────────────────────────────────────────

  bool armed(StorageScope scope, String segmentId) =>
      _prefs.getBool('${scope.prefix}/armed/$segmentId') ?? true;

  Future<void> setArmed(StorageScope scope, String segmentId, bool armed) =>
      _prefs.setBool('${scope.prefix}/armed/$segmentId', armed);

  // ── Inbox ──────────────────────────────────────────────────────────────

  List<AppNotification> inbox(StorageScope scope) {
    final raw = _prefs.getString('${scope.prefix}/inbox');
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [for (final row in decoded) ?AppNotification.fromLocalJson(row)]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } on FormatException {
      return [];
    }
  }

  /// Adds [entry] unless an entry with the same id exists. Returns whether
  /// it was added. Keeps the newest [maxInboxEntries].
  Future<bool> addInboxEntry(StorageScope scope, AppNotification entry) async {
    final all = inbox(scope);
    if (all.any((existing) => existing.id == entry.id)) return false;
    all
      ..add(entry)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _saveInbox(scope, all.take(maxInboxEntries).toList());
    return true;
  }

  Future<void> markRead(StorageScope scope, String id, DateTime at) async {
    final all = inbox(scope);
    final index = all.indexWhere((e) => e.id == id);
    if (index == -1 || all[index].isRead) return;
    all[index] = all[index].markedRead(at);
    await _saveInbox(scope, all);
  }

  Future<void> markAllRead(StorageScope scope, DateTime at) async {
    final all = inbox(scope);
    if (all.every((e) => e.isRead)) return;
    await _saveInbox(scope, [for (final e in all) e.markedRead(at)]);
  }

  Stream<List<AppNotification>> watchInbox(StorageScope scope) async* {
    yield inbox(scope);
    yield* _controller(scope, 'inbox').stream.map((_) => inbox(scope));
  }

  Future<void> _saveInbox(StorageScope scope, List<AppNotification> all) async {
    await _prefs.setString(
      '${scope.prefix}/inbox',
      jsonEncode([for (final e in all) e.toLocalJson()]),
    );
    _notify(scope, 'inbox');
  }

  // ── Hourly observations ────────────────────────────────────────────────

  List<HourlyObservation> hourly(StorageScope scope) {
    final raw = _prefs.getString('${scope.prefix}/hourly');
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [for (final row in decoded) ?HourlyObservation.fromJson(row)]
        ..sort((a, b) => a.hourStart.compareTo(b.hourStart));
    } on FormatException {
      return [];
    }
  }

  /// Merges [bucket] into any stored bucket for the same hour and keeps the
  /// newest [maxHourlyBuckets].
  Future<void> addHourly(StorageScope scope, HourlyObservation bucket) async {
    if (bucket.frames == 0) return;
    final all = hourly(scope);
    final index = all.indexWhere((b) => b.hourStart == bucket.hourStart);
    if (index == -1) {
      all.add(bucket);
    } else {
      all[index].merge(bucket);
    }
    all.sort((a, b) => a.hourStart.compareTo(b.hourStart));
    final kept = all.length > maxHourlyBuckets
        ? all.sublist(all.length - maxHourlyBuckets)
        : all;
    await _prefs.setString(
      '${scope.prefix}/hourly',
      jsonEncode([for (final b in kept) b.toJson()]),
    );
    _notify(scope, 'hourly');
  }

  Stream<List<HourlyObservation>> watchHourly(StorageScope scope) async* {
    yield hourly(scope);
    yield* _controller(scope, 'hourly').stream.map((_) => hourly(scope));
  }

  // ── Cleanup ────────────────────────────────────────────────────────────

  /// Removes everything the retired simulation mode left on this device:
  /// its per-account switch and scenario, and the generated incidents,
  /// inbox entries, rearm state and hourly observations it stored.
  /// Live records are untouched.
  Future<void> purgeRetiredSimulationData() async {
    for (final key in _prefs.getKeys().toList()) {
      if (isRetiredSimulationKey(key)) await _prefs.remove(key);
    }
  }

  /// Account settings were `tuberya.v1/{account}/simulation` and
  /// `…/simulation_scenario`; records were `tuberya.v1/{account}/
  /// {household}/simulation/…`. Account and household ids are URI-encoded,
  /// so they never contain a `/`.
  static bool isRetiredSimulationKey(String key) {
    final parts = key.split('/');
    if (parts.first != 'tuberya.v1') return false;
    if (parts.length == 3) {
      return parts[2] == 'simulation' || parts[2] == 'simulation_scenario';
    }
    return parts.length >= 5 && parts[3] == 'simulation';
  }

  /// Re-reads records written by the other monitor on this phone (the app
  /// and the background monitor run in separate isolates, each with its own
  /// preferences cache) and refreshes every open watcher.
  Future<void> reload() async {
    await _prefs.reload();
    for (final controller in _changes.values) {
      if (!controller.isClosed) controller.add(null);
    }
  }

  StreamController<void> _controller(StorageScope scope, String kind) =>
      _changes.putIfAbsent(
        '${scope.prefix}/$kind',
        StreamController<void>.broadcast,
      );

  void _notify(StorageScope scope, String kind) {
    final controller = _changes['${scope.prefix}/$kind'];
    if (controller != null && !controller.isClosed) controller.add(null);
  }
}
