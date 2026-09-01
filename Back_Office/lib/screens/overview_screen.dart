import 'package:flutter/material.dart';

import '../boc_service.dart';
import '../config.dart';
import '../theme.dart';
import '../widgets/ui.dart';

class OverviewScreen extends StatefulWidget {
  const OverviewScreen({super.key, this.onJump});

  /// Lets a tile send the user to the section it summarises.
  final void Function(String section)? onJump;

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  Map<String, dynamic> _counts = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final counts = await BocService.instance.overview();
      if (!mounted) return;
      setState(() {
        _counts = counts;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyError(e);
      });
    }
  }

  int _n(String key) => (_counts[key] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }
    if (_error != null) {
      return MessageBox(
        icon: Icons.cloud_off,
        title: 'Could not load the overview',
        detail: _error,
        onRetry: _load,
      );
    }

    final identity = BocService.instance.identity;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Welcome, ${identity?.displayName ?? 'colleague'}',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      identity?.roleLabel ?? '',
                      style: const TextStyle(
                        color: BocTheme.muted,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Refresh'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _tile('Customers', _n('customers'),
                  '${_n('customers_blocked')} not active', 'customers',
                  Icons.people_alt_outlined),
              _tile('Orders', _n('orders'), '${_n('orders_today')} today',
                  'orders', Icons.receipt_long_outlined),
              _tile('Riders', _n('riders'), '${_n('riders_online')} online',
                  'riders', Icons.delivery_dining_outlined),
              _tile('Merchants', _n('merchants'),
                  '${_n('merchants_active')} active', 'merchants',
                  Icons.storefront_outlined),
              _tile(
                'Documents to review',
                _n('documents_pending'),
                _n('documents_pending') == 0
                    ? 'Nothing waiting'
                    : 'Waiting for a decision',
                'documents',
                Icons.badge_outlined,
                highlight: _n('documents_pending') > 0,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tile(
    String label,
    int value,
    String detail,
    String section,
    IconData icon, {
    bool highlight = false,
  }) {
    final accent = highlight ? BocTheme.warning : BocTheme.primary;
    return SizedBox(
      width: 260,
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: widget.onJump == null ? null : () => widget.onJump!(section),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 18, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: BocTheme.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '$value',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    color: highlight ? accent : BocTheme.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: const TextStyle(fontSize: 12, color: BocTheme.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
