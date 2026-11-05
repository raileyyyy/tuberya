import 'package:flutter/material.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../models/user_settings.dart';
import '../../../services/settings_service.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/app_section_header.dart';

class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({super.key});
  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  late final _settings = SettingsService.instance.watchSettings();
  bool _saving = false;

  Future<void> _save(bool details) async {
    setState(() => _saving = true);
    try {
      await SettingsService.instance.setNotificationDetails(details);
    } catch (_) {
      if (mounted) {
        DialogHelper.showSnackbarError(
          context,
          'Could not save your privacy preference. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SizedBox.expand(
      child: AppPageLayout(
        header: AppHeaderBanner(
          leading: AppHeaderBackButton(
            onPressed: () => Navigator.maybePop(context),
          ),
          title: 'Privacy settings',
          subtitle: 'What notifications show and who can see your data',
        ),
        child: AppContentCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppSectionHeader(title: 'Notification privacy'),
              const SizedBox(height: 12),
              StreamBuilder<UserSettings>(
                stream: _settings,
                initialData: SettingsService.instance.settings,
                builder: (context, snapshot) => Card(
                  child: SwitchListTile(
                    title: const Text('Show details in push previews'),
                    subtitle: const Text(
                      'Include the affected pipe segment and suggested action in system notifications. Leave off to show only a generic message. Your device may display previews on its lock screen.',
                    ),
                    value: (snapshot.data ?? UserSettings.defaults)
                        .notificationDetails,
                    onChanged: _saving ? null : _save,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const AppSectionHeader(title: 'Your account and monitoring data'),
              const SizedBox(height: 12),
              const Text(
                'Your email and verified phone number identify your account. Only you can link a phone number through verification. Administrators manage registration approvals and account access.',
              ),
              const SizedBox(height: 12),
              const Text(
                'Approved residents can access alerts for their assigned household. Approved administrators manage system alerts and configuration. Your notification inbox and preferences belong to your account.',
              ),
              const SizedBox(height: 12),
              const Text(
                'Turning off push notifications stops future push delivery. Alerts and your in-app notification inbox remain available. Previously delivered notifications cannot be recalled.',
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
