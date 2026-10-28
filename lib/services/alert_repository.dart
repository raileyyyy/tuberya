import 'dart:async';

import '../core/detection/leak_classifier.dart';
import '../features/auth/auth_service.dart';
import '../models/app_notification.dart';
import '../models/leak_alert.dart';
import 'alert_service.dart';
import 'monitoring_service.dart';
import 'notification_service.dart';

/// Server alerts and device incidents in one list.
class AlertFeed {
  const AlertFeed({
    required this.alerts,
    this.serverUnavailable = false,
    this.serverLoading = false,
  });

  final List<LeakAlert> alerts;

  /// Firestore `alerts` could not be read; device incidents still show.
  final bool serverUnavailable;

  /// Firestore has not answered yet.
  final bool serverLoading;

  bool get isEmpty => alerts.isEmpty;
}

/// Combines a server stream and a device stream. Each record appears once
/// (keyed by origin and id); records are newest first.
Stream<AlertFeed> combineAlertFeed({
  required Stream<List<LeakAlert>> server,
  required Stream<List<LeakAlert>> device,
  String? status,
  bool includeSimulated = true,
}) {
  late final StreamController<AlertFeed> controller;
  StreamSubscription<List<LeakAlert>>? serverSub;
  StreamSubscription<List<LeakAlert>>? deviceSub;
  List<LeakAlert>? serverAlerts;
  var serverError = false;
  List<LeakAlert>? deviceAlerts;

  void emit() {
    if (deviceAlerts == null) return;
    final byKey = <String, LeakAlert>{};
    for (final alert in [...?serverAlerts, ...deviceAlerts!]) {
      if (status != null && alert.status != status) continue;
      if (!includeSimulated && alert.isSimulated) continue;
      byKey[alert.key] = alert;
    }
    final alerts = byKey.values.toList()
      ..sort((a, b) => b.triggeredAt.compareTo(a.triggeredAt));
    controller.add(
      AlertFeed(
        alerts: alerts,
        serverUnavailable: serverError,
        serverLoading: serverAlerts == null && !serverError,
      ),
    );
  }

  controller = StreamController<AlertFeed>(
    onListen: () {
      serverSub = server.listen(
        (alerts) {
          serverAlerts = alerts;
          serverError = false;
          emit();
        },
        onError: (Object _) {
          serverAlerts = const [];
          serverError = true;
          emit();
        },
      );
      deviceSub = device.listen(
        (alerts) {
          deviceAlerts = alerts;
          emit();
        },
        onError: (Object _) {
          deviceAlerts = const [];
          emit();
        },
      );
    },
    onCancel: () async {
      await serverSub?.cancel();
      await deviceSub?.cancel();
    },
  );
  return controller.stream;
}

/// The one place screens read and resolve alerts.
///
/// Server records come from Firestore `alerts` (written only by the
/// undeployed server function; clients cannot create them). Device records
/// are incidents this app classified, stored on this device for the
/// signed-in account and household. Simulated incidents are included only
/// while simulation mode is on, and are always labelled.
class AlertRepository {
  AlertRepository._();

  static final AlertRepository instance = AlertRepository._();

  Stream<AlertFeed> watch({String? householdId, String? status}) {
    return combineAlertFeed(
      server: AlertService.instance.watchAlerts(
        householdId: householdId,
        status: status,
      ),
      device: MonitoringService.instance.watchDeviceIncidents().map(
        (incidents) => householdId == null
            ? incidents
            : incidents.where((i) => i.householdId == householdId).toList(),
      ),
      status: status,
    );
  }

  /// The latest version of [alert] from wherever it is stored.
  Stream<LeakAlert?> watchOne(LeakAlert alert) => alert.isDeviceIncident
      ? MonitoringService.instance.watchDeviceIncident(alert)
      : AlertService.instance.watchAlert(alert.id);

  Future<LeakAlert?> find(String id, {bool device = false}) async {
    if (!device) return AlertService.instance.getAlert(id);
    final store = MonitoringService.instance.store;
    final scope = MonitoringService.instance.scope;
    if (store == null || scope == null) return null;
    return store.incident(scope.withSource(TelemetrySource.live), id) ??
        store.incident(scope.withSource(TelemetrySource.simulation), id);
  }

  /// Only approved administrators may resolve.
  Future<void> resolve(LeakAlert alert) async {
    final user = AuthService.instance.currentUser;
    if (user?.isApproved != true || user?.isAdmin != true) {
      throw const AlertException(
        'not-allowed',
        'Only an approved administrator can resolve an alert.',
      );
    }
    if (alert.isDeviceIncident) {
      try {
        await MonitoringService.instance.resolveIncident(alert);
      } on AuthException catch (error) {
        throw AlertException('not-allowed', error.message);
      }
      return;
    }
    await AlertService.instance.resolveAlert(alert.id, resolvedBy: user!.id);
  }
}

class InboxFeed {
  const InboxFeed({required this.entries, this.serverUnavailable = false});

  final List<AppNotification> entries;
  final bool serverUnavailable;
}

/// The server inbox (FCM-related entries written by the undeployed server)
/// and this device's incident entries, kept distinguishable.
class InboxRepository {
  InboxRepository._();

  static final InboxRepository instance = InboxRepository._();

  Stream<InboxFeed> watch() {
    late final StreamController<InboxFeed> controller;
    StreamSubscription<List<AppNotification>>? serverSub;
    StreamSubscription<List<AppNotification>>? deviceSub;
    List<AppNotification>? server;
    var serverError = false;
    List<AppNotification>? device;

    void emit() {
      if (device == null || (server == null && !serverError)) return;
      final byKey = <String, AppNotification>{
        for (final entry in [...?server, ...device!]) entry.key: entry,
      };
      controller.add(
        InboxFeed(
          entries: byKey.values.toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
          serverUnavailable: serverError,
        ),
      );
    }

    controller = StreamController<InboxFeed>(
      onListen: () {
        serverSub = NotificationService.instance.watchInbox().listen(
          (entries) {
            server = entries;
            serverError = false;
            emit();
          },
          onError: (Object _) {
            server = null;
            serverError = true;
            emit();
          },
        );
        deviceSub = MonitoringService.instance.watchDeviceInbox().listen((
          entries,
        ) {
          device = entries;
          emit();
        });
      },
      onCancel: () async {
        await serverSub?.cancel();
        await deviceSub?.cancel();
      },
    );
    return controller.stream;
  }

  Future<void> markRead(AppNotification entry) => entry.isDeviceEntry
      ? MonitoringService.instance.markDeviceNotificationRead(entry)
      : NotificationService.instance.markRead(entry);

  Future<void> markAllRead(List<AppNotification> entries) async {
    if (entries.any((e) => e.isDeviceEntry && !e.isRead)) {
      await MonitoringService.instance.markAllDeviceNotificationsRead();
    }
    final server = [
      for (final e in entries)
        if (!e.isDeviceEntry && !e.isRead) e,
    ];
    if (server.isNotEmpty) {
      await NotificationService.instance.markAllRead(server);
    }
  }
}
