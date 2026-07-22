import 'package:flutter/material.dart';
import '../../../core/theme/theme_colors.dart';
import '../../auth/auth_service.dart';

/// Combines the manuscript's Account, Privacy Settings, and Notifications
/// modules into a single settings screen.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _pushNotificationsEnabled = true;
  bool _shareDataWithAdmin = true;

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Account', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _InfoRow(label: 'Name', value: user?.name ?? '—'),
                    _InfoRow(label: 'Email', value: user?.email ?? '—'),
                    _InfoRow(label: 'Role', value: user?.isAdmin == true ? 'Admin' : 'Resident'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text('Notifications', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Card(
              child: SwitchListTile(
                title: const Text('Push Notifications'),
                subtitle: const Text('Get notified when a suspect condition or leak is detected.'),
                value: _pushNotificationsEnabled,
                onChanged: (value) => setState(() => _pushNotificationsEnabled = value),
              ),
            ),
            const SizedBox(height: 24),
            Text('Privacy', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Card(
              child: SwitchListTile(
                title: const Text('Share Data With Admin'),
                subtitle: const Text('Allow inspectors to view your sensor readings and alert history.'),
                value: _shareDataWithAdmin,
                onChanged: (value) => setState(() => _shareDataWithAdmin = value),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: ThemeColors.getTextSecondary(context))),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
