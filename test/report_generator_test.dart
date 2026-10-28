import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:tuberya/core/detection/detection_config.dart';
import 'package:tuberya/core/detection/flow_interval.dart';
import 'package:tuberya/core/detection/leak_classifier.dart';
import 'package:tuberya/core/utils/report_generator.dart';
import 'package:tuberya/models/incident_evidence.dart';
import 'package:tuberya/models/leak_alert.dart';
import 'package:tuberya/models/report_entry.dart';

import 'support/alert_fixture.dart';
import 'support/frames.dart';

LeakAlert _alert({
  required String id,
  required DateTime triggeredAt,
  String severity = 'leak_detected',
  String status = 'active',
  DateTime? resolvedAt,
  String? resolvedBy,
}) => LeakAlert.fromDocument(id, {
  ...alertRow(triggeredAt: triggeredAt, severity: severity, status: status),
  'resolved_at': resolvedAt,
  'resolved_by': resolvedBy,
})!;

ReportAssets _assets() {
  pw.Font font(String path) =>
      pw.Font.ttf(ByteData.sublistView(File(path).readAsBytesSync()));
  return (
    theme: pw.ThemeData.withFont(
      base: font('assets/fonts/Poppins-Regular.ttf'),
      bold: font('assets/fonts/Poppins-SemiBold.ttf'),
    ),
    logo: pw.MemoryImage(
      File('assets/branding/tuberya-mark.png').readAsBytesSync(),
    ),
  );
}

void main() {
  const names = {'admin-1': 'Maria Santos', 'resident-1': 'Juan Dela Cruz'};
  final detected = DateTime(2026, 10, 5, 2, 30);
  final resolvedAlert = _alert(
    id: 'resolved',
    triggeredAt: detected,
    status: 'resolved',
    resolvedAt: detected.add(const Duration(hours: 2, minutes: 5)),
    resolvedBy: 'admin-1',
  );
  final activeAlert = _alert(
    id: 'active',
    triggeredAt: DateTime(2026, 10, 20, 23, 59),
    severity: 'suspect',
  );
  final pastReport = ReportEntry(
    id: 'r1',
    type: ReportType.pipeRepair,
    pipeSubtype: PipeIssueSubtype.jointLeak,
    location: 'Main line - Test',
    description: 'Water pooling near the joint',
    submittedAt: DateTime(2026, 9, 16, 9),
    status: ReportEntry.statusResolved,
    reportedBy: 'resident-1',
    updatedAt: DateTime(2026, 9, 17, 9),
    updatedBy: 'admin-1',
  );
  final pendingReport = ReportEntry(
    id: 'r2',
    type: ReportType.leak,
    location: 'Sensor A',
    description: 'Possible leak',
    submittedAt: DateTime(2026, 10, 27, 8),
  );

  group('incident template', () {
    test('gives alerts and resident reports the same fields, in order', () {
      final items = ReportGenerator.items(
        alerts: [resolvedAlert, activeAlert],
        reports: [pastReport, pendingReport],
      );
      for (final item in items) {
        expect(
          item.fields.map((field) => field.label),
          ReportGenerator.fieldLabels,
        );
      }
    });

    test('shows the readings stored with an alert', () {
      final text = ReportGenerator.readingsText(resolvedAlert.readings);
      expect(text, contains('Inlet flow: 6.00 L/min'));
      expect(text, contains('Pressure: 68.00 PSI'));
      expect(text, contains('Sensor A: 1.20 m/s²'));
      expect(ReportGenerator.readingsText(null), 'Not recorded');
    });

    test('describes an alert\'s resolution, naming who resolved it', () {
      final text = ReportGenerator.resolutionText(resolvedAlert, names: names);
      expect(text, contains('By: Maria Santos'));
      expect(text, contains('Time to resolve: 2h 05m'));
      expect(
        ReportGenerator.resolutionText(activeAlert),
        'Unresolved — still active',
      );
    });

    test('describes a resident report and its resolution', () {
      final item = ReportGenerator.residentReportItem(pastReport, names: names);
      final fields = {for (final f in item.fields) f.label: f.value};

      expect(item.isSensorAlert, isFalse);
      expect(item.statusLabel, 'RESOLVED');
      expect(fields['Source'], 'Resident report, submitted by Juan Dela Cruz');
      expect(fields['Type'], 'Pipe Repair · Joint Leak');
      expect(fields['Location'], 'Main line - Test');
      expect(fields['Readings at detection'], startsWith('None'));
      expect(fields['Description'], 'Water pooling near the joint');
      expect(fields['Resolution'], contains('By: Maria Santos'));
      expect(fields['Resolution'], contains('Time to resolve: 1d 0h'));

      expect(
        ReportGenerator.residentResolutionText(pendingReport),
        'Pending — not yet acted on',
      );
    });
  });

  test('lists past and present incidents together, oldest first', () {
    final items = ReportGenerator.items(
      alerts: [activeAlert, resolvedAlert],
      reports: [pendingReport, pastReport],
    );
    expect(items.map((item) => item.detectedAt), [
      pastReport.submittedAt,
      resolvedAlert.triggeredAt,
      activeAlert.triggeredAt,
      pendingReport.submittedAt,
    ]);
  });

  test('takes the period and file name from the selected incidents', () {
    final all = ReportGenerator.items(
      alerts: [resolvedAlert],
      reports: [pastReport, pendingReport],
    );
    expect(ReportGenerator.periodLabel(all), 'Sep 16, 2026 – Oct 27, 2026');
    expect(
      ReportGenerator.fileName(all),
      'TuBerya-incident-report_2026-09-16_to_2026-10-27.pdf',
    );

    final one = ReportGenerator.items(alerts: [resolvedAlert]);
    expect(ReportGenerator.periodLabel(one), 'Oct 5, 2026');
    expect(
      ReportGenerator.fileName(one),
      'TuBerya-incident-report_2026-10-05.pdf',
    );
    expect(ReportGenerator.periodLabel(const []), 'No incidents selected');
  });

  test('summarizes the selected incidents', () {
    final summary = ReportGenerator.summarize(
      ReportGenerator.items(
        alerts: [resolvedAlert, activeAlert],
        reports: [pastReport, pendingReport],
      ),
    );
    expect(summary.total, 4);
    expect(summary.sensorAlerts, 2);
    expect(summary.residentReports, 2);
    expect(summary.resolved, 2);
    expect(summary.open, 2);
    // (2h 05m + 24h) / 2
    expect(
      summary.averageResolution,
      const Duration(hours: 13, minutes: 2, seconds: 30),
    );
    expect(ReportGenerator.summarize(const []).averageResolution, isNull);
  });

  test('formats durations', () {
    expect(
      ReportGenerator.formatDuration(const Duration(seconds: 20)),
      'under 1m',
    );
    expect(ReportGenerator.formatDuration(const Duration(minutes: 12)), '12m');
    expect(
      ReportGenerator.formatDuration(const Duration(days: 2, hours: 3)),
      '2d 3h',
    );
  });

  group('device-classified incidents', () {
    LeakAlert deviceIncident({bool simulated = false}) {
      final seq = FrameSequence();
      final first = seq.next(
        inlet: 6,
        outlet: 4,
        pressurePsi: 55,
        vibrationA: 1.2,
      );
      final second = seq.next(
        inlet: 6,
        outlet: 4,
        pressurePsi: 55,
        vibrationA: 1.2,
      );
      final config = DetectionConfig.defaults('household-1');
      final c = LeakClassifier.classify(
        frame: second,
        flow: FlowInterval.derive(
          first,
          second,
          maxInterval: config.continuityGap,
        ),
        config: config,
        observedAt: second.recordedAt!,
        source: simulated ? TelemetrySource.simulation : TelemetrySource.live,
      );
      return LeakAlert(
        id: 'dev-1',
        pipeSegmentId: 'segment-1',
        segmentLabel: 'Main Line (Sensor A - Sensor B)',
        severity: 'leak_detected',
        triggeredAt: c.observedAt,
        status: 'active',
        explanation: c.headline,
        suggestedAction: 'Inspect the segment.',
        readings: AlertReadings.fromEvaluated(c.readings),
        origin: AlertOrigin.device,
        source: c.source,
        evidence: IncidentEvidence.fromClassification(c),
        lastObservedAt: c.observedAt,
      );
    }

    test(
      'include flow difference, evidence, source and configuration version',
      () {
        final alert = deviceIncident();
        final fields = {
          for (final f in ReportGenerator.alertItem(alert).fields)
            f.label: f.value,
        };
        expect(
          fields.keys,
          ReportGenerator.fieldLabels,
          reason: 'template unchanged',
        );
        expect(
          fields['Readings at detection'],
          contains('Inlet flow: 6.00 L/min'),
        );
        expect(
          fields['Readings at detection'],
          contains('Outlet flow: 4.00 L/min'),
        );
        expect(
          fields['Readings at detection'],
          contains('Flow difference (inlet − outlet): +2.00 L/min'),
        );
        expect(
          fields['Readings at detection'],
          contains('cumulative pulse totals'),
        );
        expect(fields['Description'], contains('Flow imbalance'));
        expect(fields['Description'], contains('Pressure drop'));
        expect(fields['Description'], contains('Vibration elevated'));
        expect(fields['Source'], contains('classified by the TuBerya app'));
        expect(fields['Source'], contains(LeakClassifier.algorithmVersion));
        expect(fields['Source'], contains('cfg-'));
        expect(fields['Location'], contains('TDOA localization unavailable'));
      },
    );

    test('label simulated incidents everywhere', () {
      final item = ReportGenerator.alertItem(deviceIncident(simulated: true));
      expect(item.source, 'SIMULATED incident');
      expect(item.fields.first.value, startsWith('SIMULATED'));
    });

    test('keep resident reports distinct from classified incidents', () {
      final items = ReportGenerator.items(
        alerts: [deviceIncident()],
        reports: [pendingReport],
      );
      expect(items.where((i) => i.isSensorAlert), hasLength(1));
      expect(
        items.where((i) => !i.isSensorAlert).single.source,
        'Resident report',
      );
    });

    test('a PDF with a device incident builds', () async {
      final bytes = await ReportGenerator.buildIncidentReport(
        items: ReportGenerator.items(
          alerts: [deviceIncident(), deviceIncident(simulated: true)],
        ),
        preparedBy: 'Maria Santos',
        assets: _assets(),
      );
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });

  test(
    'builds a PDF with the bundled fonts, with and without incidents',
    () async {
      for (final items in [
        ReportGenerator.items(
          alerts: [resolvedAlert, activeAlert],
          reports: [pastReport, pendingReport],
          names: names,
        ),
        const <ReportItem>[],
      ]) {
        final bytes = await ReportGenerator.buildIncidentReport(
          items: items,
          preparedBy: 'Maria Santos',
          assets: _assets(),
        );
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      }
    },
  );
}
