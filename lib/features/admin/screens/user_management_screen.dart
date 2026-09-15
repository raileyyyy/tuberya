import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../models/app_user.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/loading_indicator.dart';
import '../../auth/auth_service.dart';

class UserManagementScreen extends StatefulWidget {
  const UserManagementScreen({super.key});

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  final _authService = AuthService.instance;
  final _busy = <String>{};

  bool _isEditable(AppUser user) {
    if (user.role != AppConstants.roleResident) return false;
    if (user.id == _authService.currentUser?.id) return false;
    return true;
  }

  Future<void> _edit(AppUser user) async {
    final result = await showDialog<_EditResult>(
      context: context,
      builder: (_) => _EditUserDialog(user: user),
    );
    if (result == null || !mounted) return;

    setState(() => _busy.add(user.id));
    try {
      await _authService.updateUserProfile(
        user,
        name: result.name,
        phone: result.phone,
        role: result.role,
      );
      if (!mounted) return;
      DialogHelper.showSnackbarSuccess(context, '${user.name} updated.');
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
    } finally {
      if (mounted) setState(() => _busy.remove(user.id));
    }
  }

  Future<void> _toggleDisabled(AppUser user) async {
    final willDisable = !user.isDisabled;
    final confirmed = await DialogHelper.showConfirmationDialog(
      context,
      title: willDisable ? 'Disable account?' : 'Re-enable account?',
      message: willDisable
          ? '${user.name} will be blocked from signing in. '
              'Their profile is kept and you can re-enable it later.'
          : '${user.name} will be able to sign in again.',
      confirmText: willDisable ? 'Disable' : 'Enable',
      isDangerous: willDisable,
    );
    if (!confirmed) return;

    setState(() => _busy.add(user.id));
    try {
      await _authService.setUserDisabled(user, disabled: willDisable);
      if (!mounted) return;
      DialogHelper.showSnackbarSuccess(
        context,
        willDisable
            ? '${user.name} disabled.'
            : '${user.name} re-enabled.',
      );
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
    } finally {
      if (mounted) setState(() => _busy.remove(user.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kAppHeaderContentHeight - kAppCardOverlap;

    return Scaffold(
      body: SizedBox.expand(
        child: Stack(
          children: [
            AppHeaderBanner(
              leading: AppHeaderBackButton(
                onPressed: () => Navigator.pop(context),
              ),
              title: 'Manage Accounts',
              subtitle: 'View, edit, or disable resident accounts',
            ),
            Positioned(
              top: cardTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: AppContentCard(
                child: StreamBuilder<List<AppUser>>(
                  stream: _authService.watchAllProfiles(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const EmptyState(
                        icon: Icons.lock_outline,
                        message:
                            'Could not load accounts. Only an approved '
                            'admin can view this list.',
                      );
                    }
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const LoadingIndicator();
                    }

                    final users = snapshot.data ?? const <AppUser>[];
                    if (users.isEmpty) {
                      return const EmptyState(
                        icon: Icons.people_outline,
                        message: 'No accounts found.',
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppSectionHeader(
                          title: 'All Accounts',
                          subtitle: '${users.length} total',
                        ),
                        const SizedBox(height: 16),
                        for (final user in users)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _UserRowCard(
                              user: user,
                              isEditable: _isEditable(user),
                              isBusy: _busy.contains(user.id),
                              onEdit: () => _edit(user),
                              onToggleDisabled: () => _toggleDisabled(user),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UserRowCard extends StatelessWidget {
  final AppUser user;
  final bool isEditable;
  final bool isBusy;
  final VoidCallback onEdit;
  final VoidCallback onToggleDisabled;

  const _UserRowCard({
    required this.user,
    required this.isEditable,
    required this.isBusy,
    required this.onEdit,
    required this.onToggleDisabled,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ThemeColors.getBorderColor(context)),
        color: ThemeColors.getCardBackground(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  user.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              _StatusBadge(status: user.status),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            user.displayIdentifier,
            style: TextStyle(
              fontSize: 13,
              color: ThemeColors.getTextSecondary(context),
            ),
          ),
          if (user.phone != null && user.email != null) ...[
            const SizedBox(height: 2),
            Text(
              user.phone!,
              style: TextStyle(
                fontSize: 13,
                color: ThemeColors.getTextSecondary(context),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              _RoleBadge(role: user.role),
            ],
          ),
          const SizedBox(height: 14),
          if (isBusy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LoadingIndicator(),
            )
          else if (!isEditable)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                user.role == AppConstants.roleAdmin
                    ? 'Not editable — admin account'
                    : 'Not editable — this is your account',
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: ThemeColors.getTextSecondary(context),
                ),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onEdit,
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('Edit'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onToggleDisabled,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: user.isDisabled
                          ? ThemeColors.getPrimary(context)
                          : ThemeColors.getLeakDetected(context),
                      side: BorderSide(
                        color: user.isDisabled
                            ? ThemeColors.getPrimary(context)
                            : ThemeColors.getLeakDetected(context),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(user.isDisabled ? 'Enable' : 'Disable'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      AppConstants.statusApproved => 'Approved',
      AppConstants.statusPending => 'Pending',
      AppConstants.statusRejected => 'Rejected',
      AppConstants.statusDisabled => 'Disabled',
      _ => status,
    };

    final color = switch (status) {
      AppConstants.statusApproved => ThemeColors.getPrimary(context),
      AppConstants.statusPending => ThemeColors.getSuspect(context),
      AppConstants.statusRejected => ThemeColors.getLeakDetected(context),
      AppConstants.statusDisabled => ThemeColors.getTextSecondary(context),
      _ => ThemeColors.getTextSecondary(context),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: color.withValues(alpha: 0.12),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _RoleBadge extends StatelessWidget {
  final String role;

  const _RoleBadge({required this.role});

  @override
  Widget build(BuildContext context) {
    final isAdmin = role == AppConstants.roleAdmin;
    final color =
        isAdmin ? ThemeColors.getPrimaryDark(context) : ThemeColors.getTextSecondary(context);
    final label = isAdmin ? 'Admin' : 'Resident';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _EditResult {
  final String name;
  final String? phone;
  final String role;

  _EditResult({required this.name, required this.phone, required this.role});
}

class _EditUserDialog extends StatefulWidget {
  final AppUser user;

  const _EditUserDialog({required this.user});

  @override
  State<_EditUserDialog> createState() => _EditUserDialogState();
}

class _EditUserDialogState extends State<_EditUserDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late String _selectedRole;
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.user.name);
    _phoneController = TextEditingController(text: widget.user.phone ?? '');
    _selectedRole = widget.user.role;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final phone = _phoneController.text.trim();
    Navigator.pop(
      context,
      _EditResult(
        name: _nameController.text.trim(),
        phone: phone.isEmpty ? null : phone,
        role: _selectedRole,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit ${widget.user.name}'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Name',
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Name is required.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phoneController,
              decoration: const InputDecoration(
                labelText: 'Phone',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _selectedRole,
              decoration: const InputDecoration(
                labelText: 'Role',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(
                  value: AppConstants.roleResident,
                  child: Text('Resident'),
                ),
                DropdownMenuItem(
                  value: AppConstants.roleAdmin,
                  child: Text('Admin'),
                ),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _selectedRole = value);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
