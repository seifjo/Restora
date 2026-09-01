import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:restora_rider/services/rider_wallet_service.dart';
import 'package:restora_rider/session.dart';
import 'package:restora_rider/utils/app_errors.dart';
import 'package:restora_rider/widgets/app_state_view.dart';

const _kAccent = Color(0xFF2DD4BF);
const _kCardDark = Color(0xFF151C24);

class WalletTab extends StatefulWidget {
  const WalletTab({super.key});

  @override
  State<WalletTab> createState() => _WalletTabState();
}

class _WalletTabState extends State<WalletTab>
    with SingleTickerProviderStateMixin {
  final _wallet = RiderWalletService();

  late final TabController _tabs;

  RiderWalletSummary? _summary;
  List<Map<String, dynamic>> _transactions = const [];
  List<PayoutRequest> _payouts = const [];
  RiderWorkStats? _stats;

  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = RiderSession.instance.riderId;
    if (id == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Balance is the critical piece; the rest is supporting detail, so a
      // failure in one panel should not blank the whole screen.
      final summary = await _wallet.fetchSummary(id);
      final results = await Future.wait([
        _wallet.fetchTransactions(riderId: id).catchError(
              (_) => <Map<String, dynamic>>[],
            ),
        _wallet.fetchPayoutHistory(riderId: id).catchError(
              (_) => <PayoutRequest>[],
            ),
      ]);
      RiderWorkStats? stats;
      try {
        stats = await _wallet.fetchWorkStats(riderId: id);
      } catch (_) {
        stats = null;
      }

      if (!mounted) return;
      setState(() {
        _summary = summary;
        _transactions = results[0] as List<Map<String, dynamic>>;
        _payouts = results[1] as List<PayoutRequest>;
        _stats = stats;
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

  Future<void> _openPayoutSheet() async {
    final id = RiderSession.instance.riderId;
    final summary = _summary;
    if (id == null || summary == null) return;

    final draft = await showModalBottomSheet<_PayoutDraft>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _PayoutSheet(available: summary.available),
    );
    if (draft == null || !mounted) return;

    try {
      await _wallet.requestPayout(
        riderId: id,
        amount: draft.amount,
        paymentMethod: draft.method.key,
        paymentDetails: draft.reference.isEmpty
            ? const {}
            : {'reference': draft.reference, 'method': draft.method.key},
        notes: draft.notes.isEmpty ? null : draft.notes,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Payout of \$${draft.amount.toStringAsFixed(2)} requested.',
          ),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyAppError(e))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Earnings & payouts'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: _kAccent,
          indicatorColor: _kAccent,
          tabs: const [
            Tab(text: 'Balance'),
            Tab(text: 'Payouts'),
            Tab(text: 'Workdays'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? AppStateView.error(message: _error!, onAction: _load)
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _balanceTab(),
                    _payoutsTab(),
                    _workdaysTab(),
                  ],
                ),
    );
  }

  // -------------------------------------------------------------------------
  // Balance
  // -------------------------------------------------------------------------
  Widget _balanceTab() {
    final summary = _summary;
    final money = NumberFormat.currency(symbol: '\$');
    final pending = summary?.pendingPayout ?? 0;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF10333A), Color(0xFF12212B)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _kAccent.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Available to withdraw',
                  style: TextStyle(color: Colors.white60, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Text(
                  money.format(summary?.available ?? 0),
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    color: _kAccent,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _MiniStat(
                        label: 'Wallet total',
                        value: money.format(summary?.balance ?? 0),
                        icon: Icons.account_balance_wallet_outlined,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MiniStat(
                        label: 'Held for payout',
                        value: money.format(pending),
                        icon: Icons.hourglass_bottom_rounded,
                        highlight: pending > 0,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (pending > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline,
                      color: Colors.orangeAccent, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${money.format(pending)} is reserved by payout requests '
                      'still being reviewed. It becomes available again if a '
                      'request is rejected.',
                      style: const TextStyle(fontSize: 12.5, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: (_summary?.available ?? 0) <= 0 ? null : _openPayoutSheet,
            icon: const Icon(Icons.payments_outlined),
            label: Text(
              (_summary?.available ?? 0) <= 0
                  ? 'Nothing available yet'
                  : 'Request a payout',
            ),
            style: FilledButton.styleFrom(
              backgroundColor: _kAccent,
              foregroundColor: Colors.black,
              minimumSize: const Size.fromHeight(50),
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'Recent transactions',
            style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white54),
          ),
          const SizedBox(height: 8),
          if (_transactions.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No transactions yet. Complete deliveries to earn.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white38),
              ),
            )
          else
            ..._transactions.map(_txnTile),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _txnTile(Map<String, dynamic> txn) {
    final type = txn['transaction_type'] as String? ?? '';
    final amount = (txn['amount'] as num?)?.toDouble() ?? 0;
    final isCredit = type == 'earning' || type == 'credit' || type == 'refund';
    final created = txn['created_at'] != null
        ? DateFormat('MMM d · HH:mm')
            .format(DateTime.parse(txn['created_at'] as String).toLocal())
        : '';
    final desc = txn['description'] as String? ?? type;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          isCredit ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
          color: isCredit ? _kAccent : Colors.orangeAccent,
        ),
        title: Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(created, style: const TextStyle(fontSize: 12)),
        trailing: Text(
          '${isCredit ? '+' : '-'}\$${amount.toStringAsFixed(2)}',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: isCredit ? _kAccent : Colors.orangeAccent,
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Payout history
  // -------------------------------------------------------------------------
  Widget _payoutsTab() {
    final money = NumberFormat.currency(symbol: '\$');

    if (_payouts.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            const SizedBox(height: 40),
            const AppStateView.empty(
              title: 'No payout requests yet',
              message:
                  'When you have an available balance you can request a '
                  'payout and track it here.',
              icon: Icons.payments_outlined,
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: FilledButton(
                onPressed:
                    (_summary?.available ?? 0) <= 0 ? null : _openPayoutSheet,
                style: FilledButton.styleFrom(
                  backgroundColor: _kAccent,
                  foregroundColor: Colors.black,
                ),
                child: const Text('Request a payout'),
              ),
            ),
          ],
        ),
      );
    }

    final totalPaid = _payouts
        .where((p) => p.status == 'paid')
        .fold<double>(0, (sum, p) => sum + p.amount);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: _MiniStat(
                  label: 'Total paid out',
                  value: money.format(totalPaid),
                  icon: Icons.check_circle_outline,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniStat(
                  label: 'In review',
                  value: '${_payouts.where((p) => p.isPending).length}',
                  icon: Icons.pending_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          for (final payout in _payouts) _payoutTile(payout, money),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _payoutTile(PayoutRequest payout, NumberFormat money) {
    final color = switch (payout.status) {
      'paid' => _kAccent,
      'approved' => Colors.lightBlueAccent,
      'rejected' => Colors.redAccent,
      _ => Colors.orangeAccent,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _kCardDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                money.format(payout.amount),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  payout.statusLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${PayoutMethod.labelFor(payout.paymentMethod)} · '
            'Requested ${DateFormat('d MMM y').format(payout.createdAt.toLocal())}',
            style: const TextStyle(fontSize: 12, color: Colors.white54),
          ),
          if (payout.processedAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                'Processed '
                '${DateFormat('d MMM y · HH:mm').format(payout.processedAt!.toLocal())}',
                style: const TextStyle(fontSize: 12, color: Colors.white54),
              ),
            ),
          if (payout.riderNotes != null && payout.riderNotes!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Your note: ${payout.riderNotes}',
                style: const TextStyle(fontSize: 12.5, height: 1.35),
              ),
            ),
          if (payout.adminNotes != null && payout.adminNotes!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.admin_panel_settings_outlined,
                      size: 15, color: color),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      payout.adminNotes!,
                      style: const TextStyle(fontSize: 12.5, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Workdays
  // -------------------------------------------------------------------------
  Widget _workdaysTab() {
    final stats = _stats;
    final money = NumberFormat.currency(symbol: '\$');

    if (stats == null) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: const [
            SizedBox(height: 40),
            AppStateView.empty(
              title: 'Work history unavailable',
              message: 'Pull down to try loading your workdays again.',
              icon: Icons.calendar_month_outlined,
            ),
          ],
        ),
      );
    }

    final maxDeliveries = stats.daily.isEmpty
        ? 1
        : stats.daily.map((d) => d.deliveries).reduce((a, b) => a > b ? a : b);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Last ${stats.windowDays} days',
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MiniStat(
                  label: 'Days worked',
                  value: '${stats.daysWorked}',
                  icon: Icons.event_available_outlined,
                  highlight: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniStat(
                  label: 'Deliveries',
                  value: '${stats.deliveries}',
                  icon: Icons.local_shipping_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MiniStat(
                  label: 'Earned',
                  value: money.format(stats.earnings),
                  icon: Icons.savings_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniStat(
                  label: 'Avg / day',
                  value: stats.avgPerDay.toStringAsFixed(1),
                  icon: Icons.trending_up_rounded,
                ),
              ),
            ],
          ),
          if (stats.bestDay != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _kAccent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.emoji_events_outlined,
                      color: _kAccent, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Best day: ${DateFormat('d MMM y').format(stats.bestDay!)} '
                      'with ${stats.bestDayDeliveries} deliveries.',
                      style: const TextStyle(fontSize: 12.5, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (stats.memberSince != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Riding with Restora since '
                '${DateFormat('MMMM y').format(stats.memberSince!.toLocal())}.',
                style: const TextStyle(color: Colors.white54, fontSize: 12.5),
              ),
            ),
          const SizedBox(height: 22),
          const Text(
            'Day by day',
            style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white54),
          ),
          const SizedBox(height: 10),
          if (stats.daily.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No deliveries completed in this period.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white38),
              ),
            )
          else
            for (final day in stats.daily)
              _DayRow(day: day, maxDeliveries: maxDeliveries, money: money),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.icon,
    this.highlight = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: highlight
            ? Border.all(color: _kAccent.withValues(alpha: 0.4))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: Colors.white54),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 11, color: Colors.white54),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}

/// One workday with a proportional bar so busy days stand out at a glance.
class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.day,
    required this.maxDeliveries,
    required this.money,
  });

  final RiderWorkDay day;
  final int maxDeliveries;
  final NumberFormat money;

  @override
  Widget build(BuildContext context) {
    final fraction = maxDeliveries == 0
        ? 0.0
        : (day.deliveries / maxDeliveries).clamp(0.05, 1.0);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 84,
                child: Text(
                  DateFormat('EEE d MMM').format(day.day),
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: fraction,
                    minHeight: 8,
                    backgroundColor: Colors.white.withValues(alpha: 0.06),
                    valueColor: const AlwaysStoppedAnimation(_kAccent),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 76,
                child: Text(
                  '${day.deliveries} · ${money.format(day.earnings)}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white70),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PayoutDraft {
  const _PayoutDraft({
    required this.amount,
    required this.method,
    required this.reference,
    required this.notes,
  });

  final double amount;
  final PayoutMethod method;
  final String reference;
  final String notes;
}

class _PayoutSheet extends StatefulWidget {
  const _PayoutSheet({required this.available});

  final double available;

  @override
  State<_PayoutSheet> createState() => _PayoutSheetState();
}

class _PayoutSheetState extends State<_PayoutSheet> {
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _notes = TextEditingController();

  PayoutMethod _method = PayoutMethod.all.first;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter a valid amount.');
      return;
    }
    if (amount > widget.available) {
      setState(() => _error =
          'You can withdraw up to \$${widget.available.toStringAsFixed(2)}.');
      return;
    }
    // Cash pickup needs no account reference; the others do.
    if (_method.key != 'cash' && _reference.text.trim().length < 4) {
      setState(() => _error = 'Enter your ${_method.fieldLabel.toLowerCase()}.');
      return;
    }

    Navigator.pop(
      context,
      _PayoutDraft(
        amount: amount,
        method: _method,
        reference: _reference.text.trim(),
        notes: _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final money = NumberFormat.currency(symbol: '\$');

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 22,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Request a payout',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Available: ${money.format(widget.available)}',
              style: const TextStyle(color: Colors.white54, fontSize: 13),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '\$ ',
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => _amount.text =
                    widget.available.toStringAsFixed(2),
                child: const Text('Withdraw everything'),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Pay me with',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: _method.key,
              onChanged: (key) => setState(() {
                _method = PayoutMethod.all.firstWhere((m) => m.key == key);
                _error = null;
              }),
              child: Column(
                children: [
                  for (final method in PayoutMethod.all)
                    RadioListTile<String>(
                      value: method.key,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        method.label,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _reference,
              decoration: InputDecoration(
                labelText: _method.fieldLabel,
                hintText: _method.hint,
                prefixIcon: const Icon(Icons.account_balance_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(
                labelText: 'Note for the manager (optional)',
                prefixIcon: Icon(Icons.notes_outlined),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                backgroundColor: _kAccent,
                foregroundColor: Colors.black,
                minimumSize: const Size.fromHeight(50),
              ),
              child: const Text('Submit request'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Your manager reviews payout requests. The amount stays '
              'reserved until the request is paid or rejected.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: Colors.white38),
            ),
          ],
        ),
      ),
    );
  }
}
