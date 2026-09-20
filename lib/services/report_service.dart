import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/app_constants.dart';
import '../features/auth/auth_service.dart';
import '../models/report_entry.dart';

class ReportException implements Exception {
  final String code;
  final String message;

  const ReportException(this.code, this.message);

  @override
  String toString() => 'ReportException($code): $message';
}

class ReportService {
  ReportService._internal();

  static final ReportService instance = ReportService._internal();

  factory ReportService() => instance;

  CollectionReference<Map<String, dynamic>> get _reports =>
      FirebaseFirestore.instance.collection('reports');

  Stream<List<ReportEntry>> watchReports() {
    return _reports.snapshots().map(_toSortedEntries);
  }

  Stream<List<ReportEntry>> watchMyReports() {
    final userId = AuthService.instance.currentUser?.id;
    if (userId == null) {
      return Stream.value(const <ReportEntry>[]);
    }

    return _reports
        .where('reported_by', isEqualTo: userId)
        .snapshots()
        .map(_toSortedEntries);
  }

  Stream<ReportEntry?> watchReport(String reportId) {
    return _reports.doc(reportId).snapshots().map((snapshot) {
      final row = snapshot.data();
      return row == null ? null : ReportEntry.fromDocument(snapshot.id, row);
    });
  }

  Future<void> submitReport(ReportEntry report) async {
    final user = AuthService.instance.currentUser;
    if (user == null) {
      throw const ReportException(
          'no-session', 'Your session expired. Please sign in again.');
    }

    try {
      await _reports.add({
        ...report.toDocument(),
        'household_id': user.householdId ?? AppConstants.defaultHouseholdId,
        'reported_by': user.id,
        'submitted_at': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      throw ReportException(
          'submit-failed', error.message ?? 'Could not send this report.');
    }
  }

  Future<void> updateReportStatus(String reportId, String status) async {
    try {
      await _reports.doc(reportId).update({
        'status': status,
        'updated_at': FieldValue.serverTimestamp(),
        'updated_by': AuthService.instance.currentUser?.id,
      });
    } on FirebaseException catch (error) {
      throw ReportException(
          'update-failed', error.message ?? 'Could not update this report.');
    }
  }

  List<ReportEntry> _toSortedEntries(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final reports = snapshot.docs
        .map((doc) => ReportEntry.fromDocument(doc.id, doc.data()))
        .toList();
    reports.sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
    return reports;
  }
}
