import 'package:flutter/material.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/helpers.dart';
import '../../../features/auth/auth_service.dart';
import '../../../models/app_notification.dart';
import '../../../models/user_settings.dart';
import '../../../routes/app_routes.dart';
import '../../../services/alert_repository.dart';
import '../../../services/background_monitor.dart';
import '../../../services/push_notification_service.dart';
import '../../../services/settings_service.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/empty_state.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final _inbox = InboxRepository.instance.watch();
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
      final background = BackgroundMonitor.instance;
      if (value && background.supported) {
        await background.enable();
        // Server push is optional: its backend is not deployed, so a failed
        // registration must not block the alerts this phone raises itself.
        try {
          await PushNotificationService.instance.enable();
        } catch (error) {
          debugPrint('Server push registration skipped: $error');
        }
      } else if (value) {
        await PushNotificationService.instance.enable();
      } else {
        if (background.supported) await background.disable();
        await PushNotificationService.instance.disable();
      }
      if (mounted) {
        DialogHelper.showSnackbarSuccess(
          context,
          value
              ? 'Leak alerts are on for this phone.'
              : 'Leak alerts are off for this phone.',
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
      final alert = await AlertRepository.instance.find(
        id,
        device: notification?.isDeviceEntry ?? false,
      );
      if (notification != null) {
        await InboxRepository.instance.markRead(notification);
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
      await InboxRepository.instance.markAllRead(inbox);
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

  void _back() {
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
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SizedBox.expand(
      child: AppPageLayout(
        header: AppHeaderBanner(
          leading: AppHeaderBackButton(onPressed: _back),
          title: 'Notifications',
          subtitle: 'Alerts sent to you and how they reach this device',
        ),
        child: AppContentCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StreamBuilder<UserSettings>(
                stream: _settings,
                initialData: SettingsService.instance.settings,
                builder: (context, snapshot) {
                  final enabled = (snapshot.data ?? UserSettings.defaults)
                      .pushNotifications;
                  final supported = PushNotificationService.instance.supported;
                  final onPhone = BackgroundMonitor.instance.supported;
                  return Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          title: Text(
                            onPhone
                                ? 'Leak alerts on this phone'
                                : 'Push notifications',
                          ),
                          subtitle: Text(
                            onPhone
                                ? 'Get a notification when this phone detects '
                                      'a suspected or confirmed leak, even with '
                                      'TuBerya in the background or swiped '
                                      'away. A "TuBerya is monitoring" '
                                      'notification stays while it watches.'
                                : supported
                                ? 'Get server alerts outside the app. Incidents '
                                      'detected on this device are listed below.'
                                : 'Push is unavailable on this platform. Your '
                                      'inbox below still works.',
                          ),
                          value: enabled,
                          onChanged: _saving || !supported ? null : _togglePush,
                        ),
                        if (enabled && supported)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                            child: TextButton(
                              onPressed: _saving
                                  ? null
                                  : () => _togglePush(true),
                              child: const Text('Also enable on this device'),
                            ),
                          ),
                        if (enabled && onPhone)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: Text(
                              "If alerts stop arriving, set TuBerya's battery "
                              'use to Unrestricted in your phone settings. '
                              'Alerts stop if the app is force-stopped.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 24),
              StreamBuilder<InboxFeed>(
                stream: _inbox,
                builder: (context, snapshot) {
                  final feed = snapshot.data;
                  final inbox = feed?.entries ?? const <AppNotification>[];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppSectionHeader(
                        title: 'Inbox',
                        trailing: inbox.isEmpty
                            ? null
                            : TextButton(
                                onPressed:
                                    _saving || inbox.every((n) => n.isRead)
                                    ? null
                                    : () => _markAll(inbox),
                                child: const Text('Mark these as read'),
                              ),
                      ),
                      const SizedBox(height: 12),
                      if (snapshot.hasError)
                        const EmptyState(
                          icon: Icons.cloud_off_outlined,
                          message:
                              'Notifications could not be loaded. Check your '
                              'connection and try again.',
                        )
                      else if (feed == null)
                        const EmptyState(
                          icon: Icons.hourglass_empty_rounded,
                          message: 'Loading notifications…',
                        )
                      else if (inbox.isEmpty)
                        EmptyState(
                          icon: Icons.notifications_none_rounded,
                          message: feed.serverUnavailable
                              ? 'No notifications on this device. Server '
                                    'notifications could not be loaded.'
                              : 'No notifications yet. Alerts for your '
                                    'household will appear here.',
                        )
                      else ...[
                        if (feed.serverUnavailable)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              'Server notifications could not be loaded; '
                              'showing entries from this device.',
                              style: Theme.of(context).textTheme.bodySmall,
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
                                '${notification.body}\n'
                                '${Helpers.formatDateTime(notification.createdAt)} · '
                                '${notification.isDeviceEntry ? 'Detected on this device' : 'From server'}',
                              ),
                              isThreeLine: true,
                              onTap: () => _openAlert(
                                notification.alertId,
                                notification,
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            'Showing the latest 100 server notifications and '
                            'the latest 100 entries recorded on this device. '
                            'Device entries are not synchronized to other '
                            'devices.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
