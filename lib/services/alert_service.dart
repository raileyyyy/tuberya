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
/// The evaluateLeakAlerts Cloud Function (functions/, not deployed) would
/// create and escalate them; the app only reads them and lets an admin
/// resolve them. Screens use `AlertRepository`, which combines these server
/// records with incidents classified on this device.
class AlertService {
  AlertService._internal();

  static final AlertService instance = AlertService._internal();

  static const String collection = 'alerts';

  /// Upper bound on documents held by one alerts listener.
  static const int maxListened = 500;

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
    // A bounded listener. Ordering in the query would need a composite
    // index with the household filter, so rows are sorted in the app; only
    // the undeployed server function writes alerts, so the bound is far
    // above current volume.
    return query
        .limit(maxListened)
        .snapshots()
        .map(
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

  Future<LeakAlert?> getAlert(String alertId) async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection(collection)
          .doc(alertId)
          .get();
      final row = snapshot.data();
      return row == null ? null : LeakAlert.fromDocument(snapshot.id, row);
    } catch (_) {
      throw const AlertException('load-failed', 'Could not load this alert.');
    }
  }

  Stream<LeakAlert?> watchAlert(String alertId) {
    try {
      return FirebaseFirestore.instance
          .collection(collection)
          .doc(alertId)
          .snapshots()
          .map((snapshot) {
            final row = snapshot.data();
            return row == null
                ? null
                : LeakAlert.fromDocument(snapshot.id, row);
          });
    } catch (_) {
      return Stream.error(
        const AlertException('load-failed', 'Could not load this alert.'),
      );
    }
  }

  Future<void> resolveAlert(String alertId, {String? resolvedBy}) async {
    final user = AuthService.instance.currentUser;
    if (user?.isApproved != true || user?.isAdmin != true) {
      throw const AlertException(
        'not-allowed',
        'Only an approved administrator can resolve an alert.',
      );
    }
    try {
      final db = FirebaseFirestore.instance;
      final ref = db.collection(collection).doc(alertId);
      await db.runTransaction((tx) async {
        final snapshot = await tx.get(ref);
        if (!snapshot.exists) {
          throw const AlertException(
            'not-found',
            'This alert no longer exists.',
          );
        }
        if (snapshot.data()?['status'] == LeakAlert.statusResolved) return;
        tx.update(ref, {
          'status': LeakAlert.statusResolved,
          'resolved_at': FieldValue.serverTimestamp(),
          'resolved_by': user!.id,
        });
      });
    } on FirebaseException catch (error) {
      throw AlertException(
        'resolve-failed',
        error.message ?? 'Could not resolve this alert.',
      );
    }
  }
}
