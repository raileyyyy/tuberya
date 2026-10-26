import 'dart:async';

import '../core/constants/app_constants.dart';
import '../core/constants/sensor_thresholds.dart';
import '../models/analytics_summary.dart';
import '../models/household.dart';
import '../models/leak_alert.dart';
import '../models/pipe_segment.dart';
import '../models/pipe_telemetry.dart';
import '../models/sensor_node.dart';
import '../models/threshold_config.dart';
import 'telemetry_service.dart';

class MockDataService {
  MockDataService._internal() {
    _seed();
    _ticker = Timer.periodic(const Duration(seconds: 4), (_) => _tick());
    _telemetrySubscription =
        TelemetryService.instance.watchLatest().listen(_applyTelemetry);
  }

  static final MockDataService instance = MockDataService._internal();

  late Timer _ticker;
  StreamSubscription<PipeTelemetry?>? _telemetrySubscription;

  static const List<String> _liveSensorIds = [
    'flow-1',
    'pressure-1',
    'vibration-a',
    'vibration-b',
  ];

  final List<Household> _households = [];
  final Map<String, SensorNode> _sensorNodes = {};
  final Map<String, List<double>> _sensorHistory = {};
  final Map<String, PipeSegment> _pipeSegments = {};
  final List<LeakAlert> _alerts = [];
  final Map<String, ThresholdConfig> _thresholds = {};

  final _segmentController =
      StreamController<Map<String, PipeSegment>>.broadcast();
  final _sensorController =
      StreamController<Map<String, SensorNode>>.broadcast();
  final _alertController = StreamController<List<LeakAlert>>.broadcast();

  static const String defaultHouseholdId = AppConstants.defaultHouseholdId;
  static const String defaultSegmentId = 'segment-1';

  void _seed() {
    _households.add(
      const Household(
        id: defaultHouseholdId,
        name: 'Green Peak Heights - Unit 12',
        address: 'Sta. Lucia Private Residences, Quezon City',
        ownerId: 'user-resident-1',
      ),
    );

    final now = DateTime.now();

    _sensorNodes['flow-1'] = SensorNode(
      id: 'flow-1',
      householdId: defaultHouseholdId,
      pipeSegmentId: defaultSegmentId,
      type: SensorNode.typeFlow,
      label: 'Main Line Flow',
      lastValue: 0.0,
      unit: 'L/min',
      lastUpdated: now,
      isOnline: false,
    );
    _sensorNodes['pressure-1'] = SensorNode(
      id: 'pressure-1',
      householdId: defaultHouseholdId,
      pipeSegmentId: defaultSegmentId,
      type: SensorNode.typePressure,
      label: 'Main Line Pressure',
      lastValue: 0.0,
      unit: 'PSI',
      lastUpdated: now,
      isOnline: false,
    );
    _sensorNodes['vibration-a'] = SensorNode(
      id: 'vibration-a',
      householdId: defaultHouseholdId,
      pipeSegmentId: defaultSegmentId,
      type: SensorNode.typeVibration,
      position: 'a',
      label: 'Vibration Sensor A',
      lastValue: 0.0,
      unit: SensorThresholds.vibrationUnit,
      lastUpdated: now,
      isOnline: false,
    );
    _sensorNodes['vibration-b'] = SensorNode(
      id: 'vibration-b',
      householdId: defaultHouseholdId,
      pipeSegmentId: defaultSegmentId,
      type: SensorNode.typeVibration,
      position: 'b',
      label: 'Vibration Sensor B',
      lastValue: 0.0,
      unit: SensorThresholds.vibrationUnit,
      lastUpdated: now,
      isOnline: false,
    );

    for (final sensor in _sensorNodes.values) {
      _sensorHistory[sensor.id] = [sensor.lastValue];
    }

    _pipeSegments[defaultSegmentId] = PipeSegment(
      id: defaultSegmentId,
      householdId: defaultHouseholdId,
      flowSensorId: 'flow-1',
      pressureSensorId: 'pressure-1',
      vibrationSensorAId: 'vibration-a',
      vibrationSensorBId: 'vibration-b',
      updatedAt: now,
    );

    _thresholds[defaultHouseholdId] = ThresholdConfig.defaults(
      defaultHouseholdId,
    );

    _alerts.add(
      LeakAlert(
        id: 'alert-seed-1',
        pipeSegmentId: defaultSegmentId,
        segmentLabel: 'Main Line (Sensor A - Sensor B)',
        severity: SensorThresholds.statusSuspect,
        triggeredAt: now.subtract(const Duration(days: 2, hours: 3)),
        status: LeakAlert.statusResolved,
        resolvedAt: now.subtract(const Duration(days: 2, hours: 2)),
        explanation:
            'Vibration on Sensor A briefly exceeded the suspect threshold during quiescent hours.',
        suggestedAction:
            'Inspected pipe joint near the main valve; no visible damage found.',
        createdBy: 'system',
        resolvedBy: 'user-admin-1',
      ),
    );
  }

  PipeTelemetry? _telemetry;

  void _applyTelemetry(PipeTelemetry? telemetry) {
    _telemetry = telemetry;
    _refreshLiveSensors();
    _sensorController.add(Map.unmodifiable(_sensorNodes));
  }

  /// Copies the latest telemetry onto the hardware-backed sensors.
  ///
  /// Also runs on every [_tick]: a stopped ESP32 emits no further events, so
  /// only a periodic re-check can flip its nodes to offline.
  void _refreshLiveSensors() {
    final telemetry = _telemetry;

    if (telemetry == null) {
      for (final id in _liveSensorIds) {
        _sensorNodes[id] = _sensorNodes[id]!.copyWith(isOnline: false);
      }
      return;
    }

    final isFresh = !telemetry.isStale;
    final readingTime = telemetry.recordedAt ?? DateTime.now();

    _sensorNodes['flow-1'] = _sensorNodes['flow-1']!.copyWith(
      lastValue: telemetry.flowInLpm,
      lastUpdated: readingTime,
      isOnline: isFresh,
    );
    final pressure = _sensorNodes['pressure-1']!;
    _sensorNodes['pressure-1'] = pressure.copyWith(
      lastValue: telemetry.pressurePsi ?? pressure.lastValue,
      lastUpdated: readingTime,
      isOnline: isFresh && telemetry.pressurePsi != null,
    );
    _sensorNodes['vibration-a'] = _sensorNodes['vibration-a']!.copyWith(
      lastValue: telemetry.vibrationA.vibrationMagnitude,
      lastUpdated: readingTime,
      isOnline: isFresh && telemetry.vibrationA.connected,
    );
    _sensorNodes['vibration-b'] = _sensorNodes['vibration-b']!.copyWith(
      lastValue: telemetry.vibrationB.vibrationMagnitude,
      lastUpdated: readingTime,
      isOnline: isFresh && telemetry.vibrationB.connected,
    );
  }

  void _tick() {
    final segment = _pipeSegments[defaultSegmentId]!;

    final now = DateTime.now();

    _refreshLiveSensors();

    for (final sensor in _sensorNodes.values) {
      _recordHistory(sensor);
    }

    _pipeSegments[defaultSegmentId] = segment.copyWith(updatedAt: now);

    _sensorController.add(Map.unmodifiable(_sensorNodes));
    _segmentController.add(Map.unmodifiable(_pipeSegments));
  }

  static const int _maxHistoryPoints = 20;

  void _recordHistory(SensorNode sensor) {
    final history = _sensorHistory.putIfAbsent(sensor.id, () => []);
    history.add(sensor.lastValue);
    if (history.length > _maxHistoryPoints) {
      history.removeAt(0);
    }
  }

  List<Household> get households => List.unmodifiable(_households);

  Household? getHousehold(String id) =>
      _households.where((h) => h.id == id).firstOrNull;

  Stream<List<SensorNode>> watchSensorNodes(String householdId) async* {
    yield currentSensorNodes(householdId);
    yield* _sensorController.stream.map(
      (map) => map.values.where((n) => n.householdId == householdId).toList(),
    );
  }

  List<SensorNode> currentSensorNodes(String householdId) {
    return _sensorNodes.values
        .where((n) => n.householdId == householdId)
        .toList();
  }

  /// Recent readings for [sensorId], oldest first, for sparkline trends.
  List<double> sensorHistory(String sensorId) {
    return List.unmodifiable(_sensorHistory[sensorId] ?? const []);
  }

  Stream<PipeSegment?> watchPipeSegment(String segmentId) async* {
    yield currentSegment(segmentId);
    yield* _segmentController.stream.map((map) => map[segmentId]);
  }

  PipeSegment? currentSegment(String segmentId) => _pipeSegments[segmentId];

  List<PipeSegment> segmentsForHousehold(String householdId) {
    return _pipeSegments.values
        .where((s) => s.householdId == householdId)
        .toList();
  }

  List<LeakAlert> _filterAndSortAlerts(List<LeakAlert> alerts, String? status) {
    var filtered = alerts;
    if (status != null) {
      filtered = filtered.where((a) => a.status == status).toList();
    }
    filtered.sort((a, b) => b.triggeredAt.compareTo(a.triggeredAt));
    return filtered;
  }

  /// Emits the current snapshot immediately on subscribe, then live updates.
  ///
  /// A plain `_alertController.stream.map(...)` would miss its first event:
  /// broadcast controllers don't replay to late subscribers, and any `.add()`
  /// called before the caller attaches a listener is simply dropped.
  Stream<List<LeakAlert>> watchAlerts({String? status}) async* {
    yield _filterAndSortAlerts(_alerts, status);
    yield* _alertController.stream.map(
      (alerts) => _filterAndSortAlerts(alerts, status),
    );
  }


  Future<void> resolveAlert(String alertId, {String? resolvedBy}) async {
    final index = _alerts.indexWhere((a) => a.id == alertId);
    if (index == -1) return;

    _alerts[index] = _alerts[index].copyWith(
      status: LeakAlert.statusResolved,
      resolvedAt: DateTime.now(),
      resolvedBy: resolvedBy,
    );
    _alertController.add(List.unmodifiable(_alerts));
  }

  /// Simulates a leak event for demoing the alert flow end-to-end without a
  /// real backend — surfaced as a debug action on the admin diagnostics
  /// screen. Not part of the eventual production API.
  void simulateLeakEvent({required String severity}) {
    final now = DateTime.now();
    final segment = _pipeSegments[defaultSegmentId]!;

    _pipeSegments[defaultSegmentId] = segment.copyWith(
      currentStatus: severity,
      updatedAt: now,
    );
    _segmentController.add(Map.unmodifiable(_pipeSegments));

    final isLeak = severity == SensorThresholds.statusLeakDetected;
    _alerts.add(
      LeakAlert(
        id: 'alert-${now.microsecondsSinceEpoch}',
        pipeSegmentId: defaultSegmentId,
        segmentLabel: 'Main Line (Sensor A - Sensor B)',
        severity: severity,
        triggeredAt: now,
        status: LeakAlert.statusActive,
        // No TDOA lag: a demo alert has no paired recording to measure one
        // from, and a made-up value would read as a real measurement.
        explanation: isLeak
            ? 'Flow, pressure, and vibration readings crossed leak thresholds simultaneously.'
            : 'Vibration readings on Sensor A are trending above the suspect threshold.',
        suggestedAction: isLeak
            ? 'Shut off the main valve and inspect the pipe segment between Sensor A and Sensor B immediately.'
            : 'Monitor the segment closely; inspect if the condition persists.',
        createdBy: 'system',
      ),
    );
    _alertController.add(List.unmodifiable(_alerts));
  }

  Future<void> restoreToNormal() async {
    final now = DateTime.now();
    final segment = _pipeSegments[defaultSegmentId]!;
    _pipeSegments[defaultSegmentId] = segment.copyWith(
      currentStatus: SensorThresholds.statusNormal,
      updatedAt: now,
    );
    _segmentController.add(Map.unmodifiable(_pipeSegments));

    for (final alert in _alerts.where((a) => a.isActive)) {
      await resolveAlert(alert.id, resolvedBy: 'system');
    }
  }

  ThresholdConfig getThresholds(String householdId) {
    return _thresholds[householdId] ?? ThresholdConfig.defaults(householdId);
  }

  Future<void> updateThresholds(ThresholdConfig config) async {
    final error = config.validate();
    if (error != null) {
      throw StateError(error);
    }
    _thresholds[config.householdId] = config.copyWith(
      updatedAt: DateTime.now(),
    );
  }

  /// Historical admin analytics for the given reporting period, computed from
  /// the recorded [`_alerts`] and [`_sensorHistory`] rather than scaled mock
  /// values. Buckets are per-day (today) or weekly (30 days); the long trend
  /// line derives from the historical pressure samples kept by every tick.
  AnalyticsSummary getAnalyticsSummary(String period) {
    final now = DateTime.now();

    DateTime windowStart;
    Duration windowStep;
    int targetBucketCount;
    switch (period) {
      case 'Today':
        windowStart = now.subtract(const Duration(hours: 24));
        windowStep = const Duration(hours: 1);
        targetBucketCount = 6;
        break;
      case '7 Days':
        windowStart = now.subtract(const Duration(days: 7));
        windowStep = const Duration(days: 1);
        targetBucketCount = 7;
        break;
      case '30 Days':
        windowStart = now.subtract(const Duration(days: 30));
        windowStep = const Duration(days: 7);
        targetBucketCount = 10;
        break;
      default:
        // 'Custom' falls back to the full recorded history window.
        windowStart =
            DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
        windowStep = const Duration(days: 1);
        targetBucketCount = 7;
    }

    final msPerStep = windowStep.inMilliseconds;

    // --- Alert counts -------------------------------------------------------
    var totalIncidents = 0;
    var resolvedIncidents = 0;
    final incidentCounts = List<int>.filled(targetBucketCount, 0);

    for (final alert in _alerts) {
      final triggerMs =
          alert.triggeredAt.millisecondsSinceEpoch - windowStart.millisecondsSinceEpoch;
      if (triggerMs < 0) continue;
      final index = triggerMs ~/ msPerStep;
      if (index >= 0 && index < targetBucketCount) {
        incidentCounts[index]++;
      }
      totalIncidents++;
      if (alert.status == LeakAlert.statusResolved) resolvedIncidents++;
    }

    // Bucket order ascending (oldest → newest) for the chart.
    final leakIncidentCounts = incidentCounts.reversed
        .map<double>((v) => v.toDouble())
        .toList();

    // Trim to the most recent [targetBucketCount] buckets so short windows
    // don't leave the chart empty.
    while (leakIncidentCounts.length > targetBucketCount &&
        leakIncidentCounts.isNotEmpty) {
      leakIncidentCounts.removeLast();
    }

    // --- Pressure trend (historical samples) ------------------------------
    final pressureHistory = _sensorHistory['pressure-1'] ?? const [];
    final pressureCutoff = pressureHistory.length > 40
        ? pressureHistory.length - 40
        : 0;
    final averagePressureTrend = [
      for (var i = pressureCutoff; i < pressureHistory.length; i++)
        pressureHistory[i],
    ];

    final resolutionRate = totalIncidents == 0
        ? 0.0
        : resolvedIncidents / totalIncidents;

    return AnalyticsSummary(
      totalIncidents: totalIncidents,
      newIncidentsThisPeriod: totalIncidents - resolvedIncidents,
      resolvedIncidents: resolvedIncidents,
      resolutionRate: resolutionRate,
      leakIncidentCounts: leakIncidentCounts,
      averagePressureTrend: averagePressureTrend,
    );
  }

  void dispose() {
  _ticker.cancel();
  _telemetrySubscription?.cancel();
  _segmentController.close();
  _sensorController.close();
  _alertController.close();
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
