import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/detection_config.dart';
import 'package:tuberya/core/detection/flow_interval.dart';
import 'package:tuberya/core/detection/household_time.dart';
import 'package:tuberya/core/detection/leak_classifier.dart';
import 'package:tuberya/models/detection_settings.dart';
import 'package:tuberya/models/pipe_telemetry.dart';

import '../support/frames.dart';

final _config = DetectionConfig.defaults('household-1');

/// Two frames exactly one minute apart, so interval averages equal the
/// cumulative-total deltas with no rounding.
Classification _classify({
  required double inlet,
  required double outlet,
  double? pressurePsi = 68.0,
  bool pressureAvailable = true,
  double? vibrationA = 0.2,
  double? vibrationB = 0.2,
  DateTime? at,
  DetectionConfig? config,
  bool includeOutlet = true,
  TelemetrySource source = TelemetrySource.live,
}) {
  final end = at ?? daytime;
  final start = end.subtract(const Duration(minutes: 1));
  PipeTelemetry frame(
    DateTime t,
    int uptime,
    double inTotal,
    double outTotal,
  ) => PipeTelemetry.fromSnapshotValue(
    firmwareFrame(
      at: t,
      uptimeMs: uptime,
      inletTotal: inTotal,
      outletTotal: outTotal,
      pressurePsi: pressurePsi,
      pressureAvailable: pressureAvailable,
      vibrationA: vibrationA,
      vibrationB: vibrationB,
      includeOutlet: includeOutlet,
    ),
  )!;
  final first = frame(start, 60000, 100, 100);
  final second = frame(end, 120000, 100 + inlet, 100 + outlet);
  final flow = FlowInterval.derive(
    first,
    second,
    maxInterval: const Duration(minutes: 2),
  );
  return LeakClassifier.classify(
    frame: second,
    flow: flow,
    config: config ?? _config,
    observedAt: second.recordedAt!,
    source: source,
  );
}

EvidenceStatus _flow(Classification c) =>
    c.finding(EvidenceModality.flowBalance).status;

void main() {
  group('flow balance formula T = max(a, r × max(Qin, Qout))', () {
    test('matched high inlet and outlet flow is normal consumption', () {
      final c = _classify(inlet: 16, outlet: 15.5);
      expect(c.level, MonitoringLevel.normal);
      expect(_flow(c), EvidenceStatus.absent);
      expect(
        c.finding(EvidenceModality.flowBalance).threshold,
        closeTo(1.6, 1e-9),
      );
      expect(c.readings.differenceLpm, closeTo(0.5, 1e-9));
    });

    test(
      'an imbalance equal to the absolute tolerance is within tolerance',
      () {
        expect(
          _flow(_classify(inlet: 3.0, outlet: 2.5)),
          EvidenceStatus.absent,
        );
        expect(
          _flow(_classify(inlet: 3.0, outlet: 2.4)),
          EvidenceStatus.present,
        );
      },
    );

    test(
      'an imbalance equal to the relative tolerance is within tolerance',
      () {
        // 10 % of 10 L/min = 1.0 L/min > a = 0.5 L/min.
        expect(_flow(_classify(inlet: 10, outlet: 9)), EvidenceStatus.absent);
        expect(
          _flow(_classify(inlet: 10, outlet: 8.875)),
          EvidenceStatus.present,
        );
      },
    );

    test('near-zero flow stays below the absolute low-flow guard', () {
      final c = _classify(inlet: 0.25, outlet: 0);
      expect(_flow(c), EvidenceStatus.absent);
      expect(c.level, MonitoringLevel.normal);
    });

    test(
      'valid zero flow on both sides is a measurement, not missing data',
      () {
        final c = _classify(inlet: 0, outlet: 0);
        expect(c.level, MonitoringLevel.normal);
        expect(c.readings.inletLpm, 0);
        expect(c.availability, DataAvailability.complete);
      },
    );

    test(
      'outlet greater than inlet is a diagnostic inconsistency, not a leak',
      () {
        final c = _classify(
          inlet: 3,
          outlet: 4.5,
          pressurePsi: 55,
          vibrationA: 1.2,
        );
        expect(_flow(c), EvidenceStatus.inconsistent);
        expect(c.level, isNot(MonitoringLevel.leakDetected));
        expect(c.diagnostics.join(), contains('Outlet exceeds inlet'));
        expect(
          c.readings.differenceLpm,
          closeTo(-1.5, 1e-9),
          reason: 'sign kept',
        );
      },
    );

    test(
      'outlet greater than inlet without corroboration is insufficient data',
      () {
        final c = _classify(inlet: 3, outlet: 4.5);
        expect(c.level, MonitoringLevel.insufficientData);
        expect(c.availability, DataAvailability.insufficient);
      },
    );

    test(
      'a zero outlet while the inlet flows warns about a disconnected sensor',
      () {
        final c = _classify(inlet: 3, outlet: 0);
        expect(_flow(c), EvidenceStatus.present);
        expect(c.diagnostics.join(), contains('disconnected outlet'));
      },
    );
  });

  group('conservative corroboration policy', () {
    test(
      'flow imbalance with pressure drop and vibration is Leak Detected',
      () {
        final c = _classify(
          inlet: 6,
          outlet: 4,
          pressurePsi: 55,
          vibrationA: 1.2,
        );
        expect(c.level, MonitoringLevel.leakDetected);
        expect(c.availability, DataAvailability.complete);
        expect(c.headline, contains('not an independently verified leak'));
      },
    );

    test('flow imbalance alone is Suspect', () {
      expect(_classify(inlet: 6, outlet: 4).level, MonitoringLevel.suspect);
    });

    test('flow imbalance with only one corroborating modality is Suspect', () {
      expect(
        _classify(inlet: 6, outlet: 4, pressurePsi: 55).level,
        MonitoringLevel.suspect,
      );
      expect(
        _classify(inlet: 6, outlet: 4, vibrationA: 1.2).level,
        MonitoringLevel.suspect,
      );
    });

    test('pressure drop and vibration without flow imbalance is Suspect', () {
      final c = _classify(
        inlet: 5,
        outlet: 5,
        pressurePsi: 55,
        vibrationB: 1.2,
      );
      expect(c.level, MonitoringLevel.suspect);
    });

    test('a single abnormal pressure or vibration reading stays Normal', () {
      final c = _classify(inlet: 5, outlet: 5, vibrationA: 1.5);
      expect(c.level, MonitoringLevel.normal);
      expect(c.headline, contains('not treated as a leak on its own'));
    });

    test(
      'missing outlet flow with corroboration is Suspect, otherwise insufficient',
      () {
        final corroborated = _classify(
          inlet: 6,
          outlet: 4,
          includeOutlet: false,
          pressurePsi: 55,
          vibrationA: 1.2,
        );
        expect(corroborated.level, MonitoringLevel.suspect);
        final bare = _classify(inlet: 6, outlet: 4, includeOutlet: false);
        expect(bare.level, MonitoringLevel.insufficientData);
        expect(
          bare.missingEvidence.join(),
          contains('Outlet cumulative total missing'),
        );
      },
    );

    test('an unavailable pressure sensor prevents Leak Detected', () {
      final c = _classify(
        inlet: 6,
        outlet: 4,
        pressureAvailable: false,
        vibrationA: 1.2,
      );
      expect(c.level, MonitoringLevel.suspect);
      expect(c.availability, DataAvailability.partial);
      expect(c.missingEvidence.join(), contains('Pressure'));
    });

    test('pressure at the transmitter floor is not leak evidence', () {
      final c = _classify(inlet: 6, outlet: 4, pressurePsi: 0, vibrationA: 1.2);
      expect(c.level, MonitoringLevel.suspect);
      expect(
        c.finding(EvidenceModality.pressureDrop).status,
        EvidenceStatus.unavailable,
      );
      expect(c.diagnostics.join(), contains('transmitter'));
    });

    test('the two vibration sensors are one modality', () {
      final c = _classify(
        inlet: 6,
        outlet: 4,
        pressurePsi: 55,
        vibrationA: null,
        vibrationB: 1.2,
      );
      expect(c.level, MonitoringLevel.leakDetected);
      expect(c.availability, DataAvailability.partial);
      expect(c.missingEvidence.join(), contains('Vibration Sensor A'));
    });

    test('no vibration sensor at all leaves vibration unavailable', () {
      final c = _classify(
        inlet: 6,
        outlet: 4,
        pressurePsi: 55,
        vibrationA: null,
        vibrationB: null,
      );
      expect(
        c.finding(EvidenceModality.vibration).status,
        EvidenceStatus.unavailable,
      );
      expect(c.level, MonitoringLevel.suspect);
    });
  });

  group('threshold boundaries', () {
    test('pressure drop equal to the evidence threshold counts', () {
      expect(
        _classify(
          inlet: 5,
          outlet: 5,
          pressurePsi: 60,
        ).finding(EvidenceModality.pressureDrop).status,
        EvidenceStatus.present,
      );
      expect(
        _classify(
          inlet: 5,
          outlet: 5,
          pressurePsi: 60.5,
        ).finding(EvidenceModality.pressureDrop).status,
        EvidenceStatus.absent,
      );
    });

    test('vibration equal to the evidence threshold counts', () {
      expect(
        _classify(
          inlet: 5,
          outlet: 5,
          vibrationA: 0.8,
        ).finding(EvidenceModality.vibration).status,
        EvidenceStatus.present,
      );
      expect(
        _classify(
          inlet: 5,
          outlet: 5,
          vibrationA: 0.79,
        ).finding(EvidenceModality.vibration).status,
        EvidenceStatus.absent,
      );
    });

    test('the pressure baseline is explicit and configurable', () {
      final config = _config.copyWith(
        thresholds: _config.thresholds.copyWith(pressureBaseline: 45),
      );
      final c = _classify(inlet: 5, outlet: 5, pressurePsi: 40, config: config);
      expect(c.readings.pressureDropPsi, 5);
      expect(
        c.finding(EvidenceModality.pressureDrop).status,
        EvidenceStatus.absent,
      );
    });
  });

  group('inactive hours and time zone', () {
    test('inactive hours increase sensitivity', () {
      final day = _classify(inlet: 3.0, outlet: 2.6);
      final night = _classify(inlet: 3.0, outlet: 2.6, at: nighttime);
      expect(_flow(day), EvidenceStatus.absent);
      expect(_flow(night), EvidenceStatus.present);
      expect(night.inactiveHours, isTrue);
      expect(night.thresholds.flowAbsoluteToleranceLpm, 0.25);
    });

    test('daytime leak detection stays active', () {
      final c = _classify(
        inlet: 6,
        outlet: 4,
        pressurePsi: 55,
        vibrationA: 1.2,
      );
      expect(c.inactiveHours, isFalse);
      expect(c.level, MonitoringLevel.leakDetected);
    });

    test('the inactive window crosses midnight in the household zone', () {
      final manila = HouseholdTimeZone.manila;
      DateTime local(int h, int m) =>
          DateTime.utc(2026, 10, 29, h, m).subtract(manila.utcOffset);
      expect(_config.isInactiveAt(local(21, 59)), isFalse);
      expect(_config.isInactiveAt(local(22, 0)), isTrue);
      expect(_config.isInactiveAt(local(0, 30)), isTrue);
      expect(_config.isInactiveAt(local(5, 59)), isTrue);
      expect(_config.isInactiveAt(local(6, 0)), isFalse);
    });

    test('the household zone, not the phone zone, decides the window', () {
      final utcHousehold = _config.copyWith(
        settings: DetectionSettings.defaults.copyWith(
          timeZone: const HouseholdTimeZone('UTC', Duration.zero),
        ),
      );
      // 23:00 in Manila is 15:00 UTC.
      expect(_config.isInactiveAt(nighttime), isTrue);
      expect(utcHousehold.isInactiveAt(nighttime), isFalse);
    });

    test('a disabled window never boosts sensitivity', () {
      final off = _config.copyWith(inactiveHoursEnabled: false);
      expect(
        _flow(_classify(inlet: 3.0, outlet: 2.6, at: nighttime, config: off)),
        EvidenceStatus.absent,
      );
    });
  });

  group('provenance', () {
    test('records algorithm and configuration versions and the source', () {
      final c = _classify(
        inlet: 5,
        outlet: 5,
        source: TelemetrySource.simulation,
      );
      expect(c.algorithmVersion, LeakClassifier.algorithmVersion);
      expect(c.configVersion, _config.version);
      expect(c.source, TelemetrySource.simulation);
    });

    test(
      'the configuration version is deterministic and changes with settings',
      () {
        expect(
          DetectionConfig.defaults('household-1').version,
          _config.version,
        );
        final changed = _config.copyWith(
          settings: DetectionSettings.defaults.copyWith(
            flowAbsoluteToleranceLpm: 0.6,
          ),
        );
        expect(changed.version, isNot(_config.version));
      },
    );

    test(
      'evaluated readings keep the firmware snapshot rates for traceability',
      () {
        final c = _classify(inlet: 5, outlet: 5);
        expect(c.readings.flowBasis, contains('cumulative pulse totals'));
        expect(c.readings.flowIntervalSeconds, 60);
      },
    );
  });
}
