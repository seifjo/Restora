import 'dart:async';

import 'package:flutter/material.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/screens/order_detail_screen.dart';
import 'package:restora_customer/services/order_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/utils/format.dart';
import 'package:restora_customer/widgets/app_state_view.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  final _orders = OrderService();
  List<CustomerOrder> _list = [];
  bool _loading = true;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final list = await _orders.fetchMyOrders();
      if (!mounted) return;
      setState(() {
        _list = list;
        _loading = false;
        _error = null;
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
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: kLightScaffold,
      appBar: AppBar(title: Text(l10n.yourOrders)),
      body: RefreshIndicator(
        onRefresh: () => _load(),
        child: _buildBody(l10n),
      ),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading && _list.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 120),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }

    if (_error != null && _list.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          AppStateView.error(
            message: _error!,
            onAction: () => _load(),
          ),
        ],
      );
    }

    if (_list.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          AppStateView.empty(
            title: l10n.t('No orders yet', 'لا توجد طلبات بعد'),
            message: l10n.t(
              'Browse restaurants and place your first order.',
              'اتفرج على المطاعم واعمل أول طلب ليك.',
            ),
            icon: Icons.receipt_long_outlined,
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount: _list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final o = _list[i];
        return Card(
          child: ListTile(
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => OrderDetailScreen(orderId: o.id),
                ),
              );
            },
            title: Text(
              l10n.t('Order ${o.shortTag}', 'طلب ${o.shortTag}'),
            ),
            subtitle: Text(
              '${l10n.orderStatus(o.status)} • ${formatDateTime(o.createdAt)}',
            ),
            trailing: Text(
              formatMoney(o.total),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        );
      },
    );
  }
}
