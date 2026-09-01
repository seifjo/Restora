/// Restora — Suppliers Management
///
/// Add / edit / deactivate suppliers used for ingredient purchases.
library;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/inventory_dao.dart';
import 'package:isis_market/core/logging/activity_logger.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:uuid/uuid.dart';

final suppliersProvider = FutureProvider<List<Supplier>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];
  final db = ref.watch(appDatabaseProvider);
  return InventoryDao(db).getAllSuppliers(authState.restaurantId);
});

final suppliersSearchProvider = StateProvider<String>((ref) => '');
final suppliersShowInactiveProvider = StateProvider<bool>((ref) => false);

class SuppliersScreen extends ConsumerWidget {
  const SuppliersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suppliersAsync = ref.watch(suppliersProvider);
    final search = ref.watch(suppliersSearchProvider).trim().toLowerCase();
    final showInactive = ref.watch(suppliersShowInactiveProvider);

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
                  icon: const Icon(Icons.arrow_back_rounded,
                      color: AppTheme.textPrimary),
                  tooltip: 'Back',
                  onPressed: () => context.go(AppRoutes.ownerDashboard),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Suppliers',
                          style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary)),
                      SizedBox(height: 4),
                      Text(
                          'Vendors you buy ingredients from — used when receiving stock',
                          style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 14,
                              color: AppTheme.textTertiary)),
                    ],
                  ),
                ),
                SizedBox(
                  height: 40,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('Add Supplier',
                        style: TextStyle(
                            fontFamily: 'Inter', fontWeight: FontWeight.w600)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryColor,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusSm)),
                      elevation: 0,
                    ),
                    onPressed: () => _showSupplierDialog(context, ref),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: 'Search by name, phone, contact…',
                      prefixIcon: const Icon(Icons.search_rounded,
                          color: AppTheme.textTertiary),
                      filled: true,
                      fillColor: AppTheme.inputBg,
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                        borderSide:
                            const BorderSide(color: AppTheme.borderColor),
                      ),
                    ),
                    onChanged: (v) =>
                        ref.read(suppliersSearchProvider.notifier).state = v,
                  ),
                ),
                const SizedBox(width: 12),
                FilterChip(
                  label: const Text('Show inactive'),
                  selected: showInactive,
                  onSelected: (v) => ref
                      .read(suppliersShowInactiveProvider.notifier)
                      .state = v,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: suppliersAsync.when(
                data: (suppliers) {
                  final filtered = suppliers.where((s) {
                    if (!showInactive && !s.isActive) return false;
                    if (search.isEmpty) return true;
                    final hay =
                        '${s.name} ${s.contactPerson ?? ''} ${s.phone ?? ''} ${s.email ?? ''}'
                            .toLowerCase();
                    return hay.contains(search);
                  }).toList();

                  if (filtered.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.local_shipping_outlined,
                              size: 56, color: AppTheme.textTertiary),
                          const SizedBox(height: 12),
                          Text(
                            suppliers.isEmpty
                                ? 'No suppliers yet'
                                : 'No suppliers match your filters',
                            style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 16,
                                color: AppTheme.textTertiary),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Add a supplier, then receive ingredient stock against them.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                color: AppTheme.textTertiary),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () =>
                                _showSupplierDialog(context, ref),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Add Supplier'),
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
                      childAspectRatio: 1.55,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, i) => _SupplierCard(
                      supplier: filtered[i],
                      onEdit: () => _showSupplierDialog(
                        context,
                        ref,
                        existing: filtered[i],
                      ),
                      onToggleActive: () =>
                          _toggleActive(context, ref, filtered[i]),
                    ),
                  );
                },
                loading: () =>
                    const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(
                    child: Text('Error: $e',
                        style: const TextStyle(color: AppTheme.error))),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleActive(
    BuildContext context,
    WidgetRef ref,
    Supplier supplier,
  ) async {
    final auth = ref.read(authStateProvider);
    if (auth is! Authenticated) return;
    final dao = InventoryDao(ref.read(appDatabaseProvider));
    final next = !supplier.isActive;
    await dao.updateSupplier(SuppliersCompanion(
      id: Value(supplier.id),
      isActive: Value(next),
      updatedAt: Value(DateTime.now()),
    ));
    await ref.read(activityLoggerProvider).log(
          action: 'UPDATE',
          entityType: 'supplier',
          entityId: supplier.id,
          description:
              '${next ? 'Activated' : 'Deactivated'} supplier ${supplier.name}',
        );
    ref.invalidate(suppliersProvider);
  }

  void _showSupplierDialog(
    BuildContext context,
    WidgetRef ref, {
    Supplier? existing,
  }) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final contactCtrl =
        TextEditingController(text: existing?.contactPerson ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    final isEdit = existing != null;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surfaceBg,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg)),
        child: Container(
          width: 480,
          padding: const EdgeInsets.all(28),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(isEdit ? 'Edit Supplier' : 'Add Supplier',
                        style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary)),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close_rounded,
                          color: AppTheme.textTertiary),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _field('Supplier Name *', nameCtrl, 'Company name'),
                const SizedBox(height: 14),
                _field('Contact Person', contactCtrl, 'Full name'),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                        child: _field('Phone', phoneCtrl, '+1 234 567')),
                    const SizedBox(width: 12),
                    Expanded(
                        child:
                            _field('Email', emailCtrl, 'email@co.com')),
                  ],
                ),
                const SizedBox(height: 14),
                _field('Address', addressCtrl, 'Street, City', maxLines: 2),
                const SizedBox(height: 14),
                _field('Notes', notesCtrl, 'Payment terms, delivery days…',
                    maxLines: 2),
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
                      final dao = InventoryDao(db);

                      if (isEdit) {
                        await dao.updateSupplier(SuppliersCompanion(
                          id: Value(existing.id),
                          name: Value(name),
                          contactPerson: Value(contactCtrl.text.trim().isEmpty
                              ? null
                              : contactCtrl.text.trim()),
                          phone: Value(phoneCtrl.text.trim().isEmpty
                              ? null
                              : phoneCtrl.text.trim()),
                          email: Value(emailCtrl.text.trim().isEmpty
                              ? null
                              : emailCtrl.text.trim()),
                          address: Value(addressCtrl.text.trim().isEmpty
                              ? null
                              : addressCtrl.text.trim()),
                          notes: Value(notesCtrl.text.trim().isEmpty
                              ? null
                              : notesCtrl.text.trim()),
                          updatedAt: Value(DateTime.now()),
                        ));
                        await ref.read(activityLoggerProvider).log(
                              action: 'UPDATE',
                              entityType: 'supplier',
                              entityId: existing.id,
                              description: 'Updated supplier $name',
                            );
                      } else {
                        final id = const Uuid().v4();
                        await dao.insertSupplier(SuppliersCompanion.insert(
                          id: id,
                          restaurantId: authState.restaurantId,
                          name: name,
                          contactPerson: Value(contactCtrl.text.trim().isEmpty
                              ? null
                              : contactCtrl.text.trim()),
                          phone: Value(phoneCtrl.text.trim().isEmpty
                              ? null
                              : phoneCtrl.text.trim()),
                          email: Value(emailCtrl.text.trim().isEmpty
                              ? null
                              : emailCtrl.text.trim()),
                          address: Value(addressCtrl.text.trim().isEmpty
                              ? null
                              : addressCtrl.text.trim()),
                          notes: Value(notesCtrl.text.trim().isEmpty
                              ? null
                              : notesCtrl.text.trim()),
                        ));
                        await ref.read(activityLoggerProvider).log(
                              action: 'CREATE',
                              entityType: 'supplier',
                              entityId: id,
                              description: 'Created supplier $name',
                            );
                      }

                      AppLogger.instance.info(
                        '${isEdit ? 'Updated' : 'Created'} supplier: $name',
                        tag: 'Suppliers',
                      );

                      ref.invalidate(suppliersProvider);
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
                    child: Text(isEdit ? 'Save Changes' : 'Create Supplier',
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
      ),
    );
  }

  Widget _field(String label, TextEditingController ctrl, String hint,
      {int maxLines = 1}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary)),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          maxLines: maxLines,
          style: const TextStyle(
              fontFamily: 'Inter', fontSize: 14, color: AppTheme.textPrimary),
          decoration: InputDecoration(
            hintText: hint,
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

class _SupplierCard extends StatelessWidget {
  const _SupplierCard({
    required this.supplier,
    required this.onEdit,
    required this.onToggleActive,
  });

  final Supplier supplier;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;

  @override
  Widget build(BuildContext context) {
    final active = supplier.isActive;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(
          color: active ? AppTheme.borderColor : AppTheme.warning.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.local_shipping_rounded,
                    color: AppTheme.primaryColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(supplier.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: active
                            ? AppTheme.textPrimary
                            : AppTheme.textTertiary)),
              ),
              if (!active)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Text('INACTIVE',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.warning)),
                ),
            ],
          ),
          const Spacer(),
          if (supplier.contactPerson != null)
            Text(supplier.contactPerson!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: AppTheme.textSecondary)),
          if (supplier.phone != null)
            Text(supplier.phone!,
                style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: AppTheme.textTertiary)),
          if (supplier.email != null)
            Text(supplier.email!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: AppTheme.textTertiary)),
          const SizedBox(height: 10),
          Row(
            children: [
              TextButton(
                onPressed: onEdit,
                child: const Text('Edit'),
              ),
              TextButton(
                onPressed: onToggleActive,
                child: Text(active ? 'Deactivate' : 'Activate'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
