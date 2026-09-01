/// Owner — review and pay rider payout requests.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/platform/payout_request_service.dart';
import 'package:isis_market/core/platform/supabase_cloud_helper.dart';
import 'package:intl/intl.dart';

final payoutRequestServiceProvider = Provider((_) => PayoutRequestService());

class PayoutRequestsScreen extends ConsumerStatefulWidget {
  const PayoutRequestsScreen({super.key});

  @override
  ConsumerState<PayoutRequestsScreen> createState() =>
      _PayoutRequestsScreenState();
}

class _PayoutRequestsScreenState extends ConsumerState<PayoutRequestsScreen> {
  List<Map<String, dynamic>> _requests = [];
  bool _loading = true;
  String? _error;
  String _filter = 'pending';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = ref.read(authStateProvider);
    if (auth is! Authenticated) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await ref.read(payoutRequestServiceProvider).fetchRequests(
            restaurantId: auth.restaurantId,
            status: _filter == 'all' ? null : _filter,
          );
      if (!mounted) return;
      setState(() {
        _requests = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is CloudRequestException ? e.message : friendlyCloudError(e);
      });
    }
  }

  Future<void> _process(String id, String status) async {
    try {
      await ref.read(payoutRequestServiceProvider).processRequest(
            requestId: id,
            status: status,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Marked as $status')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final money = NumberFormat.currency(symbol: '\$');

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => context.go(AppRoutes.ownerDashboard),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: 8),
                const Text(
                  'Rider payouts',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'pending', label: Text('Pending')),
                ButtonSegment(value: 'approved', label: Text('Approved')),
                ButtonSegment(value: 'paid', label: Text('Paid')),
                ButtonSegment(value: 'all', label: Text('All')),
              ],
              selected: {_filter},
              onSelectionChanged: (s) {
                setState(() => _filter = s.first);
                _load();
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.cloud_off_rounded,
                                size: 48,
                                color: AppTheme.textTertiary,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppTheme.textSecondary,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 20),
                              FilledButton.icon(
                                onPressed: _load,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Reload'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _requests.isEmpty
                        ? const Center(
                            child: Text(
                              'No payout requests',
                              style: TextStyle(color: AppTheme.textSecondary),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(24),
                            itemCount: _requests.length,
                            itemBuilder: (context, i) {
                              final r = _requests[i];
                              final status = r['status'] as String? ?? '';
                              final amount =
                                  (r['amount'] as num?)?.toDouble() ?? 0;
                              final created = r['created_at'] != null
                                  ? DateFormat('MMM d, yyyy · HH:mm').format(
                                      DateTime.parse(r['created_at'] as String)
                                          .toLocal(),
                                    )
                                  : '';

                              return Card(
                                margin: const EdgeInsets.only(bottom: 12),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              r['rider_name'] as String? ??
                                                  'Rider',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 16,
                                              ),
                                            ),
                                          ),
                                          Chip(label: Text(status)),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        money.format(amount),
                                        style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w900,
                                          color: AppTheme.accentColor,
                                        ),
                                      ),
                                      Text(
                                        created,
                                        style: const TextStyle(
                                          color: AppTheme.textSecondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                      if (r['rider_notes'] != null &&
                                          (r['rider_notes'] as String)
                                              .isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          'Rider note: ${r['rider_notes']}',
                                          style: const TextStyle(
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                      if (status == 'pending') ...[
                                        const SizedBox(height: 12),
                                        Wrap(
                                          spacing: 8,
                                          children: [
                                            FilledButton(
                                              onPressed: () =>
                                                  _process(r['id'] as String, 'approved'),
                                              child: const Text('Approve'),
                                            ),
                                            OutlinedButton(
                                              onPressed: () =>
                                                  _process(r['id'] as String, 'rejected'),
                                              child: const Text('Reject'),
                                            ),
                                          ],
                                        ),
                                      ],
                                      if (status == 'approved') ...[
                                        const SizedBox(height: 12),
                                        FilledButton.icon(
                                          onPressed: () => _process(
                                            r['id'] as String,
                                            'paid',
                                          ),
                                          icon: const Icon(Icons.check),
                                          label: const Text('Mark as paid'),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
