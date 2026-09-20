import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/models/report_entry.dart';

Map<String, dynamic> _document() => <String, dynamic>{
      'type': 'pipe_repair',
      'pipe_subtype': 'joint_leak',
      'location': 'Main line - Sensor A',
      'description': 'Dripping at the joint since this morning.',
      'status': 'in_progress',
      'household_id': 'household-1',
      'reported_by': 'user-resident-1',
      'submitted_at': Timestamp.fromDate(DateTime(2026, 9, 14, 8, 30)),
    };

void main() {
  group('ReportEntry.fromDocument', () {
    test('reads a stored report', () {
      final report = ReportEntry.fromDocument('report-1', _document());

      expect(report.id, 'report-1');
      expect(report.type, ReportType.pipeRepair);
      expect(report.pipeSubtype, PipeIssueSubtype.jointLeak);
      expect(report.location, 'Main line - Sensor A');
      expect(report.status, ReportEntry.statusInProgress);
      expect(report.householdId, 'household-1');
      expect(report.reportedBy, 'user-resident-1');
      expect(report.submittedAt, DateTime(2026, 9, 14, 8, 30));
    });

    test('falls back to now while the server timestamp is still pending', () {
      final before = DateTime.now();
      final report = ReportEntry.fromDocument(
        'report-1',
        _document()..['submitted_at'] = null,
      );

      expect(
        report.submittedAt.isBefore(before.subtract(const Duration(seconds: 1))),
        isFalse,
      );
    });

    test('treats an unknown or missing type as a leak report', () {
      final report = ReportEntry.fromDocument(
        'report-1',
        _document()..['type'] = 'something-else',
      );

      expect(report.type, ReportType.leak);
      expect(
        ReportEntry.fromDocument('report-2', <String, dynamic>{}).type,
        ReportType.leak,
      );
    });

    test('defaults an empty document rather than throwing', () {
      final report = ReportEntry.fromDocument('report-1', <String, dynamic>{});

      expect(report.location, '');
      expect(report.description, '');
      expect(report.pipeSubtype, isNull);
      expect(report.status, ReportEntry.statusPending);
    });
  });

  group('ReportEntry.toDocument', () {
    test('round-trips through the stored shape', () {
      final report = ReportEntry.fromDocument('report-1', _document());
      final stored = report.toDocument();

      expect(stored['type'], 'pipe_repair');
      expect(stored['pipe_subtype'], 'joint_leak');
      expect(stored['status'], ReportEntry.statusInProgress);

      // The write-time fields are stamped by ReportService, not the model.
      expect(stored.containsKey('submitted_at'), isFalse);
      expect(stored.containsKey('reported_by'), isFalse);
    });

    test('omits the subtype for a leak report', () {
      final report = ReportEntry(
        id: '',
        type: ReportType.leak,
        location: 'Kitchen',
        description: 'Pooling water under the sink.',
        submittedAt: DateTime(2026, 9, 14),
      );

      expect(report.toDocument()['type'], 'leak');
      expect(report.toDocument()['pipe_subtype'], isNull);
    });
  });
}
