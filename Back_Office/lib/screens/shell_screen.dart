import 'package:flutter/material.dart';

import '../boc_service.dart';
import '../config.dart';
import '../theme.dart';
import 'customers_screen.dart';
import 'documents_screen.dart';
import 'merchants_screen.dart';
import 'orders_screen.dart';
import 'overview_screen.dart';
import 'riders_screen.dart';

enum BocSection {
  overview('overview', 'Overview', Icons.dashboard_outlined),
  customers('customers', 'Customers', Icons.people_alt_outlined),
  orders('orders', 'Orders', Icons.receipt_long_outlined),
  riders('riders', 'Riders', Icons.delivery_dining_outlined),
  merchants('merchants', 'Merchants', Icons.storefront_outlined),
  documents('documents', 'Rider documents', Icons.badge_outlined);

  const BocSection(this.id, this.label, this.icon);
  final String id;
  final String label;
  final IconData icon;
}

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key, required this.onSignedOut});

  final VoidCallback onSignedOut;

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  BocSection _section = BocSection.overview;

  // Sections keep their filters and scroll position while the user moves
  // between them, so an IndexedStack rather than a swap.
  final Map<BocSection, Widget> _built = {};

  void _go(BocSection section) {
    if (_section == section) return;
    setState(() => _section = section);
  }

  Widget _screenFor(BocSection section) {
    return _built.putIfAbsent(section, () {
      switch (section) {
        case BocSection.overview:
          return OverviewScreen(onJump: (id) {
            final target = BocSection.values.firstWhere(
              (s) => s.id == id,
              orElse: () => BocSection.overview,
            );
            _go(target);
          });
        case BocSection.customers:
          return const CustomersScreen();
        case BocSection.orders:
          return const OrdersScreen();
        case BocSection.riders:
          return const RidersScreen();
        case BocSection.merchants:
          return const MerchantsScreen();
        case BocSection.documents:
          return const DocumentsScreen();
      }
    });
  }

  Future<void> _signOut() async {
    await BocService.instance.signOut();
    if (!mounted) return;
    widget.onSignedOut();
  }

  @override
  Widget build(BuildContext context) {
    final sections = BocSection.values;
    return Scaffold(
      body: Column(
        children: [
          _topBar(),
          Expanded(
            child: Row(
              children: [
                _navRail(sections),
                const VerticalDivider(width: 1),
                Expanded(
                  child: Container(
                    color: BocTheme.surface,
                    child: IndexedStack(
                      index: sections.indexOf(_section),
                      children: [
                        for (final section in sections)
                          // Only the visited sections are real; the rest stay
                          // empty until first opened.
                          _built.containsKey(section) || section == _section
                              ? _screenFor(section)
                              : const SizedBox.shrink(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topBar() {
    final identity = BocService.instance.identity;
    return Container(
      height: 56,
      color: BocTheme.chrome,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          const Icon(Icons.storage_rounded, color: Colors.white, size: 20),
          const SizedBox(width: 10),
          Text(
            appName,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const Spacer(),
          if (identity != null) ...[
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  identity.displayName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  identity.roleLabel,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(width: 12),
          ],
          IconButton(
            tooltip: 'Sign out',
            onPressed: _signOut,
            icon: const Icon(Icons.logout, color: Colors.white70, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _navRail(List<BocSection> sections) {
    return Container(
      width: 200,
      color: BocTheme.canvas,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 4, 8, 10),
            child: Text(
              'RECORDS',
              style: TextStyle(
                fontSize: 10.5,
                letterSpacing: 1,
                fontWeight: FontWeight.w700,
                color: BocTheme.muted,
              ),
            ),
          ),
          for (final section in sections) _navButton(section),
        ],
      ),
    );
  }

  Widget _navButton(BocSection section) {
    final selected = _section == section;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? BocTheme.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _go(section),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            child: Row(
              children: [
                Icon(
                  section.icon,
                  size: 18,
                  color: selected ? Colors.white : BocTheme.muted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    section.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? Colors.white : BocTheme.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
