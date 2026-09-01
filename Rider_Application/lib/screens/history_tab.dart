import 'package:flutter/material.dart';
import 'package:restora_rider/services/rider_earnings_service.dart';
import 'package:restora_rider/session.dart';
import 'package:restora_rider/utils/app_errors.dart';
import 'package:restora_rider/utils/app_images.dart';
import 'package:restora_rider/widgets/app_state_view.dart';
import 'package:restora_rider/widgets/order_card.dart';

/// History of delivered orders with commission earnings.
class HistoryTab extends StatefulWidget {
  const HistoryTab({super.key});

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  final _earnings = RiderEarningsService();
  List<Map<String, dynamic>> _orders = [];
  RiderEarningsSummary? _summary;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = RiderSession.instance.riderId;
    if (id == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final summary = await _earnings.fetchSummary(id);
      final rows = await _earnings.fetchDeliveryHistory(riderId: id);
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _orders = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyAppError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Delivered'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? ListView(
                children: const [
                  SizedBox(height: 120),
                  Center(child: CircularProgressIndicator()),
                ],
              )
            : _error != null
                ? ListView(
                    children: [
                      SizedBox(
                        height: MediaQuery.sizeOf(context).height * 0.55,
                        child: AppStateView.error(
                          message: _error!,
                          onAction: _load,
                        ),
                      ),
                    ],
                  )
                : _orders.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 60),
                          AppStateView.empty(
                            title: 'No delivered orders yet',
                            message:
                                'Completed deliveries will show up here with '
                                'their earnings.',
                            icon: Icons.history_rounded,
                            imageAsset: AppImages.heroScooter,
                          ),
                        ],
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _orders.length + 2,
                        itemBuilder: (context, i) {
                          if (i == 0 && summary != null) {
                            return Card(
                              margin: const EdgeInsets.only(bottom: 16),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Earnings summary',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '${summary.deliveryCount} completed deliveries',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Total earned: \$${summary.totalEarnings.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        color: Color(0xFF2DD4BF),
                                        fontWeight: FontWeight.w700,
                                        fontSize: 18,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Wallet balance: \$${summary.walletBalance.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        color: Colors.white54,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Your rate: ${summary.driverCommissionRate.toStringAsFixed(0)}% of delivery fee',
                                      style: const TextStyle(
                                        color: Colors.white54,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }
                          if (i == 1) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                'Recent deliveries',
                                style: const TextStyle(
                                    color: Colors.white54,
                                    fontWeight: FontWeight.w600),
                              ),
                            );
                          }
                          final order = _orders[i - 2];
                          final earnings =
                              (order['driver_earnings'] as num?)?.toDouble() ??
                                  0;
                          return Stack(
                            children: [
                              OrderCard(order: order),
                              if (earnings > 0)
                                Positioned(
                                  top: 16,
                                  right: 16,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF059669),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      '+\$${earnings.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
      ),
    );
  }
}
