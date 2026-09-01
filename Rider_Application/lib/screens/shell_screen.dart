import 'package:flutter/material.dart';
import 'package:restora_rider/screens/history_tab.dart';
import 'package:restora_rider/screens/home_tab.dart';
import 'package:restora_rider/screens/support_tab.dart';
import 'package:restora_rider/screens/wallet_tab.dart';
import 'package:restora_rider/screens/profile_tab.dart';
import 'package:restora_rider/services/rider_location_service.dart';
import 'package:restora_rider/session.dart';

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key, required this.onSignedOut});
  final VoidCallback onSignedOut;

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _index = 0;
  late final HomeTab _home;
  late final HistoryTab _history;
  late final WalletTab _wallet;
  late final SupportTab _support;
  late final ProfileTab _profile;

  @override
  void initState() {
    super.initState();
    _home = HomeTab(onShellHint: () {
      if (mounted) setState(() {});
      _syncLocationTracking();
    });
    _history = const HistoryTab();
    _wallet = const WalletTab();
    _support = const SupportTab();
    _profile = ProfileTab(
      onChanged: () {
        if (mounted) setState(() {});
        _syncLocationTracking();
      },
      onSignedOut: widget.onSignedOut,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncLocationTracking());
  }

  Future<void> _syncLocationTracking() async {
    final online = RiderSession.instance.rider['is_online'] == true;
    if (!online) {
      await RiderLocationService.instance.stop();
      return;
    }
    await RiderLocationService.instance.start();
  }

  @override
  void dispose() {
    RiderLocationService.instance.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final online = RiderSession.instance.rider['is_online'] == true;

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [_home, _history, _wallet, _support, _profile],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.local_shipping_outlined),
            selectedIcon: const Icon(Icons.local_shipping),
            label: online ? 'Online' : 'Home',
          ),
          const NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'Delivered',
          ),
          const NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Wallet',
          ),
          const NavigationDestination(
            icon: Icon(Icons.support_agent_outlined),
            selectedIcon: Icon(Icons.support_agent),
            label: 'Support',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
