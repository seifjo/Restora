/// ISIS MARKET — Activity Logs Screen (Owner)
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/activity_log_dao.dart';
import 'package:intl/intl.dart';

final activityLogActionFilterProvider = StateProvider<String?>((ref) => null);
final activityLogEntityFilterProvider = StateProvider<String?>((ref) => null);
final activityLogUserFilterProvider = StateProvider<String?>((ref) => null);
final activityLogSearchProvider = StateProvider<String>((ref) => '');
final activityLogDateFilterProvider = StateProvider<String>((ref) => 'all');

final activityLogsProvider = StreamProvider<List<ActivityLog>>((ref) {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return const Stream.empty();

  final db = ref.watch(appDatabaseProvider);
  final dao = ActivityLogDao(db);
  return dao.watchRecentLogs(authState.restaurantId, limit: 500);
});

final profileNameMapProvider = FutureProvider<Map<String, String>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return {};
  final db = ref.watch(appDatabaseProvider);
  final profiles = await (db.select(db.profiles)
        ..where((p) => p.restaurantId.equals(authState.restaurantId)))
      .get();
  return {for (final p in profiles) p.id: p.displayName};
});

class ActivityLogsScreen extends ConsumerWidget {
  const ActivityLogsScreen({super.key});

  List<ActivityLog> _applyFilters({
    required List<ActivityLog> logs,
    required String? action,
    required String? entity,
    required String? userId,
    required String search,
    required String dateRange,
  }) {
    final now = DateTime.now();
    DateTime? from;
    if (dateRange == 'today') {
      from = DateTime(now.year, now.month, now.day);
    } else if (dateRange == 'week') {
      from = now.subtract(const Duration(days: 7));
    }

    final q = search.trim().toLowerCase();
    return logs.where((l) {
      if (action != null && l.action != action) return false;
      if (entity != null && l.entityType != entity) return false;
      if (userId != null && l.userId != userId) return false;
      if (from != null && l.createdAt.isBefore(from)) return false;
      if (q.isNotEmpty) {
        final hay = '${l.action} ${l.entityType} ${l.description ?? ''} ${l.userId}'
            .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logsAsync = ref.watch(activityLogsProvider);
    final actionFilter = ref.watch(activityLogActionFilterProvider);
    final entityFilter = ref.watch(activityLogEntityFilterProvider);
    final userFilter = ref.watch(activityLogUserFilterProvider);
    final search = ref.watch(activityLogSearchProvider);
    final dateFilter = ref.watch(activityLogDateFilterProvider);
    final nameMap = ref.watch(profileNameMapProvider).valueOrNull ?? {};

    InputDecoration dropdownDeco(String hint) => InputDecoration(
          hintText: hint,
          filled: true,
          fillColor: AppTheme.surfaceBg,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            borderSide: const BorderSide(color: AppTheme.borderColor),
          ),
        );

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
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Activity Logs',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        )),
                    SizedBox(height: 4),
                    Text('Audit trail of system events',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: AppTheme.textTertiary,
                        )),
                  ],
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh_rounded,
                      color: AppTheme.textSecondary),
                  onPressed: () {
                    ref.invalidate(activityLogsProvider);
                    ref.invalidate(profileNameMapProvider);
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 220,
                  height: 40,
                  child: TextField(
                    style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: AppTheme.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Search description…',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      filled: true,
                      fillColor: AppTheme.surfaceBg,
                      contentPadding: EdgeInsets.zero,
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                        borderSide:
                            const BorderSide(color: AppTheme.borderColor),
                      ),
                    ),
                    onChanged: (v) =>
                        ref.read(activityLogSearchProvider.notifier).state = v,
                  ),
                ),
                SizedBox(
                  width: 140,
                  height: 40,
                  child: DropdownButtonFormField<String?>(
                    initialValue: actionFilter,
                    dropdownColor: AppTheme.surfaceBg,
                    decoration: dropdownDeco('All actions'),
                    items: const [
                      DropdownMenuItem(value: null, child: Text('All actions')),
                      DropdownMenuItem(value: 'CREATE', child: Text('CREATE')),
                      DropdownMenuItem(value: 'UPDATE', child: Text('UPDATE')),
                      DropdownMenuItem(value: 'DELETE', child: Text('DELETE')),
                      DropdownMenuItem(value: 'LOGIN', child: Text('LOGIN')),
                      DropdownMenuItem(value: 'LOGOUT', child: Text('LOGOUT')),
                    ],
                    onChanged: (v) => ref
                        .read(activityLogActionFilterProvider.notifier)
                        .state = v,
                  ),
                ),
                SizedBox(
                  width: 150,
                  height: 40,
                  child: DropdownButtonFormField<String?>(
                    initialValue: entityFilter,
                    dropdownColor: AppTheme.surfaceBg,
                    decoration: dropdownDeco('All entities'),
                    items: const [
                      DropdownMenuItem(
                          value: null, child: Text('All entities')),
                      DropdownMenuItem(value: 'order', child: Text('Order')),
                      DropdownMenuItem(value: 'product', child: Text('Product')),
                      DropdownMenuItem(value: 'staff', child: Text('Staff')),
                      DropdownMenuItem(value: 'auth', child: Text('Auth')),
                      DropdownMenuItem(value: 'shift', child: Text('Shift')),
                    ],
                    onChanged: (v) => ref
                        .read(activityLogEntityFilterProvider.notifier)
                        .state = v,
                  ),
                ),
                SizedBox(
                  width: 170,
                  height: 40,
                  child: DropdownButtonFormField<String?>(
                    initialValue: userFilter,
                    dropdownColor: AppTheme.surfaceBg,
                    decoration: dropdownDeco('All users'),
                    items: [
                      const DropdownMenuItem(
                          value: null, child: Text('All users')),
                      ...nameMap.entries.map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value,
                              overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: (v) => ref
                        .read(activityLogUserFilterProvider.notifier)
                        .state = v,
                  ),
                ),
                SizedBox(
                  width: 140,
                  height: 40,
                  child: DropdownButtonFormField<String>(
                    initialValue: dateFilter,
                    dropdownColor: AppTheme.surfaceBg,
                    decoration: dropdownDeco('Date'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All time')),
                      DropdownMenuItem(value: 'today', child: Text('Today')),
                      DropdownMenuItem(
                          value: 'week', child: Text('Last 7 days')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        ref.read(activityLogDateFilterProvider.notifier).state =
                            v;
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: AppTheme.surfaceBg,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  border: Border.all(color: AppTheme.borderColor),
                ),
                child: logsAsync.when(
                  data: (logs) {
                    final filtered = _applyFilters(
                      logs: logs,
                      action: actionFilter,
                      entity: entityFilter,
                      userId: userFilter,
                      search: search,
                      dateRange: dateFilter,
                    );
                    if (filtered.isEmpty) {
                      return const Center(
                        child: Text('No activity logs',
                            style: TextStyle(
                                fontFamily: 'Inter',
                                color: AppTheme.textTertiary)),
                      );
                    }
                    return SingleChildScrollView(
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                          AppTheme.primaryColor.withValues(alpha: 0.05),
                        ),
                        columnSpacing: 20,
                        columns: const [
                          DataColumn(
                              label: Text('Action', style: _headerStyle)),
                          DataColumn(
                              label: Text('Entity', style: _headerStyle)),
                          DataColumn(
                              label: Text('Description',
                                  style: _headerStyle)),
                          DataColumn(
                              label: Text('User', style: _headerStyle)),
                          DataColumn(
                              label: Text('Time', style: _headerStyle)),
                        ],
                        rows: filtered.map((log) {
                          return DataRow(cells: [
                            DataCell(_ActionBadge(action: log.action)),
                            DataCell(Text(log.entityType,
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 13,
                                    color: AppTheme.textSecondary))),
                            DataCell(Text(log.description ?? '—',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 13,
                                    color: AppTheme.textPrimary))),
                            DataCell(Text(
                                nameMap[log.userId] ?? log.userId,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    color: AppTheme.textTertiary))),
                            DataCell(Text(
                                DateFormat('MMM d, hh:mm a')
                                    .format(log.createdAt),
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    color: AppTheme.textTertiary))),
                          ]);
                        }).toList(),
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
            ),
          ],
        ),
      ),
    );
  }

  static const _headerStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: AppTheme.textTertiary,
    letterSpacing: 0.5,
  );
}

class _ActionBadge extends StatelessWidget {
  const _ActionBadge({required this.action});
  final String action;

  Color get _color => switch (action) {
        'CREATE' => AppTheme.success,
        'UPDATE' => AppTheme.primaryColor,
        'DELETE' => AppTheme.error,
        'CANCEL' => AppTheme.error,
        'LOGIN' || 'LOGOUT' => AppTheme.accentColor,
        'REFUND' => AppTheme.warning,
        _ => AppTheme.textTertiary,
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(action,
          style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: _color)),
    );
  }
}
