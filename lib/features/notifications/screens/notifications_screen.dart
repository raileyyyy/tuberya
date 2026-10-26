import 'package:flutter/material.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/helpers.dart';
import '../../../features/auth/auth_service.dart';
import '../../../models/app_notification.dart';
import '../../../models/user_settings.dart';
import '../../../routes/app_routes.dart';
import '../../../services/alert_service.dart';
import '../../../services/notification_service.dart';
import '../../../services/push_notification_service.dart';
import '../../../services/settings_service.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final _inbox = NotificationService.instance.watchInbox();
  late final _settings = SettingsService.instance.watchSettings();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final alertId = PushNotificationService.instance.pendingAlertId;
    PushNotificationService.instance.pendingAlertId = null;
    PushNotificationService.instance.pendingRecipientId = null;
    if (alertId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openAlert(alertId));
    }
  }

  Future<void> _togglePush(bool value) async {
    setState(() => _saving = true);
    try {
      if (value) {
        await PushNotificationService.instance.enable();
      } else {
        await PushNotificationService.instance.disable();
      }
      if (mounted) {
        DialogHelper.showSnackbarSuccess(
          context,
          value
              ? 'Push notifications enabled on this device.'
              : 'Push notifications disabled.',
        );
      }
    } catch (error) {
      if (mounted) {
        DialogHelper.showSnackbarError(
          context,
          error is StateError
              ? error.message.toString()
              : 'Could not update push notifications. Check your connection and device settings.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openAlert(String id, [AppNotification? notification]) async {
    try {
      final alert = await AlertService.instance.getAlert(id);
      if (notification != null) {
        await NotificationService.instance.markRead(notification);
      }
      if (!mounted) return;
      if (alert == null) {
        DialogHelper.showSnackbarError(
          context,
          'This alert is no longer available.',
        );
        return;
      }
      await Navigator.pushNamed(
        context,
        AppRoutes.alertDetail,
        arguments: alert,
      );
    } catch (_) {
      if (mounted) {
        DialogHelper.showSnackbarError(
          context,
          'Could not open this alert. Check your connection and try again.',
        );
      }
    }
  }

  Future<void> _markAll(List<AppNotification> inbox) async {
    setState(() => _saving = true);
    try {
      await NotificationService.instance.markAllRead(inbox);
    } catch (_) {
      if (mounted) {
        DialogHelper.showSnackbarError(
          context,
          'Could not mark notifications as read.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Notifications'),
      leading: BackButton(
        onPressed: () {
          if (Navigator.canPop(context)) {
            Navigator.pop(context);
          } else {
            Navigator.pushReplacementNamed(
              context,
              AuthService.instance.routeForRole(
                AuthService.instance.currentUser!.role,
              ),
            );
          }
        },
      ),
    ),
    body: Column(
      children: [
        StreamBuilder<UserSettings>(
          stream: _settings,
          initialData: SettingsService.instance.settings,
          builder: (context, snapshot) {
            final enabled =
                (snapshot.data ?? UserSettings.defaults).pushNotifications;
            return Column(
              children: [
                SwitchListTile(
                  title: const Text('Push notifications'),
                  subtitle: Text(
                    PushNotificationService.instance.supported
                        ? 'Allow future leak notifications outside the app.'
                        : 'Push is unavailable on this platform. Your inbox still works.',
                  ),
                  value: enabled,
                  onChanged:
                      _saving || !PushNotificationService.instance.supported
                      ? null
                      : _togglePush,
                ),
                if (enabled && PushNotificationService.instance.supported)
                  TextButton(
                    onPressed: _saving ? null : () => _togglePush(true),
                    child: const Text('Enable on this device'),
                  ),
              ],
            );
          },
        ),
        const Divider(height: 1),
        Expanded(
          child: StreamBuilder<List<AppNotification>>(
            stream: _inbox,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Notifications could not be loaded. Check your connection and try again.',
                    ),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final inbox = snapshot.data!;
              if (inbox.isEmpty) {
                return const Center(child: Text('No notifications yet.'));
              }
              return ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _saving || inbox.every((n) => n.isRead)
                          ? null
                          : () => _markAll(inbox),
                      child: const Text('Mark shown notifications as read'),
                    ),
                  ),
                  for (final notification in inbox)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          notification.isRead
                              ? Icons.notifications_none
                              : Icons.notifications_active,
                        ),
                        title: Text(
                          notification.title,
                          style: TextStyle(
                            fontWeight: notification.isRead
                                ? FontWeight.normal
                                : FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(
                          '${notification.body}\n${Helpers.formatDateTime(notification.createdAt)}',
                        ),
                        isThreeLine: true,
                        onTap: () =>
                            _openAlert(notification.alertId, notification),
                      ),
                    ),
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('Showing the latest 100 notifications.'),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}
