import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:restora_rider/screens/documents_screen.dart';
import 'package:restora_rider/screens/wallet_tab.dart';
import 'package:restora_rider/services/order_report_service.dart';
import 'package:restora_rider/services/rider_document_service.dart';
import 'package:restora_rider/services/rider_wallet_service.dart';
import 'package:restora_rider/session.dart';
import 'package:restora_rider/utils/app_errors.dart';

class ProfileTab extends StatefulWidget {
  const ProfileTab({
    super.key,
    required this.onChanged,
    required this.onSignedOut,
  });

  final VoidCallback onChanged;
  final VoidCallback onSignedOut;

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  bool _saving = false;
  bool _signingOut = false;
  String? _message;
  String? _error;

  final _wallet = RiderWalletService();
  final _reports = OrderReportService();
  final _documentService = RiderDocumentService();

  Map<String, RiderDocument> _docs = {};
  bool _loadingDocs = true;

  RiderWalletSummary? _summary;
  RiderWorkStats? _stats;
  List<OrderReport> _myReports = const [];
  bool _loadingStats = true;

  Map<String, dynamic> get _rider => RiderSession.instance.rider;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: (_rider['name'] as String?) ?? '');
    _phoneCtrl = TextEditingController(text: (_rider['phone'] as String?) ?? '');
    _loadStats();
    _loadDocuments();
  }

  Future<void> _loadDocuments() async {
    final id = RiderSession.instance.riderId;
    if (id == null) {
      if (mounted) setState(() => _loadingDocs = false);
      return;
    }
    try {
      final docs = await _documentService.current(id);
      if (!mounted) return;
      setState(() {
        _docs = docs;
        _loadingDocs = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingDocs = false);
    }
  }

  /// Stats are supporting detail — a failure here must not break the profile
  /// form, so each piece degrades independently.
  Future<void> _loadStats() async {
    final id = RiderSession.instance.riderId;
    if (id == null) {
      setState(() => _loadingStats = false);
      return;
    }
    RiderWalletSummary? summary;
    RiderWorkStats? stats;
    var reports = const <OrderReport>[];
    try {
      summary = await _wallet.fetchSummary(id);
    } catch (_) {
      summary = null;
    }
    try {
      stats = await _wallet.fetchWorkStats(riderId: id);
    } catch (_) {
      stats = null;
    }
    try {
      reports = await _reports.list(riderId: id, limit: 20);
    } catch (_) {
      reports = const [];
    }

    if (!mounted) return;
    setState(() {
      _summary = summary;
      _stats = stats;
      _myReports = reports;
      _loadingStats = false;
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Name is required');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _message = null;
    });
    try {
      await RiderSession.instance.updateProfile(
        name: name,
        phone: _phoneCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = 'Profile saved';
      });
      widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyAppError(e);
      });
    }
  }

  Future<void> _signOut() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'You can sign back in later with your Rider ID. Make sure you copied it first.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Sign out')),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _signingOut = true);
    await RiderSession.instance.signOut();
    if (!mounted) return;
    widget.onSignedOut();
  }

  @override
  Widget build(BuildContext context) {
    final id = RiderSession.instance.riderId ?? '';
    final status = (_rider['status'] as String?) ?? 'UNASSIGNED';
    final online = _rider['is_online'] == true;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile & settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Account',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  const Text('Rider ID (keep this safe)',
                      style: TextStyle(color: Colors.white54, fontSize: 12)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          id,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF2DD4BF),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: id));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Rider ID copied')),
                          );
                        },
                        icon: const Icon(Icons.copy),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      Chip(label: Text(status)),
                      Chip(
                        avatar: Icon(Icons.circle,
                            size: 10,
                            color: online ? Colors.greenAccent : Colors.grey),
                        label: Text(online ? 'Online' : 'Offline'),
                      ),
                    ],
                  ),
                  if (_rider['restaurant_id'] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Restaurant linked',
                        style: TextStyle(
                            color: Colors.green.shade300, fontSize: 13),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _earningsCard(),
          const SizedBox(height: 16),
          _workCard(),
          if (_myReports.isNotEmpty) ...[
            const SizedBox(height: 16),
            _reportsCard(),
          ],
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Edit profile',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Display name',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!,
                        style: const TextStyle(color: Colors.redAccent)),
                  ],
                  if (_message != null) ...[
                    const SizedBox(height: 10),
                    Text(_message!,
                        style: const TextStyle(color: Colors.greenAccent)),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save changes'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _documentsCard(),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('About Delivra'),
                  subtitle: const Text(
                      'Use your Rider ID to sign in again after reinstalling.'),
                  onTap: () {
                    showAboutDialog(
                      context: context,
                      applicationName: 'Delivra',
                      applicationVersion: '1.0.0',
                      children: const [
                        Text(
                          'Your Rider ID is permanent. Managers assign you to a restaurant; going online lets you receive delivery orders.',
                        ),
                      ],
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.logout, color: Colors.redAccent),
                  title: const Text('Sign out',
                      style: TextStyle(color: Colors.redAccent)),
                  subtitle: const Text('Clears this device — use Rider ID to return'),
                  onTap: _signingOut ? null : _signOut,
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Earnings, payouts and pending balance
  // -------------------------------------------------------------------------
  /// Entry point to the document checklist, summarising where verification
  /// stands so a rider does not have to open it to find out.
  Widget _documentsCard() {
    final docs = _docs.values.toList();
    final rejected = docs.where((d) => d.isRejected).length;
    final pending = docs.where((d) => d.isPending).length;
    final approved = docs.where((d) => d.isApproved).length;

    final (Color color, String subtitle) = switch (0) {
      _ when _loadingDocs => (Colors.white54, 'Checking…'),
      _ when rejected > 0 => (
          Colors.redAccent,
          '$rejected document${rejected == 1 ? '' : 's'} rejected — send again',
        ),
      _ when pending > 0 => (
          Colors.amberAccent,
          '$pending waiting for review',
        ),
      _ when approved > 0 => (
          Colors.greenAccent,
          '$approved approved',
        ),
      _ => (Colors.white54, 'Licence, ID cards and personal photo'),
    };

    return Card(
      child: ListTile(
        leading: Icon(Icons.badge_outlined, color: color),
        title: const Text('My documents'),
        subtitle: Text(subtitle, style: TextStyle(color: color, fontSize: 12.5)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const DocumentsScreen()),
          );
          await _loadDocuments();
        },
      ),
    );
  }

  Widget _earningsCard() {
    final money = NumberFormat.currency(symbol: '\$');
    final summary = _summary;
    final pending = summary?.pendingPayout ?? 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Earnings & payouts',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const WalletTab()),
                  ),
                  child: const Text('Manage'),
                ),
              ],
            ),
            if (_loadingStats)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (summary == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  'Balance unavailable right now.',
                  style: TextStyle(color: Colors.white38, fontSize: 13),
                ),
              )
            else ...[
              const SizedBox(height: 10),
              Text(
                money.format(summary.available),
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  color: _kAccentTeal,
                ),
              ),
              const Text(
                'Available to withdraw',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _StatBox(
                      label: 'Wallet total',
                      value: money.format(summary.balance),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatBox(
                      label: 'Held for payout',
                      value: money.format(pending),
                      highlight: pending > 0,
                    ),
                  ),
                ],
              ),
              if (pending > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    '${money.format(pending)} is reserved by payout requests '
                    'under review.',
                    style: const TextStyle(fontSize: 12, color: Colors.white54),
                  ),
                ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const WalletTab()),
                ),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: const Text('Request a payout'),
                style: FilledButton.styleFrom(
                  backgroundColor: _kAccentTeal,
                  foregroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(44),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Days worked
  // -------------------------------------------------------------------------
  Widget _workCard() {
    final stats = _stats;
    final money = NumberFormat.currency(symbol: '\$');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Your work',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            if (_loadingStats)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (stats == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  'Work history unavailable right now.',
                  style: TextStyle(color: Colors.white38, fontSize: 13),
                ),
              )
            else ...[
              const SizedBox(height: 4),
              Text(
                'Last ${stats.windowDays} days',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _StatBox(
                      label: 'Days worked',
                      value: '${stats.daysWorked}',
                      highlight: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatBox(
                      label: 'Deliveries',
                      value: '${stats.deliveries}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _StatBox(
                      label: 'Earned',
                      value: money.format(stats.earnings),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatBox(
                      label: 'Avg / day',
                      value: stats.avgPerDay.toStringAsFixed(1),
                    ),
                  ),
                ],
              ),
              if (stats.memberSince != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Riding with Restora since '
                    '${DateFormat('MMMM y').format(stats.memberSince!.toLocal())}.',
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const WalletTab()),
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(42),
                ),
                child: const Text('See day by day'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Reports the rider filed
  // -------------------------------------------------------------------------
  Widget _reportsCard() {
    final open = _myReports.where((r) => r.isOpen).length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'My reports',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                if (open > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.orange.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$open open',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.orangeAccent,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Problems you reported on deliveries.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 12),
            for (final report in _myReports.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      report.isOpen
                          ? Icons.pending_outlined
                          : Icons.check_circle_outline,
                      size: 16,
                      color: report.isOpen
                          ? Colors.orangeAccent
                          : _kAccentTeal,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            report.orderNumber != null
                                ? '#${report.orderNumber} · ${report.categoryLabel}'
                                : report.categoryLabel,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${report.statusLabel} · '
                            '${DateFormat('d MMM').format(report.createdAt.toLocal())}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Colors.white54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const _kAccentTeal = Color(0xFF2DD4BF);

class _StatBox extends StatelessWidget {
  const _StatBox({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: highlight
            ? Border.all(color: _kAccentTeal.withValues(alpha: 0.4))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.white54),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}
