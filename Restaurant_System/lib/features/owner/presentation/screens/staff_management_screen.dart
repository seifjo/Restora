/// ISIS MARKET — Staff Management Screen (Owner)
///
/// CRUD for staff profiles: list, add, edit, toggle status.
///
/// Reference: PDF Section 10
library;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/auth/staff_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/logging/activity_logger.dart';
import 'package:isis_market/core/permissions/permission_guard.dart';
import 'package:isis_market/core/permissions/permission_service.dart';
import 'package:isis_market/core/permissions/permission_keys.dart';
import 'package:intl/intl.dart';
import 'package:isis_market/core/errors/app_exception.dart';

/// Provider for staff list.
final staffListProvider = FutureProvider<List<Profile>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];

  try {
    await ref
        .read(staffServiceProvider)
        .syncStaffFromCloud(authState.restaurantId);
  } catch (e) {
    AppLogger.instance.warning(
      'Staff cloud sync skipped: $e',
      tag: 'StaffManagement',
    );
  }

  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.profiles)
        ..where((p) => p.restaurantId.equals(authState.restaurantId))
        ..orderBy([(p) => OrderingTerm.asc(p.displayName)]))
      .get();
});

class StaffManagementScreen extends ConsumerWidget {
  const StaffManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staffAsync = ref.watch(staffListProvider);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textPrimary),
                  tooltip: 'Back',
                  onPressed: () => context.go(AppRoutes.ownerDashboard),
                ),
                const SizedBox(width: 8),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Staff Management',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Manage your team members and roles',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                PermissionGuard(
                  permission: PermissionKeys.staffManage,
                  child: SizedBox(
                    height: 40,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.person_add_rounded, size: 20),
                      label: const Text('Add Staff',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.w600,
                          )),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryColor,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusSm),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () => showStaffFormDialog(context, ref),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Staff grid
            Expanded(
              child: staffAsync.when(
                data: (staff) {
                  if (staff.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.people_outline_rounded,
                              size: 56,
                              color: AppTheme.textTertiary
                                  .withValues(alpha: 0.4)),
                          const SizedBox(height: 12),
                          const Text('No staff members yet',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 16,
                                color: AppTheme.textTertiary,
                              )),
                          const SizedBox(height: 16),
                          if (ref.watch(permissionProvider).hasPermission(
                                PermissionKeys.staffManage,
                              ))
                            ElevatedButton.icon(
                              onPressed: () =>
                                  showStaffFormDialog(context, ref),
                              icon: const Icon(Icons.person_add_rounded,
                                  size: 20),
                              label: const Text('Add Staff'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primaryColor,
                                foregroundColor: Colors.white,
                              ),
                            ),
                        ],
                      ),
                    );
                  }

                  return GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      childAspectRatio: 2.2,
                    ),
                    itemCount: staff.length,
                    itemBuilder: (context, index) {
                      return _StaffCard(
                        profile: staff[index],
                        onEdit: () => showStaffFormDialog(
                            context, ref, existing: staff[index]),
                        onToggleStatus: () => _toggleStaffStatus(
                            context, ref, staff[index]),
                        onDelete: () => _confirmDeleteStaff(
                            context, ref, staff[index]),
                      );
                    },
                  );
                },
                loading: () =>
                    const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(
                  child: Text('Error: $e',
                      style: const TextStyle(color: AppTheme.error)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _toggleStaffStatus(
  BuildContext context,
  WidgetRef ref,
  Profile profile,
) async {
  final auth = ref.read(authStateProvider);
  if (auth is! Authenticated) return;

  final newStatus = profile.status == 'active' ? 'suspended' : 'active';
  try {
    await ref.read(staffServiceProvider).setStaffStatus(
          owner: auth,
          staffId: profile.id,
          status: newStatus,
        );
    await ref.read(activityLoggerProvider).log(
          action: 'UPDATE',
          entityType: 'staff',
          entityId: profile.id,
          description:
              '${newStatus == 'suspended' ? 'Suspended' : 'Activated'} staff: ${profile.displayName}',
        );
    ref.invalidate(staffListProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            newStatus == 'suspended'
                ? '${profile.displayName} suspended — they can no longer sign in.'
                : '${profile.displayName} activated.',
            style: const TextStyle(fontFamily: 'Inter'),
          ),
          backgroundColor: AppTheme.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString(), style: const TextStyle(fontFamily: 'Inter')),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}

Future<void> _confirmDeleteStaff(
  BuildContext context,
  WidgetRef ref,
  Profile profile,
) async {
  final auth = ref.read(authStateProvider);
  if (auth is! Authenticated) return;
  if (profile.id == auth.userId) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('You cannot delete your own account.'),
        backgroundColor: AppTheme.error,
      ),
    );
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppTheme.surfaceBg,
      title: const Text('Delete staff member?',
          style: TextStyle(color: AppTheme.textPrimary)),
      content: Text(
        'Remove ${profile.displayName} from your team? '
        'They will no longer be able to sign in.',
        style: const TextStyle(color: AppTheme.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.error),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );

  if (confirmed != true) return;

  try {
    await ref.read(staffServiceProvider).deleteStaff(
          owner: auth,
          staffId: profile.id,
          displayName: profile.displayName,
        );
    await ref.read(activityLoggerProvider).log(
          action: 'DELETE',
          entityType: 'staff',
          entityId: profile.id,
          description: 'Deleted staff: ${profile.displayName}',
        );
    ref.invalidate(staffListProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${profile.displayName} removed.',
            style: const TextStyle(fontFamily: 'Inter'),
          ),
          backgroundColor: AppTheme.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString(), style: const TextStyle(fontFamily: 'Inter')),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}

void showStaffFormDialog(
  BuildContext context,
  WidgetRef ref, {
  Profile? existing,
}) {
  showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _StaffFormDialog(existing: existing),
  );
}

class _StaffFormDialog extends ConsumerStatefulWidget {
  const _StaffFormDialog({this.existing});
  final Profile? existing;

  @override
  ConsumerState<_StaffFormDialog> createState() => _StaffFormDialogState();
}

class _StaffFormDialogState extends ConsumerState<_StaffFormDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _passwordCtrl;
  late final TextEditingController _confirmPasswordCtrl;
  late String _selectedRole;
  String? _errorMessage;
  bool _saving = false;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _nameCtrl =
        TextEditingController(text: widget.existing?.displayName ?? '');
    _emailCtrl = TextEditingController(text: widget.existing?.email ?? '');
    _phoneCtrl = TextEditingController(text: widget.existing?.phone ?? '');
    _passwordCtrl = TextEditingController();
    _confirmPasswordCtrl = TextEditingController();
    _selectedRole = widget.existing?.role ?? UserRole.cashier.name;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  bool _isValidEmail(String email) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim().toLowerCase();
    final phone = _phoneCtrl.text.trim();

    if (name.isEmpty) {
      setState(() => _errorMessage = 'Display name is required.');
      return;
    }
    if (email.isEmpty) {
      setState(() => _errorMessage = 'Email is required.');
      return;
    }
    if (!_isValidEmail(email)) {
      setState(() => _errorMessage = 'Enter a valid email address.');
      return;
    }

    final isNew = widget.existing == null;
    if (isNew) {
      final password = _passwordCtrl.text;
      final confirm = _confirmPasswordCtrl.text;
      if (password.length < 6) {
        setState(() => _errorMessage = 'Password must be at least 6 characters.');
        return;
      }
      if (password != confirm) {
        setState(() => _errorMessage = 'Passwords do not match.');
        return;
      }
    }

    final authState = ref.read(authStateProvider);
    if (authState is! Authenticated) {
      setState(() => _errorMessage = 'You must be signed in.');
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      final staffService = ref.read(staffServiceProvider);
      late final String staffId;

      if (widget.existing != null) {
        staffId = widget.existing!.id;
        await staffService.updateStaff(
          owner: authState,
          staffId: staffId,
          email: email,
          displayName: name,
          role: _selectedRole,
          phone: phone.isEmpty ? null : phone,
        );
      } else {
        staffId = await staffService.createStaff(
          owner: authState,
          email: email,
          displayName: name,
          role: _selectedRole,
          password: _passwordCtrl.text,
          phone: phone.isEmpty ? null : phone,
        );
      }

      AppLogger.instance.info(
        '${widget.existing != null ? 'Updated' : 'Created'} staff: $name ($_selectedRole)',
        tag: 'StaffManagement',
      );

      ref.invalidate(staffListProvider);
      await ref.read(activityLoggerProvider).log(
            action: widget.existing != null ? 'UPDATE' : 'CREATE',
            entityType: 'staff',
            entityId: staffId,
            description:
                '${widget.existing != null ? 'Updated' : 'Added'} staff: $name (${UserRole.values.firstWhere((r) => r.name == _selectedRole, orElse: () => UserRole.cashier).staffPickerLabel})',
          );

      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.existing != null
                ? 'Staff member updated'
                : 'Staff member added — they can now sign in with the email and password you set.',
            style: const TextStyle(fontFamily: 'Inter'),
          ),
          backgroundColor: AppTheme.success,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      AppLogger.instance.error('Staff save failed: $e', tag: 'StaffManagement');
      if (mounted) {
        setState(() {
          _saving = false;
          _errorMessage = e is AuthException ? e.message : 'Could not save staff: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;

    return Dialog(
      backgroundColor: AppTheme.surfaceBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    isEdit ? 'Edit Staff' : 'Add Staff',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded,
                        color: AppTheme.textTertiary),
                    onPressed: _saving ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _formField('Display Name *', _nameCtrl, 'Full name'),
                      const SizedBox(height: 14),
                      _formField('Email *', _emailCtrl, 'email@example.com',
                          keyboardType: TextInputType.emailAddress),
                      const SizedBox(height: 14),
                      _formField('Phone', _phoneCtrl, 'Optional',
                          keyboardType: TextInputType.phone),
                      if (!isEdit) ...[
                        const SizedBox(height: 14),
                        _formField(
                          'Temporary password *',
                          _passwordCtrl,
                          'Min. 6 characters',
                          obscure: _obscurePassword,
                          suffix: IconButton(
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 18,
                              color: AppTheme.textTertiary,
                            ),
                            onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _formField(
                          'Confirm password *',
                          _confirmPasswordCtrl,
                          'Re-enter password',
                          obscure: _obscurePassword,
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Share this password with the staff member so they can sign in.',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            color: AppTheme.textTertiary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      const Text(
                        'Role',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        value: _selectedRole,
                        dropdownColor: AppTheme.surfaceBg,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: AppTheme.textPrimary,
                        ),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: AppTheme.inputBg,
                          border: OutlineInputBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm),
                            borderSide:
                                const BorderSide(color: AppTheme.borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm),
                            borderSide:
                                const BorderSide(color: AppTheme.borderColor),
                          ),
                        ),
                        items: UserRole.values
                            .map(
                              (r) => DropdownMenuItem(
                                value: r.name,
                                child: Text(r.staffPickerLabel),
                              ),
                            )
                            .toList(),
                        onChanged: _saving
                            ? null
                            : (v) {
                                if (v != null) {
                                  setState(() => _selectedRole = v);
                                }
                              },
                      ),
                      if (_errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage!,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            color: AppTheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                    elevation: 0,
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          isEdit ? 'Save Changes' : 'Add Staff',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _formField(
    String label,
    TextEditingController ctrl,
    String hint, {
    TextInputType? keyboardType,
    bool obscure = false,
    Widget? suffix,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          enabled: !_saving,
          keyboardType: keyboardType,
          obscureText: obscure,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            color: AppTheme.textPrimary,
          ),
          decoration: InputDecoration(
            hintText: hint,
            suffixIcon: suffix,
            filled: true,
            fillColor: AppTheme.inputBg,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              borderSide: const BorderSide(color: AppTheme.borderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              borderSide: const BorderSide(color: AppTheme.borderColor),
            ),
          ),
        ),
      ],
    );
  }
}

class _StaffCard extends ConsumerWidget {
  const _StaffCard({
    required this.profile,
    required this.onEdit,
    required this.onToggleStatus,
    required this.onDelete,
  });
  final Profile profile;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;
  final VoidCallback onDelete;

  Color get _roleColor {
    return switch (profile.role) {
      'owner' => AppTheme.primaryColor,
      'manager' => AppTheme.accentColor,
      'cashier' => AppTheme.success,
      'kitchen' => AppTheme.warning,
      'inventory' => AppTheme.textSecondary,
      _ => AppTheme.textTertiary,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isActive = profile.status == 'active';
    final canManage = ref.watch(permissionProvider).hasPermission(
          PermissionKeys.staffManage,
        );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(
          color: isActive ? AppTheme.borderColor : AppTheme.error.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          // Avatar
          CircleAvatar(
            radius: 24,
            backgroundColor: _roleColor.withValues(alpha: 0.15),
            backgroundImage: profile.avatarUrl != null
                ? NetworkImage(profile.avatarUrl!)
                : null,
            child: profile.avatarUrl == null
                ? Text(
                    profile.displayName.isNotEmpty
                        ? profile.displayName[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: _roleColor,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 14),
          // Info
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  profile.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: _roleColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        UserRole.badgeLabelForRole(profile.role),
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: _roleColor,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!isActive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.error.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'SUSPENDED',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  profile.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: AppTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          // Last login
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (profile.lastLoginAt != null) ...[
                const Text(
                  'Last seen',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 10,
                    color: AppTheme.textTertiary,
                  ),
                ),
                Text(
                  DateFormat('MMM d').format(profile.lastLoginAt!),
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 4),
              if (canManage)
                PopupMenuButton<String>(
                  tooltip: 'Staff actions',
                  color: AppTheme.surfaceBg,
                  icon: const Icon(Icons.more_horiz_rounded,
                      size: 18, color: AppTheme.textTertiary),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  onSelected: (value) {
                    if (value == 'edit') onEdit();
                    if (value == 'toggle') onToggleStatus();
                    if (value == 'delete') onDelete();
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Edit',
                          style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              color: AppTheme.textPrimary)),
                    ),
                    PopupMenuItem(
                      value: 'toggle',
                      child: Text(
                        profile.status == 'active' ? 'Suspend' : 'Activate',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          color: profile.status == 'active'
                              ? AppTheme.warning
                              : AppTheme.success,
                        ),
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete',
                          style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              color: AppTheme.error)),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
