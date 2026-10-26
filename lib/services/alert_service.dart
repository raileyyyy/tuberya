import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/app_constants.dart';
import '../features/auth/auth_service.dart';
import '../models/leak_alert.dart';

class AlertException implements Exception {
  final String code;
  final String message;

  const AlertException(this.code, this.message);

  @override
  String toString() => 'AlertException($code): $message';
}

/// Leak alerts from Firestore `alerts`.
///
/// The evaluateLeakAlerts Cloud Function (functions/) creates and escalates
/// them from the ESP32's live readings; the app only reads them and lets an
/// admin resolve them.
class AlertService {
  AlertService._internal();

  static final AlertService instance = AlertService._internal();

  static const String collection = 'alerts';

  /// The signed-in user's household. Residents without one fall back to the
  /// default household, as ReportService does.
  String get currentHouseholdId =>
      AuthService.instance.currentUser?.householdId ??
      AppConstants.defaultHouseholdId;

  /// Alerts newest first. A null [householdId] means every household (admin
  /// views); a [status] keeps only alerts in that status.
  ///
  /// Filtering on one field and sorting in the app avoids needing a
  /// composite Firestore index.
  Stream<List<LeakAlert>> watchAlerts({String? householdId, String? status}) {
    final CollectionReference<Map<String, dynamic>> alerts;
    try {
      alerts = FirebaseFirestore.instance.collection(collection);
    } catch (error) {
      debugPrint('AlertService: unavailable — $error');
      return Stream.error(
        const AlertException('unavailable', 'Alerts are unavailable.'),
      );
    }

    final query = householdId == null
        ? alerts
        : alerts.where('household_id', isEqualTo: householdId);
    return query.snapshots().map(
      (snapshot) => fromDocuments([
        for (final doc in snapshot.docs) (doc.id, doc.data()),
      ], status: status),
    );
  }

  /// Parses, filters and sorts raw documents. Malformed rows are skipped.
  @visibleForTesting
  static List<LeakAlert> fromDocuments(
    Iterable<(String, Map<String, dynamic>)> documents, {
    String? status,
  }) {
    final alerts = [
      for (final (id, row) in documents) ?LeakAlert.fromDocument(id, row),
    ].where((alert) => status == null || alert.status == status).toList();
    alerts.sort((a, b) => b.triggeredAt.compareTo(a.triggeredAt));
    return alerts;
  }

  Future<void> resolveAlert(String alertId, {String? resolvedBy}) async {
    try {
      await FirebaseFirestore.instance
          .collection(collection)
          .doc(alertId)
          .update({
            'status': LeakAlert.statusResolved,
            'resolved_at': FieldValue.serverTimestamp(),
            'resolved_by': resolvedBy,
          });
    } on FirebaseException catch (error) {
      throw AlertException(
        'resolve-failed',
        error.message ?? 'Could not resolve this alert.',
      );
    }
  }
}
