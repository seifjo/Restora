import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/screens/cart_screen.dart';
import 'package:restora_customer/screens/home_screen.dart';
import 'package:restora_customer/screens/orders_screen.dart';
import 'package:restora_customer/screens/profile_screen.dart';
import 'package:restora_customer/services/cart_service.dart';
import 'package:restora_customer/widgets/visual_widgets.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartService>();
    final l10n = AppLocalizations.of(context);
    final pages = [
      const HomeScreen(),
      const OrdersScreen(),
      const ProfileScreen(),
    ];

    return Scaffold(
      backgroundColor: kLightScaffold,
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(
            icon: NavTextDestination(label: l10n.navHome, selected: _index == 0),
            selectedIcon: NavTextDestination(label: l10n.navHome, selected: true),
            label: '',
          ),
          NavigationDestination(
            icon: NavTextDestination(label: l10n.navOrders, selected: _index == 1),
            selectedIcon: NavTextDestination(label: l10n.navOrders, selected: true),
            label: '',
          ),
          NavigationDestination(
            icon: NavTextDestination(label: l10n.navProfile, selected: _index == 2),
            selectedIcon: NavTextDestination(label: l10n.navProfile, selected: true),
            label: '',
          ),
        ],
      ),
      floatingActionButton: _index == 0 || cart.isEmpty
          ? null
          : FloatingActionButton.extended(
              backgroundColor: kPrimaryColor,
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CartScreen()),
                );
              },
              label: Text('${l10n.cart} · ${cart.itemCount}'),
            ),
    );
  }
}
