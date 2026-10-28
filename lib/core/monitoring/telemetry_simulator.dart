/// Demonstration scenarios. Every generated frame is marked as simulated
/// and none represents a measurement.
enum SimulationScenario {
  normalUse,
  idle,
  sustainedLeak,
  flowImbalanceOnly,
  outletExceedsInlet,
  sensorDropout,
  transientMismatch,
}

extension SimulationScenarioLabel on SimulationScenario {
  String get label => switch (this) {
    SimulationScenario.normalUse => 'Normal household use (matched flow)',
    SimulationScenario.idle => 'Idle household (no flow)',
    SimulationScenario.sustainedLeak =>
      'Leak with flow, pressure and vibration evidence',
    SimulationScenario.flowImbalanceOnly =>
      'Flow imbalance without corroboration',
    SimulationScenario.outletExceedsInlet =>
      'Outlet reads higher than inlet (sensor fault)',
    SimulationScenario.sensorDropout => 'Outlet sensor and Sensor B missing',
    SimulationScenario.transientMismatch => 'Brief 10 s mismatch every minute',
  };

  static SimulationScenario parse(Object? value) =>
      SimulationScenario.values.firstWhere(
        (s) => s.name == value,
        orElse: () => SimulationScenario.normalUse,
      );
}

/// Generates frames in the exact shape `tuberya_final.ino` uploads, with
/// monotonic cumulative pulse totals and board uptime, so the app's interval
/// averaging, deduplication and classification run unchanged.
///
/// Values are illustrative assumptions, not calibration data. The flow rate
/// field imitates the firmware's ~20 ms pulse-count snapshot.
class TelemetrySimulator {
  TelemetrySimulator({
    this.scenario = SimulationScenario.normalUse,
    this.pressureBaselinePsi = 70.0,
    int seed = 20261029,
    int startUptimeMs = 60000,
  }) : _random = seed & 0x7fffffff,
       _uptimeMs = startUptimeMs;

  static const double pulsesPerLiter = 450.0;
  static const double _snapshotSeconds = 0.020;

  SimulationScenario scenario;
  double pressureBaselinePsi;

  int _random;
  int _uptimeMs;
  double _inletPulses = 0;
  double _outletPulses = 0;
  DateTime? _lastAt;
  Duration _elapsed = Duration.zero;

  /// The next frame at [at]. Time advances by the difference from the
  /// previous call (5 s for the first).
  Map<String, Object?> frameAt(DateTime at) {
    final previous = _lastAt;
    final step = previous == null || !at.isAfter(previous)
        ? const Duration(seconds: 5)
        : at.difference(previous);
    _lastAt = at;
    _elapsed += step;
    _uptimeMs += step.inMilliseconds;

    final (inlet, outlet) = _flows();
    final seconds = step.inMilliseconds / 1000;
    _inletPulses += inlet / 60 * pulsesPerLiter * seconds;
    _outletPulses += outlet / 60 * pulsesPerLiter * seconds;
    final inletTotal = _inletPulses.floorToDouble() / pulsesPerLiter;
    final outletTotal = _outletPulses.floorToDouble() / pulsesPerLiter;

    final leaking = scenario == SimulationScenario.sustainedLeak;
    final pressure = pressureBaselinePsi - (leaking ? 15.0 : 2.0) + _noise(0.3);
    final vibrationA = (leaking ? 1.2 : 0.25) + _noise(0.05);
    final vibrationB = (leaking ? 1.0 : 0.22) + _noise(0.05);
    final dropout = scenario == SimulationScenario.sensorDropout;

    return {
      'device': {
        'online': true,
        'uptime_ms': _uptimeMs,
        'wifi_connected': true,
      },
      'flow_in': {
        'flow_rate_lpm': _snapshotRate(inlet),
        'total_liters': _round3(inletTotal),
      },
      if (!dropout)
        'flow_out': {
          'flow_rate_lpm': _snapshotRate(outlet),
          'total_liters': _round3(outletTotal),
        },
      'pressure': {
        'available': true,
        'pressure_kpa': _round3(pressure / 0.1450377),
        'pressure_bar': _round3(pressure / 14.50377),
        'pressure_psi': _round3(pressure),
      },
      'vibration_a': _vibration(vibrationA),
      'vibration_b': dropout ? {'available': false} : _vibration(vibrationB),
      'sensor_health': {
        'pressure': true,
        'flow_in': true,
        'flow_out': true,
        'mpu6050_a': true,
        'mpu6050_b': !dropout,
      },
      'timestamp': at.millisecondsSinceEpoch,
      'simulation': {'scenario': scenario.name, 'not_a_measurement': true},
    };
  }

  (double, double) _flows() {
    switch (scenario) {
      case SimulationScenario.normalUse:
        final demand = 6.0 + _noise(0.3);
        return (demand, demand);
      case SimulationScenario.idle:
        return (0, 0);
      case SimulationScenario.sustainedLeak:
        return (6.0, 4.0);
      case SimulationScenario.flowImbalanceOnly:
        return (5.5, 4.0);
      case SimulationScenario.outletExceedsInlet:
        return (3.0, 4.5);
      case SimulationScenario.sensorDropout:
        return (5.0, 5.0);
      case SimulationScenario.transientMismatch:
        final second = _elapsed.inSeconds % 60;
        return second < 10 ? (6.0, 4.0) : (5.0, 5.0);
    }
  }

  Map<String, Object?> _vibration(double rms) => {
    'available': true,
    'ax_m_s2': _round3(_noise(0.2)),
    'ay_m_s2': _round3(_noise(0.2)),
    'az_m_s2': _round3(9.80665 + _noise(0.2)),
    'rms_m_s2': _round3(rms < 0 ? 0 : rms),
    'peak_m_s2': _round3((rms < 0 ? 0 : rms) * 2.5),
    'sample_count': 250,
  };

  /// One firmware-style 20 ms pulse count converted to L/min.
  double _snapshotRate(double lpm) {
    final expected = lpm / 60 * pulsesPerLiter * _snapshotSeconds;
    final whole = expected.floor();
    final pulses = whole + (_unit() < expected - whole ? 1 : 0);
    return _round3(pulses / pulsesPerLiter * 60 / _snapshotSeconds);
  }

  double _unit() {
    _random = (_random * 1103515245 + 12345) & 0x7fffffff;
    return _random / 0x7fffffff;
  }

  double _noise(double spread) => (_unit() * 2 - 1) * spread;

  static double _round3(double value) => (value * 1000).round() / 1000;
}
