/// ISIS MARKET — Owner dashboard sidebar navigation.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/auth/restaurant_service.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/permissions/permission_keys.dart';
import 'package:isis_market/features/kitchen/presentation/screens/kitchen_display_screen.dart';

class OwnerSidebar extends ConsumerWidget {
  const OwnerSidebar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).uri.path;
    final auth = ref.watch(authStateProvider);
    final restaurantAsync = ref.watch(currentRestaurantProvider);
    final userName = auth is Authenticated ? auth.displayName : 'Owner';
    final restaurantName = restaurantAsync.valueOrNull?.name ??
        (auth is Authenticated ? auth.restaurantName : null) ??
        'Restaurant';

    return Container(
      width: 260,
      color: const Color(0xFF141724),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.storefront_rounded,
                        color: AppTheme.primaryColor, size: 22),
                    const SizedBox(width: 10),
                    Text(
                      AppConfig.appName.toUpperCase(),
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  restaurantName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primaryColor,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  userName,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
                Text(
                  (auth is Authenticated && auth.role == UserRole.inventory)
                      ? 'Inventory Dashboard'
                      : 'Owner Dashboard',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    color: AppTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFF2A2E3F), height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
              children: [
                _NavItem(
                  icon: Icons.dashboard_rounded,
                  label: 'Overview',
                  route: AppRoutes.ownerDashboard,
                  selected: location == AppRoutes.ownerDashboard,
                ),
                _NavItem(
                  icon: Icons.kitchen_rounded,
                  label: 'Kitchen display',
                  route: AppRoutes.ownerKitchen,
                  selected: location == AppRoutes.ownerKitchen,
                  badgeCount: ref.watch(pendingKitchenOrderCountProvider),
                ),
                _NavItem(
                  icon: Icons.receipt_long_rounded,
                  label: 'Orders',
                  route: AppRoutes.ownerOrders,
                  selected: location.startsWith(AppRoutes.ownerOrders),
                ),
                _NavItem(
                  icon: Icons.fastfood_rounded,
                  label: 'Products',
                  route: AppRoutes.ownerProducts,
                  selected: location.startsWith(AppRoutes.ownerProducts),
                ),
                _NavItem(
                  icon: Icons.category_rounded,
                  label: 'Categories',
                  route: AppRoutes.ownerCategories,
                  selected: location.startsWith(AppRoutes.ownerCategories),
                ),
                _NavItem(
                  icon: Icons.tune_rounded,
                  label: 'Modifiers',
                  route: AppRoutes.ownerModifiers,
                  selected: location.startsWith(AppRoutes.ownerModifiers),
                ),
                _NavItem(
                  icon: Icons.table_restaurant_rounded,
                  label: 'Tables',
                  route: AppRoutes.ownerTables,
                  selected: location.startsWith(AppRoutes.ownerTables),
                ),
                _NavItem(
                  icon: Icons.delivery_dining_rounded,
                  label: 'Riders',
                  route: AppRoutes.ownerRiders,
                  selected: location.startsWith(AppRoutes.ownerRiders),
                ),
                _NavItem(
                  icon: Icons.inventory_2_rounded,
                  label: 'Inventory',
                  route: AppRoutes.ownerInventory,
                  selected: location.startsWith(AppRoutes.ownerInventory),
                ),
                _NavItem(
                  icon: Icons.local_shipping_rounded,
                  label: 'Suppliers',
                  route: AppRoutes.ownerSuppliers,
                  selected: location.startsWith(AppRoutes.ownerSuppliers),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 16, 12, 8),
                  child: Text(
                    'TEAM',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textTertiary,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                _NavItem(
                  icon: Icons.people_rounded,
                  label: 'Staff',
                  route: AppRoutes.ownerStaff,
                  selected: location.startsWith(AppRoutes.ownerStaff),
                ),
                _NavItem(
                  icon: Icons.admin_panel_settings_rounded,
                  label: 'Roles',
                  route: AppRoutes.ownerRoles,
                  selected: location.startsWith(AppRoutes.ownerRoles),
                ),
                _NavItem(
                  icon: Icons.schedule_rounded,
                  label: 'Shifts',
                  route: AppRoutes.ownerShifts,
                  selected: location.startsWith(AppRoutes.ownerShifts),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 16, 12, 8),
                  child: Text(
                    'CUSTOMER APP',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textTertiary,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                _NavItem(
                  icon: Icons.delivery_dining_outlined,
                  label: 'Delivery profile',
                  route: AppRoutes.ownerDeliveryProfile,
                  selected: location.startsWith(AppRoutes.ownerDeliveryProfile),
                ),
                _NavItem(
                  icon: Icons.local_offer_outlined,
                  label: 'Coupons',
                  route: AppRoutes.ownerCoupons,
                  selected: location.startsWith(AppRoutes.ownerCoupons),
                ),
                _NavItem(
                  icon: Icons.payments_outlined,
                  label: 'Driver commission',
                  route: AppRoutes.ownerCommission,
                  selected: location.startsWith(AppRoutes.ownerCommission),
                ),
                _NavItem(
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'Rider payouts',
                  route: AppRoutes.ownerPayouts,
                  selected: location.startsWith(AppRoutes.ownerPayouts),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 16, 12, 8),
                  child: Text(
                    'INSIGHTS',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textTertiary,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                _NavItem(
                  icon: Icons.analytics_rounded,
                  label: 'Reports',
                  route: AppRoutes.ownerReports,
                  selected: location.startsWith(AppRoutes.ownerReports),
                ),
                _NavItem(
                  icon: Icons.history_rounded,
                  label: 'Activity Log',
                  route: AppRoutes.ownerActivityLog,
                  selected: location.startsWith(AppRoutes.ownerActivityLog),
                ),
                _NavItem(
                  icon: Icons.settings_rounded,
                  label: 'Settings',
                  route: AppRoutes.ownerSettings,
                  selected: location.startsWith(AppRoutes.ownerSettings),
                ),
                _NavItem(
                  icon: Icons.support_agent_rounded,
                  label: 'Support',
                  route: AppRoutes.ownerSupport,
                  selected: location.startsWith(AppRoutes.ownerSupport),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFF2A2E3F), height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.logout_rounded,
                  color: AppTheme.error, size: 20),
              title: const Text(
                'Sign out',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.error,
                ),
              ),
              onTap: () => ref.read(authStateProvider.notifier).logout(),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.route,
    required this.selected,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final String route;
  final bool selected;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected
            ? AppTheme.primaryColor.withValues(alpha: 0.15)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => context.go(route),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: selected ? AppTheme.primaryColor : AppTheme.textSecondary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? Colors.white : AppTheme.textSecondary,
                    ),
                  ),
                ),
                if (badgeCount > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.warning,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$badgeCount',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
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
