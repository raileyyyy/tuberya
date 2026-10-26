// Runs every simulated TDOA scenario through the processor and prints the
// outcome. SIMULATED DATA ONLY: the spacing and speed used here are
// illustrative values, not calibrated TuBerya hardware values.
//
//   dart run tool/tdoa_simulation.dart          # summary table
//   dart run tool/tdoa_simulation.dart --json sourceNearA
//                                               # example contract payload
import 'dart:convert';
import 'dart:io';

import 'package:tuberya/core/tdoa/tdoa.dart';

void main(List<String> args) {
  if (args.length == 2 && args.first == '--json') {
    final scenario = TdoaSimulationScenario.values
        .where((s) => s.name == args[1])
        .firstOrNull;
    if (scenario == null) {
      stderr.writeln(
        'Unknown scenario "${args[1]}". Choose one of: '
        '${TdoaSimulationScenario.values.map((s) => s.name).join(', ')}',
      );
      exitCode = 64;
      return;
    }
    final recording = TdoaSimulation.build(
      scenario,
      measuredAt: DateTime.now(),
    ).recording;
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert(
        recording.toContractJson(
          encoding: TdoaSampleEncoding.int16Base64,
          int16Scale: TdoaSimulationParameters.lsbMetersPerSecondSquared,
        ),
      ),
    );
    return;
  }

  const p = TdoaSimulationParameters();
  stdout
    ..writeln('TuBerya TDOA simulation — SIMULATED DATA, not measurements')
    ..writeln(
      'Illustrative parameters: spacing ${p.sensorSpacingMeters} m, '
      'speed ${p.propagationSpeedMetersPerSecond} m/s, '
      '${p.sampleRateHz} Hz, ${p.sampleCount} samples',
    )
    ..writeln('Delay convention: arrival at B − arrival at A')
    ..writeln('Thresholds: provisional (not hardware validated)')
    ..writeln();

  var unexpected = 0;
  for (final scenario in TdoaSimulationScenario.values) {
    final simulation = TdoaSimulation.build(scenario);
    final result = const TdoaProcessor().analyzeRecording(
      simulation.recording,
      simulation.calibration,
    );
    final asExpected = simulation.expectsValidResult
        ? result.isValid
        : result.hasRejection(simulation.expectedRejection!);
    if (!asExpected) unexpected++;

    stdout.writeln('${asExpected ? 'ok  ' : 'FAIL'} ${scenario.label}');
    final truth = simulation.trueSourceFromAMeters;
    if (truth != null) {
      stdout.writeln('       true source  ${_m(truth)} from A');
    }
    final score = result.correlationScore;
    if (score != null) {
      stdout.writeln('       correlation  ${score.toStringAsFixed(3)}');
    }
    if (result.isValid) {
      stdout
        ..writeln('       delay        ${_ms(result.delaySeconds!)}')
        ..writeln(
          '       estimate     ${_m(result.distanceFromAMeters!)} from A, '
          '${_m(result.distanceFromBMeters!)} from B',
        );
    } else {
      for (final reason in result.rejections) {
        stdout.writeln(
          '       rejected     ${reason.code.label}: '
          '${reason.message}',
        );
      }
    }
    stdout.writeln();
  }

  if (unexpected > 0) {
    stdout.writeln('$unexpected scenario(s) did not behave as designed.');
    exitCode = 1;
  } else {
    stdout.writeln('All scenarios behaved as designed.');
  }
}

String _ms(double seconds) =>
    '${(seconds * 1000).toStringAsFixed(2).padLeft(7)} ms';

String _m(double meters) => '${meters.toStringAsFixed(2)} m';
