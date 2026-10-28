import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../core/constants/monitoring_defaults.dart';
import '../core/constants/sensor_thresholds.dart';
import '../core/detection/detection_config.dart';
import '../core/detection/leak_classifier.dart';
import '../core/detection/measurement.dart';
import '../core/monitoring/frame_gate.dart';
import '../core/monitoring/incident_policy.dart';
import '../core/monitoring/monitoring_engine.dart';
import '../core/monitoring/telemetry_simulator.dart';
import '../features/auth/auth_service.dart';
import '../models/app_notification.dart';
import '../models/app_user.dart';
import '../models/incident_evidence.dart';
import '../models/leak_alert.dart';
import '../models/pipe_segment.dart';
import '../models/pipe_telemetry.dart';
import '../models/sensor_node.dart';
import 'config_service.dart';
import 'local_monitoring_store.dart';
import 'telemetry_service.dart';

/// An in-app notice for a device incident event. The UI chooses [detailBody]
/// or [genericBody] according to the user's notification-preview setting.
class LocalNotice {
  const LocalNotice({
    required this.title,
    required this.detailBody,
    required this.genericBody,
    required this.incidentId,
    required this.isSimulated,
  });

  final String title;
  final String detailBody;
  final String genericBody;
  final String incidentId;
  final bool isSimulated;
}

/// Owns live monitoring outside the widget tree: the telemetry subscription,
/// configuration, classification, sustained-condition tracking, device
/// incidents, the device inbox and hourly observation history.
///
/// It follows the signed-in account. Signing out or switching accounts
/// cancels every subscription and clears in-memory readings, so one
/// account's data never appears under another. Monitoring runs only while
/// the app runs; nothing here detects leaks while the app is closed.
class MonitoringService {
  MonitoringService({
    required Stream<PipeTelemetry?> Function() liveFrames,
    required Stream<DetectionConfig> Function(String householdId) configs,
    required Stream<AppUser?> Function() authChanges,
    required AppUser? Function() currentUser,
    required Future<SharedPreferences> Function() preferences,
    required DateTime Function() clock,
    bool Function()? emailVerificationPending,
    this.simulationInterval = const Duration(seconds: 5),
    this.refreshInterval = const Duration(seconds: 5),
  }) : _liveFrames = liveFrames,
       _configs = configs,
       _authChanges = authChanges,
       _currentUser = currentUser,
       _preferences = preferences,
       _clock = clock,
       _emailVerificationPending = emailVerificationPending ?? (() => false);

  static final MonitoringService instance = MonitoringService(
    liveFrames: TelemetryService.instance.watchFrames,
    configs: ConfigService.instance.watchDetectionConfig,
    authChanges: AuthService.instance.authStateChanges,
    currentUser: () => AuthService.instance.currentUser,
    preferences: SharedPreferences.getInstance,
    clock: TelemetryService.instance.serverNow,
    emailVerificationPending: () => AuthService.instance.needsEmailVerification,
  );

  final Stream<PipeTelemetry?> Function() _liveFrames;
  final Stream<DetectionConfig> Function(String householdId) _configs;
  final Stream<AppUser?> Function() _authChanges;
  final AppUser? Function() _currentUser;
  final Future<SharedPreferences> Function() _preferences;
  final DateTime Function() _clock;
  final bool Function() _emailVerificationPending;
  final Duration simulationInterval;
  final Duration refreshInterval;

  static const int _recentPoints = 20;

  LocalMonitoringStore? _store;
  StorageScope? _scope;
  AppUser? _user;
  MonitoringEngine? _engine;
  TelemetrySimulator? _simulator;
  SimulationScenario _scenario = SimulationScenario.normalUse;
  StreamSubscription<PipeTelemetry?>? _frames;
  StreamSubscription<DetectionConfig>? _configSubscription;
  StreamSubscription<AppUser?>? _auth;
  Timer? _refreshTimer;
  Timer? _simulationTimer;
  bool _started = false;
  bool _paused = false;
  HourlyObservation? _hour;
  Future<void> _queue = Future.value();
  final Map<String, List<double>> _recent = {};

  late MonitoringSnapshot _snapshot = _idleSnapshot();
  final _snapshots = StreamController<MonitoringSnapshot>.broadcast();
  final _scopes = StreamController<StorageScope?>.broadcast();
  final _notices = StreamController<LocalNotice>.broadcast();

  MonitoringSnapshot get current => _snapshot;
  StorageScope? get scope => _scope;
  LocalMonitoringStore? get store => _store;
  bool get simulationEnabled => _scope?.source == TelemetrySource.simulation;
  SimulationScenario get scenario => _scenario;
  bool get isPaused => _paused;

  Stream<MonitoringSnapshot> watch() async* {
    yield _snapshot;
    yield* _snapshots.stream;
  }

  Stream<StorageScope?> watchScope() async* {
    yield _scope;
    yield* _scopes.stream;
  }

  /// Device incident and inbox events, for in-app previews.
  Stream<LocalNotice> get notices => _notices.stream;

  PipeSegment get segment => MonitoringDefaults.segment(
    _scope?.householdId ?? AppConstants.defaultHouseholdId,
    _snapshot.latestSeenAt ?? _snapshot.evaluatedAt,
  ).copyWith(currentStatus: _segmentStatus());

  String _segmentStatus() => switch (_snapshot.display) {
    MonitoringDisplay.leakDetected => SensorThresholds.statusLeakDetected,
    MonitoringDisplay.suspect => SensorThresholds.statusSuspect,
    MonitoringDisplay.normal ||
    MonitoringDisplay.confirming => SensorThresholds.statusNormal,
    _ => 'unavailable',
  };

  /// Starts following the signed-in account. Safe to call more than once.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _store ??= LocalMonitoringStore(await _preferences());
    _auth = _authChanges().listen((user) => _enqueue(() => _adopt(user)));
    await _enqueue(() => _adopt(_currentUser()));
  }

  /// Turns the explicit simulation (demonstration) mode on or off for the
  /// signed-in account on this device.
  Future<void> setSimulationEnabled(bool enabled) => _enqueue(() async {
    final user = _user;
    final store = _store;
    if (user == null || store == null) return;
    await store.setSimulationEnabled(user.id, enabled);
    await _bind(user, force: true);
  });

  Future<void> setSimulationScenario(SimulationScenario scenario) =>
      _enqueue(() async {
        _scenario = scenario;
        _simulator?.scenario = scenario;
        final user = _user;
        if (user != null) {
          await _store?.setSimulationScenario(user.id, scenario.name);
        }
        _emit(_snapshot);
      });

  /// The app went to the background: stop listening. The streak ends, and
  /// the next frames after [resume] start a new one.
  void pause() {
    if (_paused || _scope == null) return;
    _paused = true;
    _enqueue(() async {
      await _stopSources();
      await _flushHour();
      _engine?.interrupt(
        _clock(),
        connection: MonitoringConnection.paused,
        detail: 'Monitoring pauses while the app is in the background.',
      );
      _emitEngine();
    });
  }

  void resume() {
    if (!_paused) return;
    _paused = false;
    _enqueue(() async {
      final scope = _scope;
      if (scope == null) return;
      _engine?.interrupt(
        _clock(),
        connection: MonitoringConnection.waiting,
        detail: 'Monitoring resumed; a new observation period started.',
      );
      _emitEngine();
      _startSources(scope);
    });
  }

  /// Device incidents for the signed-in account and household: live ones,
  /// plus simulated ones while simulation mode is on.
  Stream<List<LeakAlert>> watchDeviceIncidents() =>
      _watchScoped((store, scope) => store.watchIncidents(scope));

  Stream<List<AppNotification>> watchDeviceInbox() =>
      _watchScoped((store, scope) => store.watchInbox(scope));

  Stream<List<T>> _watchScoped<T>(
    Stream<List<T>> Function(LocalMonitoringStore, StorageScope) watch,
  ) {
    late final StreamController<List<T>> controller;
    StreamSubscription<StorageScope?>? scopes;
    final inner = <StreamSubscription<List<T>>>[];
    controller = StreamController<List<T>>(
      onListen: () {
        scopes = watchScope().listen((scope) {
          for (final s in inner) {
            s.cancel();
          }
          inner.clear();
          final store = _store;
          if (scope == null || store == null) {
            controller.add(const []);
            return;
          }
          final live = scope.withSource(TelemetrySource.live);
          final scoped = [
            live,
            if (scope.source == TelemetrySource.simulation) scope,
          ];
          final latest = <StorageScope, List<T>>{};
          for (final s in scoped) {
            inner.add(
              watch(store, s).listen((items) {
                latest[s] = items;
                if (latest.length == scoped.length) {
                  controller.add([for (final list in latest.values) ...list]);
                }
              }),
            );
          }
        });
      },
      onCancel: () async {
        await scopes?.cancel();
        for (final s in inner) {
          await s.cancel();
        }
      },
    );
    return controller.stream;
  }

  /// Resolves a device incident. Only an approved administrator may.
  /// Telemetry loss never resolves an incident.
  Future<void> resolveIncident(LeakAlert incident) => _enqueue(() async {
    final user = _user;
    final store = _store;
    if (user == null || !user.isAdmin || !user.isApproved) {
      throw const AuthException(
        'not-allowed',
        'Only an approved administrator can resolve an incident.',
      );
    }
    if (store == null || !incident.isDeviceIncident) return;
    final scope = _scopeFor(incident);
    if (scope == null) return;
    final current = store.incident(scope, incident.id);
    if (current == null || current.isResolved) return;
    await store.saveIncident(
      scope,
      current.copyWith(
        status: LeakAlert.statusResolved,
        resolvedAt: _clock(),
        resolvedBy: user.id,
      ),
      now: _clock(),
    );
  });

  Stream<LeakAlert?> watchDeviceIncident(LeakAlert incident) {
    final store = _store;
    final scope = _scopeFor(incident);
    if (store == null || scope == null) return Stream.value(null);
    return store
        .watchIncidents(scope)
        .map((all) => all.where((i) => i.id == incident.id).firstOrNull);
  }

  Future<void> markDeviceNotificationRead(AppNotification entry) async {
    final store = _store;
    final scope = _scope;
    if (store == null || scope == null || !entry.isDeviceEntry) return;
    final target = scope.withSource(
      entry.isSimulated ? TelemetrySource.simulation : TelemetrySource.live,
    );
    await store.markRead(target, entry.id, _clock());
  }

  Future<void> markAllDeviceNotificationsRead() async {
    final store = _store;
    final scope = _scope;
    if (store == null || scope == null) return;
    await store.markAllRead(scope.withSource(TelemetrySource.live), _clock());
    if (scope.source == TelemetrySource.simulation) {
      await store.markAllRead(scope, _clock());
    }
  }

  StorageScope? _scopeFor(LeakAlert incident) =>
      _scope?.withSource(incident.source);

  /// Hourly aggregates of accepted frames for analytics. Stored hours plus
  /// the hour in progress.
  List<HourlyObservation> hourlyObservations({TelemetrySource? source}) {
    final store = _store;
    final scope = _scope;
    if (store == null || scope == null) return const [];
    final target = scope.withSource(source ?? scope.source);
    final stored = store.hourly(target);
    final hour = _hour;
    if (hour != null && target == scope) {
      final copy = HourlyObservation(hour.hourStart)..merge(hour);
      final index = stored.indexWhere((b) => b.hourStart == hour.hourStart);
      if (index == -1) {
        stored.add(copy);
      } else {
        stored[index].merge(copy);
      }
    }
    return stored;
  }

  /// Recent accepted values for [sensorId], oldest first. Stale or rejected
  /// frames are never recorded.
  List<double> recentValues(String sensorId) =>
      List.unmodifiable(_recent[sensorId] ?? const []);

  List<SensorNode> sensorNodes() {
    final scope = _scope;
    final householdId = scope?.householdId ?? AppConstants.defaultHouseholdId;
    final snapshot = _snapshot;
    final frame = snapshot.latestFrame;
    final readings = snapshot.classification?.readings;
    final receiving = snapshot.connection == MonitoringConnection.receiving;
    final simulated = snapshot.isSimulated;
    final updated = snapshot.latestSeenAt ?? snapshot.evaluatedAt;

    SensorNode node({
      required String id,
      required String type,
      String? position,
      required String label,
      required double? value,
      required bool reporting,
      required String unit,
      String? detail,
    }) => SensorNode(
      id: id,
      householdId: householdId,
      pipeSegmentId: MonitoringDefaults.segmentId,
      type: type,
      position: position,
      label: label,
      lastValue: receiving && reporting ? value : null,
      unit: unit,
      lastUpdated: updated,
      isOnline: receiving && reporting,
      isSimulated: simulated,
      detail: detail,
    );

    String flowDetail(FlowChannelReading? channel) {
      if (frame == null || channel == null) return 'No frame received';
      if (!channel.totalLiters.isValid) {
        return 'Cumulative total ${channel.totalLiters.quality.label}';
      }
      return readings?.flowBasis ?? 'Waiting for a second frame';
    }

    return [
      node(
        id: MonitoringDefaults.inletFlowSensorId,
        type: SensorNode.typeFlow,
        position: SensorNode.positionInlet,
        label: 'Inlet flow (before segment)',
        value: readings?.inletLpm,
        reporting: frame?.inlet.totalLiters.isValid ?? false,
        unit: 'L/min',
        detail: flowDetail(frame?.inlet),
      ),
      node(
        id: MonitoringDefaults.outletFlowSensorId,
        type: SensorNode.typeFlow,
        position: SensorNode.positionOutlet,
        label: 'Outlet flow (after segment)',
        value: readings?.outletLpm,
        reporting: frame?.outlet.totalLiters.isValid ?? false,
        unit: 'L/min',
        detail: flowDetail(frame?.outlet),
      ),
      node(
        id: MonitoringDefaults.pressureSensorId,
        type: SensorNode.typePressure,
        label: 'Line pressure',
        value: frame?.pressure.evaluated.value,
        reporting: frame?.pressure.evaluated.isValid ?? false,
        unit: 'PSI',
        detail: frame == null
            ? null
            : frame.pressure.evaluated.isValid
            ? '0–5 V transmitter'
            : 'Reading ${frame.pressure.evaluated.quality.label}',
      ),
      node(
        id: MonitoringDefaults.vibrationSensorAId,
        type: SensorNode.typeVibration,
        position: 'a',
        label: 'Vibration Sensor A',
        value: frame?.vibrationA.rmsMeasurement.value,
        reporting: frame?.vibrationA.rmsMeasurement.isValid ?? false,
        unit: SensorThresholds.vibrationUnit,
        detail: 'Windowed RMS of |‖a‖ − g| over the upload interval',
      ),
      node(
        id: MonitoringDefaults.vibrationSensorBId,
        type: SensorNode.typeVibration,
        position: 'b',
        label: 'Vibration Sensor B',
        value: frame?.vibrationB.rmsMeasurement.value,
        reporting: frame?.vibrationB.rmsMeasurement.isValid ?? false,
        unit: SensorThresholds.vibrationUnit,
        detail: 'Windowed RMS of |‖a‖ − g| over the upload interval',
      ),
    ];
  }

  Stream<List<SensorNode>> watchSensorNodes() =>
      watch().map((_) => sensorNodes());

  // ── Lifecycle ──────────────────────────────────────────────────────────

  Future<void> _enqueue(Future<void> Function() task) {
    final next = _queue.then((_) => task());
    _queue = next.catchError((Object error, StackTrace stack) {
      debugPrint('MonitoringService: $error');
    });
    return next;
  }

  Future<void> _adopt(AppUser? user) async {
    final eligible =
        user != null && user.isApproved && !_emailVerificationPending();
    if (!eligible) {
      await _unbind();
      return;
    }
    await _bind(user);
  }

  Future<void> _bind(AppUser user, {bool force = false}) async {
    final store = _store;
    if (store == null) return;
    final source = store.simulationEnabled(user.id)
        ? TelemetrySource.simulation
        : TelemetrySource.live;
    final scope = StorageScope(
      accountId: user.id,
      householdId: user.householdId ?? AppConstants.defaultHouseholdId,
      source: source,
    );
    _user = user;
    if (!force && scope == _scope && _engine != null) return;
    await _unbind(keepUser: true);
    _user = user;
    _scope = scope;
    _scenario = SimulationScenarioLabel.parse(
      store.simulationScenario(user.id),
    );
    final now = _clock();
    final config = DetectionConfig.defaults(scope.householdId);
    _engine = MonitoringEngine(
      config: config,
      source: source,
      startedAt: now,
      armed: store.armed(scope, MonitoringDefaults.segmentId),
    );
    _scopes.add(scope);
    _configSubscription = _configs(scope.householdId).listen(
      (config) => _enqueue(() async {
        if (_scope != scope) return;
        _engine?.updateConfig(config, _clock());
        _simulator?.pressureBaselinePsi = config.thresholds.pressureBaseline;
        _emitEngine();
      }),
      onError: (Object error) => _enqueue(() async {
        if (_scope != scope) return;
        _engine?.setConnection(
          _engine!.snapshot.connection,
          now: _clock(),
          detail:
              'The saved configuration could not be loaded; provisional '
              'defaults are in use.',
        );
        _emitEngine();
      }),
    );
    _refreshTimer = Timer.periodic(refreshInterval, (_) {
      final engine = _engine;
      if (engine == null || _paused) return;
      _emit(engine.refresh(_clock()));
    });
    _emitEngine();
    if (!_paused) _startSources(scope);
  }

  void _startSources(StorageScope scope) {
    if (scope.source == TelemetrySource.live) {
      _frames = _liveFrames().listen(
        (frame) => _enqueue(() => _onFrame(scope, frame)),
        onError: (Object error) => _enqueue(() async {
          if (_scope != scope) return;
          _engine?.setConnection(
            MonitoringConnection.offline,
            now: _clock(),
            detail:
                'Live telemetry is unavailable: the sensor database '
                'could not be read.',
          );
          _emitEngine();
        }),
      );
    } else {
      final simulator = _simulator ??= TelemetrySimulator(
        scenario: _scenario,
        pressureBaselinePsi:
            _engine?.config.thresholds.pressureBaseline ?? 70.0,
      );
      void tick() {
        final frame = PipeTelemetry.fromSnapshotValue(
          simulator.frameAt(_clock()),
        );
        _enqueue(() => _onFrame(scope, frame));
      }

      tick();
      _simulationTimer = Timer.periodic(simulationInterval, (_) => tick());
    }
  }

  Future<void> _stopSources() async {
    await _frames?.cancel();
    _frames = null;
    _simulationTimer?.cancel();
    _simulationTimer = null;
  }

  Future<void> _unbind({bool keepUser = false}) async {
    await _stopSources();
    await _configSubscription?.cancel();
    _configSubscription = null;
    _refreshTimer?.cancel();
    _refreshTimer = null;
    await _flushHour();
    _engine = null;
    _simulator = null;
    _recent.clear();
    if (!keepUser) _user = null;
    if (_scope != null) {
      _scope = null;
      _scopes.add(null);
    }
    _emit(_idleSnapshot());
  }

  MonitoringSnapshot _idleSnapshot() => MonitoringSnapshot(
    source: TelemetrySource.live,
    connection: MonitoringConnection.idle,
    config: DetectionConfig.defaults(AppConstants.defaultHouseholdId),
    evaluatedAt: _clock(),
  );

  // ── Frame processing ───────────────────────────────────────────────────

  Future<void> _onFrame(StorageScope scope, PipeTelemetry? frame) async {
    final engine = _engine;
    final store = _store;
    if (_scope != scope || engine == null || store == null || _paused) return;
    final now = _clock();
    if (frame == null) {
      engine.setConnection(
        engine.snapshot.latestFrame == null
            ? MonitoringConnection.waiting
            : engine.snapshot.connection,
        now: now,
        detail: 'The telemetry node is empty or is not a sensor frame.',
      );
      _emitEngine();
      return;
    }
    final open = store.openIncident(scope, MonitoringDefaults.segmentId);
    final armedBefore = engine.armed;
    final result = engine.ingest(
      frame,
      now: now,
      openIncident: open == null
          ? null
          : OpenIncidentRef(
              id: open.id,
              isLeak: open.isLeakDetected,
              lastObservedAt: open.lastObservedAt ?? open.triggeredAt,
            ),
    );
    if (result.verdict == FrameVerdict.accepted) {
      final classification = result.classification!;
      await _recordObservation(scope, classification);
      await _apply(scope, store, result.decision, classification, open);
    }
    if (engine.armed != armedBefore) {
      await store.setArmed(scope, MonitoringDefaults.segmentId, engine.armed);
    }
    _emitEngine();
  }

  Future<void> _recordObservation(
    StorageScope scope,
    Classification classification,
  ) async {
    final r = classification.readings;
    void remember(String id, double? value) {
      if (value == null) return;
      final list = _recent.putIfAbsent(id, () => []);
      list.add(value);
      if (list.length > _recentPoints) list.removeAt(0);
    }

    remember(MonitoringDefaults.inletFlowSensorId, r.inletLpm);
    remember(MonitoringDefaults.outletFlowSensorId, r.outletLpm);
    remember(MonitoringDefaults.pressureSensorId, r.pressurePsi);
    remember(MonitoringDefaults.vibrationSensorAId, r.vibrationARmsMs2);
    remember(MonitoringDefaults.vibrationSensorBId, r.vibrationBRmsMs2);

    final at = r.observedAt;
    final hourStart = DateTime.fromMillisecondsSinceEpoch(
      at.millisecondsSinceEpoch - at.millisecondsSinceEpoch % 3600000,
    );
    final hour = _hour;
    if (hour != null && hour.hourStart != hourStart) await _flushHour();
    (_hour ??= HourlyObservation(hourStart)).add(r);
  }

  Future<void> _flushHour() async {
    final hour = _hour;
    final scope = _scope;
    _hour = null;
    if (hour == null || scope == null) return;
    await _store?.addHourly(scope, hour);
  }

  Future<void> _apply(
    StorageScope scope,
    LocalMonitoringStore store,
    IncidentDecision decision,
    Classification c,
    LeakAlert? open,
  ) async {
    final at = c.observedAt;
    final now = _clock();
    final simulated = scope.source == TelemetrySource.simulation;
    final evidence = IncidentEvidence.fromClassification(c);
    final readings = AlertReadings.fromEvaluated(c.readings);
    LeakAlert? incident;
    String? event;
    switch (decision.action) {
      case IncidentAction.none:
        return;
      case IncidentAction.create:
        incident = LeakAlert(
          id:
              'dev-${scope.source.wireValue}-${MonitoringDefaults.segmentId}-'
              '${at.millisecondsSinceEpoch}',
          pipeSegmentId: MonitoringDefaults.segmentId,
          segmentLabel: MonitoringDefaults.segmentLabel,
          severity: decision.isLeak
              ? SensorThresholds.statusLeakDetected
              : SensorThresholds.statusSuspect,
          triggeredAt: at,
          status: LeakAlert.statusActive,
          explanation: c.headline,
          suggestedAction: decision.isLeak
              ? MonitoringDefaults.suggestedActionLeak
              : MonitoringDefaults.suggestedActionSuspect,
          readings: readings,
          createdBy: 'app:${scope.accountId}',
          origin: AlertOrigin.device,
          source: scope.source,
          householdId: scope.householdId,
          lastObservedAt: at,
          evidence: evidence,
        );
        event = 'created';
      case IncidentAction.escalate:
        if (open == null) return;
        incident = open.copyWith(
          severity: SensorThresholds.statusLeakDetected,
          escalatedAt: at,
          lastObservedAt: at,
          explanation: c.headline,
          suggestedAction: MonitoringDefaults.suggestedActionLeak,
          readings: readings,
          evidence: evidence,
        );
        event = 'escalated';
      case IncidentAction.recur:
        if (open == null) return;
        incident = open.copyWith(
          lastObservedAt: at,
          recurrenceCount: open.recurrenceCount + 1,
        );
        event = 'recurred';
      case IncidentAction.touch:
        if (open == null) return;
        incident = open.copyWith(lastObservedAt: at);
    }
    await store.saveIncident(scope, incident, now: now);
    if (event == null) return;

    final prefix = simulated ? '[SIMULATION] ' : '';
    final level = incident.isLeakDetected
        ? 'Leak Detected'
        : 'Suspect condition';
    final title = switch (event) {
      'escalated' => '${prefix}Escalated to Leak Detected',
      'recurred' => '${prefix}Condition returned: $level',
      _ => '$prefix$level',
    };
    final d = c.readings.differenceLpm;
    final detail =
        '${incident.segmentLabel}. ${c.headline}'
        '${d == null ? '' : ' Inlet − outlet: ${d >= 0 ? '+' : '−'}${d.abs().toStringAsFixed(2)} L/min.'}';
    const generic =
        'A monitoring condition needs attention. Open TuBerya to review it.';
    final entryId =
        '${incident.id}:$event:${event == 'recurred' ? incident.recurrenceCount : 0}';
    final added = await store.addInboxEntry(
      scope,
      AppNotification(
        id: entryId,
        alertId: incident.id,
        title: title,
        body: detail,
        createdAt: at,
        origin: NotificationOrigin.device,
        isSimulated: simulated,
        event: event,
      ),
    );
    if (added && _scope == scope && !_notices.isClosed) {
      _notices.add(
        LocalNotice(
          title: title,
          detailBody: detail,
          genericBody: '$prefix$generic',
          incidentId: incident.id,
          isSimulated: simulated,
        ),
      );
    }
  }

  void _emitEngine() {
    final engine = _engine;
    if (engine != null) _emit(engine.snapshot);
  }

  void _emit(MonitoringSnapshot snapshot) {
    _snapshot = snapshot;
    if (!_snapshots.isClosed) _snapshots.add(snapshot);
  }

  @visibleForTesting
  Future<void> get idle => _queue;

  Future<void> dispose() async {
    await _auth?.cancel();
    await _enqueue(() => _unbind());
    await _snapshots.close();
    await _scopes.close();
    await _notices.close();
  }
}
