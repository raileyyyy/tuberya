import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';

/// The document the evaluateLeakAlerts Cloud Function writes. Its own test
/// (functions/test/unit/alert_document.test.ts) checks it produces exactly
/// this, so the two sides cannot drift apart unnoticed.
Map<String, dynamic> functionAlertFixture() =>
    jsonDecode(
          File(
            'functions/test/fixtures/alert_document.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

/// The fixture with a Firestore trigger time and the given overrides.
Map<String, dynamic> alertRow({
  Object? triggeredAt,
  String severity = 'suspect',
  String status = 'active',
}) => {
  ...functionAlertFixture(),
  'triggered_at': triggeredAt ?? Timestamp.fromDate(DateTime(2026, 10, 23, 2)),
  'severity': severity,
  'status': status,
};
