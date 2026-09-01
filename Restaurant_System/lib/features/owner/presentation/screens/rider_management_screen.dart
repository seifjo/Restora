/// Restora — Rider Management (Manager/Owner)
///
/// Search by Rider ID, preview rider info, assign to this restaurant.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/rider_dao.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/sync/cloud_sync_service.dart';

final restaurantRidersProvider = StreamProvider<List<Rider>>((ref) {
  final auth = ref.watch(authStateProvider);
  if (auth is! Authenticated) return const Stream.empty();
  return RiderDao(ref.watch(appDatabaseProvider))
      .watchRidersForRestaurant(auth.restaurantId);
});

class RiderManagementScreen extends ConsumerStatefulWidget {
  const RiderManagementScreen({super.key});

  @override
  ConsumerState<RiderManagementScreen> createState() =>
      _RiderManagementScreenState();
}

class _RiderManagementScreenState
    extends ConsumerState<RiderManagementScreen> {
  final _searchController = TextEditingController();
  Rider? _found;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final id = _searchController.text.trim();
    if (id.isEmpty) {
      setState(() {
        _error = 'Enter a Rider ID';
        _found = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _found = null;
    });
    try {
      final db = ref.read(appDatabaseProvider);
      final dao = RiderDao(db);
      var rider = await dao.getRiderById(id);
      // Try cloud if missing locally
      if (rider == null) {
        await CloudSyncService(db).pullRiderById(id);
        rider = await dao.getRiderById(id);
      }
      if (!mounted) return;
      if (rider == null) {
        setState(() {
          _busy = false;
          _error = 'No rider found for this ID';
        });
        return;
      }
      setState(() {
        _busy = false;
        _found = rider;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Search failed: $e';
        });
      }
    }
  }

  Future<void> _assign() async {
    final auth = ref.read(authStateProvider);
    final rider = _found;
    if (auth is! Authenticated || rider == null) return;

    setState(() => _busy = true);
    try {
      final db = ref.read(appDatabaseProvider);
      final dao = RiderDao(db);
      await dao.assignRiderToRestaurant(
        riderId: rider.id,
        restaurantId: auth.restaurantId,
      );
      await CloudSyncService(db).syncRiderAssignment(
        riderId: rider.id,
        restaurantId: auth.restaurantId,
      );
      AppLogger.instance.info(
        'Assigned rider ${rider.id} to restaurant ${auth.restaurantId}',
        tag: 'RiderMgmt',
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _found = null;
        _searchController.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${rider.name} assigned and set to ACTIVE'),
          backgroundColor: AppTheme.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
      ref.invalidate(restaurantRidersProvider);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Assign failed: $e';
        });
      }
    }
  }

  Future<void> _setStatus(Rider rider, String status) async {
    setState(() => _busy = true);
    try {
      final db = ref.read(appDatabaseProvider);
      final dao = RiderDao(db);
      if (status == 'ACTIVE') {
        await dao.reactivateRider(rider.id);
      } else if (status == 'DISABLED') {
        await dao.deactivateRider(rider.id);
      } else if (status == 'UNASSIGNED') {
        await dao.unassignRider(rider.id);
      } else {
        await dao.setRiderStatus(rider.id, status);
      }
      await CloudSyncService(db).syncRiderStatus(
        riderId: rider.id,
        status: status,
        restaurantId: status == 'UNASSIGNED' ? null : rider.restaurantId,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${rider.name} → $status'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      ref.invalidate(restaurantRidersProvider);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Status update failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ridersAsync = ref.watch(restaurantRidersProvider);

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
                  onPressed: () => context.go(AppRoutes.ownerDashboard),
                ),
                const SizedBox(width: 8),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Rider Management',
                        style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary)),
                    SizedBox(height: 4),
                    Text(
                        'Search Rider ID and assign riders to this restaurant',
                        style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            color: AppTheme.textTertiary)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.surfaceBg,
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                border: Border.all(color: AppTheme.borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Assign Rider by ID',
                      style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          style: const TextStyle(
                              fontFamily: 'Inter',
                              color: AppTheme.textPrimary),
                          decoration: InputDecoration(
                            hintText: 'Paste Rider ID',
                            filled: true,
                            fillColor: AppTheme.inputBg,
                            border: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusSm),
                            ),
                          ),
                          onSubmitted: (_) => _search(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton(
                        onPressed: _busy ? null : _search,
                        child: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2),
                              )
                            : const Text('Find'),
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!,
                        style: const TextStyle(
                            color: AppTheme.error, fontFamily: 'Inter')),
                  ],
                  if (_found != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.inputBg,
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_found!.name,
                              style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary)),
                          const SizedBox(height: 6),
                          SelectableText('ID: ${_found!.id}',
                              style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  color: AppTheme.textSecondary)),
                          const SizedBox(height: 4),
                          Text('Status: ${_found!.status}',
                              style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 13,
                                  color: AppTheme.textSecondary)),
                          if (_found!.restaurantId != null)
                            Text(
                                'Currently linked restaurant: ${_found!.restaurantId}',
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    color: AppTheme.warning)),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: _busy ? null : _assign,
                            icon: const Icon(Icons.link_rounded),
                            label: const Text('Assign to this restaurant'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.success,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            const Text('Assigned Riders',
                style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary)),
            const SizedBox(height: 12),
            Expanded(
              child: ridersAsync.when(
                data: (list) {
                  if (list.isEmpty) {
                    return const Center(
                        child: Text('No riders assigned yet',
                            style: TextStyle(
                                fontFamily: 'Inter',
                                color: AppTheme.textTertiary)));
                  }
                  return ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final r = list[i];
                      final active = r.status == 'ACTIVE';
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceBg,
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusSm),
                          border: Border.all(color: AppTheme.borderColor),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.delivery_dining_rounded,
                              color: active
                                  ? AppTheme.primaryColor
                                  : AppTheme.textTertiary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.name,
                                      style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPrimary)),
                                  SelectableText(r.id,
                                      style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 11,
                                          color: AppTheme.textTertiary)),
                                ],
                              ),
                            ),
                            Text(r.status,
                                style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontWeight: FontWeight.w700,
                                    color: active
                                        ? AppTheme.success
                                        : AppTheme.warning)),
                            if (r.isOnline && active) ...[
                              const SizedBox(width: 6),
                              const Chip(
                                label: Text('ONLINE',
                                    style: TextStyle(fontSize: 10)),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                            const SizedBox(width: 8),
                            if (active)
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _setStatus(r, 'DISABLED'),
                                child: const Text('Deactivate'),
                              )
                            else
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _setStatus(r, 'ACTIVE'),
                                child: const Text('Activate'),
                              ),
                            IconButton(
                              tooltip: 'Unassign from restaurant',
                              onPressed: _busy
                                  ? null
                                  : () => _setStatus(r, 'UNASSIGNED'),
                              icon: const Icon(Icons.link_off_rounded,
                                  size: 18, color: AppTheme.textTertiary),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
                loading: () =>
                    const Center(child: CircularProgressIndicator()),
                error: (e, _) => Text('$e',
                    style: const TextStyle(color: AppTheme.error)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
