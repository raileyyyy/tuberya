import 'package:cloud_firestore/cloud_firestore.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.alertId,
    required this.title,
    required this.body,
    required this.createdAt,
    this.readAt,
  });
  final String id, alertId, title, body;
  final DateTime createdAt;
  final DateTime? readAt;
  bool get isRead => readAt != null;

  static AppNotification? fromDocument(String id, Map<String, dynamic> row) {
    final createdAt = _date(row['created_at']);
    if (createdAt == null ||
        row['alert_id'] is! String ||
        row['title'] is! String ||
        row['body'] is! String) {
      return null;
    }
    return AppNotification(
      id: id,
      alertId: row['alert_id'] as String,
      title: row['title'] as String,
      body: row['body'] as String,
      createdAt: createdAt,
      readAt: _date(row['read_at']),
    );
  }

  static DateTime? _date(Object? value) => switch (value) {
    Timestamp t => t.toDate(),
    DateTime d => d,
    int ms => DateTime.fromMillisecondsSinceEpoch(ms),
    _ => null,
  };
}
