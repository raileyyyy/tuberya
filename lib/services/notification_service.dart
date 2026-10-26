import 'package:cloud_firestore/cloud_firestore.dart';
import '../features/auth/auth_service.dart';
import '../models/app_notification.dart';

class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();
  CollectionReference<Map<String, dynamic>> _inbox(String uid) =>
      FirebaseFirestore.instance
          .collection('profiles')
          .doc(uid)
          .collection('notifications');

  Stream<List<AppNotification>> watchInbox() {
    final uid = AuthService.instance.currentUser?.id;
    if (uid == null) {
      return Stream.error(StateError('Sign in to see notifications.'));
    }
    try {
      return _inbox(uid)
          .orderBy('created_at', descending: true)
          .limit(100)
          .snapshots()
          .map(
            (snapshot) => [
              for (final doc in snapshot.docs)
                ?AppNotification.fromDocument(doc.id, doc.data()),
            ],
          );
    } catch (error) {
      return Stream.error(error);
    }
  }

  Future<void> markRead(AppNotification notification) async {
    final uid = AuthService.instance.currentUser?.id;
    if (uid == null) throw StateError('Sign in again.');
    if (!notification.isRead) {
      await _inbox(
        uid,
      ).doc(notification.id).update({'read_at': FieldValue.serverTimestamp()});
    }
  }

  Future<void> markAllRead(List<AppNotification> notifications) async {
    final uid = AuthService.instance.currentUser?.id;
    if (uid == null) throw StateError('Sign in again.');
    final batch = FirebaseFirestore.instance.batch();
    for (final notification
        in notifications.where((n) => !n.isRead).take(100)) {
      batch.update(_inbox(uid).doc(notification.id), {
        'read_at': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }
}
