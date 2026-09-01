/// ISIS MARKET — Roles & Permissions Screen (Owner)
///
/// View and manage roles and their associated permissions.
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
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:uuid/uuid.dart';

/// Provider for roles.
final rolesProvider = FutureProvider<List<Role>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.roles)
        ..where((r) => r.restaurantId.equals(authState.restaurantId))
        ..orderBy([(r) => OrderingTerm.asc(r.name)]))
      .get();
});

class RolesPermissionsScreen extends ConsumerWidget {
  const RolesPermissionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rolesAsync = ref.watch(rolesProvider);
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                    Text('Roles & Permissions',
                        style: TextStyle(fontFamily: 'Inter', fontSize: 24,
                            fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                    SizedBox(height: 4),
                    Text('Manage roles and access levels',
                        style: TextStyle(fontFamily: 'Inter', fontSize: 14,
                            color: AppTheme.textTertiary)),
                  ],
                ),
                const Spacer(),
                SizedBox(
                  height: 40,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('Add Role',
                        style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryColor,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm)),
                      elevation: 0,
                    ),
                    onPressed: () => _showRoleDialog(context, ref),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Expanded(
              child: rolesAsync.when(
                data: (roles) {
                  if (roles.isEmpty) {
                    return const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.admin_panel_settings_outlined,
                              size: 56, color: AppTheme.textTertiary),
                          SizedBox(height: 12),
                          Text('No roles configured',
                              style: TextStyle(fontFamily: 'Inter', fontSize: 16,
                                  color: AppTheme.textTertiary)),
                        ],
                      ),
                    );
                  }
                  return ListView.separated(
                    itemCount: roles.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) => _RoleCard(
                      role: roles[index],
                      onEdit: () => _showRoleDialog(context, ref,
                          existing: roles[index]),
                    ),
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(child: Text('Error: $e',
                    style: const TextStyle(color: AppTheme.error))),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showRoleDialog(BuildContext context, WidgetRef ref,
      {Role? existing}) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surfaceBg,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg)),
        child: Container(
          width: 420,
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    existing != null ? 'Edit Role' : 'Add Role',
                    style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded,
                        color: AppTheme.textTertiary),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Text('Role Name *',
                  style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary)),
              const SizedBox(height: 6),
              TextField(
                controller: nameCtrl,
                style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    color: AppTheme.textPrimary),
                decoration: InputDecoration(
                  hintText: 'e.g. Shift Lead, Supervisor',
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
              const SizedBox(height: 14),
              const Text('Description',
                  style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary)),
              const SizedBox(height: 6),
              TextField(
                controller: descCtrl,
                maxLines: 2,
                style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    color: AppTheme.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Role description (optional)',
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
              const SizedBox(height: 24),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) return;

                    final authState = ref.read(authStateProvider);
                    if (authState is! Authenticated) return;
                    final db = ref.read(appDatabaseProvider);

                    if (existing != null) {
                      await (db.update(db.roles)
                            ..where((r) => r.id.equals(existing.id)))
                          .write(RolesCompanion(
                        name: Value(name),
                        description: Value(descCtrl.text.trim().isEmpty
                            ? null
                            : descCtrl.text.trim()),
                      ));
                    } else {
                      final id = const Uuid().v4();
                      await db.into(db.roles).insert(RolesCompanion.insert(
                        id: id,
                        restaurantId: authState.restaurantId,
                        name: name,
                        description: Value(descCtrl.text.trim().isEmpty
                            ? null
                            : descCtrl.text.trim()),
                      ));
                    }

                    AppLogger.instance.info(
                      '${existing != null ? 'Updated' : 'Created'} role: $name',
                      tag: 'Roles',
                    );

                    ref.invalidate(rolesProvider);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusMd)),
                    elevation: 0,
                  ),
                  child: Text(
                      existing != null ? 'Save Changes' : 'Create Role',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      )),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({required this.role, required this.onEdit});
  final Role role;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final isSystem = role.isSystem;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Row(
        children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(
              color: (isSystem ? AppTheme.accentColor : AppTheme.primaryColor)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              isSystem ? Icons.shield_rounded : Icons.badge_rounded,
              color: isSystem ? AppTheme.accentColor : AppTheme.primaryColor,
              size: 22,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(role.name,
                        style: const TextStyle(fontFamily: 'Inter', fontSize: 15,
                            fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                    if (isSystem) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.accentColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text('SYSTEM',
                            style: TextStyle(fontFamily: 'Inter', fontSize: 10,
                                fontWeight: FontWeight.w700, color: AppTheme.accentColor)),
                      ),
                    ],
                  ],
                ),
                if (role.description != null)
                  Text(role.description!,
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 12,
                          color: AppTheme.textTertiary)),
              ],
            ),
          ),
          if (!isSystem)
            IconButton(
              icon: const Icon(Icons.edit_rounded, size: 18, color: AppTheme.textSecondary),
              onPressed: onEdit,
            ),
        ],
      ),
    );
  }
}
