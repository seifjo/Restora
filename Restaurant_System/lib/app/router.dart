/// ISIS MARKET — Application Router
///
/// GoRouter configuration with authentication guards,
/// role-based redirection, and structured route hierarchy.
///
/// Reference: PDF Section 3 — User Interface Plan
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/permissions/permission_keys.dart';
import 'package:isis_market/features/authentication/presentation/screens/login_screen.dart';
import 'package:isis_market/features/cashier/presentation/screens/cashier_pos_screen.dart';
import 'package:isis_market/features/kitchen/presentation/screens/kitchen_display_screen.dart';
import 'package:isis_market/features/orders/presentation/screens/order_history_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/owner_dashboard_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/product_management_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/category_management_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/reports_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/rider_management_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/activity_logs_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/inventory_dashboard_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/modifier_management_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/roles_permissions_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/coupon_management_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/payout_requests_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/commission_settings_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/delivery_profile_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/merchant_support_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/settings_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/staff_management_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/suppliers_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/table_management_screen.dart';
import 'package:isis_market/features/shifts/presentation/screens/shift_history_screen.dart';
import 'package:isis_market/features/shifts/presentation/screens/shift_opening_screen.dart';
import 'package:isis_market/features/shifts/presentation/screens/shift_closing_screen.dart';
import 'package:isis_market/features/owner/presentation/widgets/owner_sidebar.dart';

/// Route path constants.
abstract final class AppRoutes {
  // Authentication
  static const login = '/login';

  // Cashier
  static const cashierShift = '/cashier/shift';
  static const cashierCloseShift = '/cashier/close-shift';
  static const cashierPos = '/cashier/pos';
  static const cashierOrders = '/cashier/orders';
  static const cashierOrderDetail = '/cashier/orders/:id';

  // Kitchen
  static const kitchen = '/kitchen';

  // Owner Dashboard
  static const ownerDashboard = '/owner';
  static const ownerOrders = '/owner/orders';
  static const ownerKitchen = '/owner/kitchen';
  static const ownerOrderDetail = '/owner/orders/:id';
  static const ownerProducts = '/owner/products';
  static const ownerProductEdit = '/owner/products/:id';
  static const ownerCategories = '/owner/categories';
  static const ownerModifiers = '/owner/modifiers';
  static const ownerStaff = '/owner/staff';
  static const ownerStaffDetail = '/owner/staff/:id';
  static const ownerRoles = '/owner/roles';
  static const ownerTables = '/owner/tables';
  static const ownerRiders = '/owner/riders';
  static const ownerShifts = '/owner/shifts';
  static const ownerShiftDetail = '/owner/shifts/:id';
  static const ownerReports = '/owner/reports';
  static const ownerInventory = '/owner/inventory';
  static const ownerSuppliers = '/owner/suppliers';
  static const ownerActivityLog = '/owner/activity-log';
  static const ownerBackups = '/owner/backups';
  static const ownerPrinters = '/owner/printers';
  static const ownerDevices = '/owner/devices';
  static const ownerSettings = '/owner/settings';
  static const ownerCoupons = '/owner/coupons';
  static const ownerDeliveryProfile = '/owner/delivery-profile';
  static const ownerCommission = '/owner/commission';
  static const ownerPayouts = '/owner/payouts';
  static const ownerSupport = '/owner/support';
}

/// GoRouter provider with authentication and role-based redirects.
final routerProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authStateProvider);

  return GoRouter(
    initialLocation: AppRoutes.login,
    debugLogDiagnostics: true,
    redirect: (context, state) {
      final currentPath = state.uri.path;
      final isLoginPage = currentPath == AppRoutes.login;
      final authenticated = authState is Authenticated ? authState : null;

      // Not authenticated → go to login (unless already there)
      if (authenticated == null && !isLoginPage) {
        return AppRoutes.login;
      }

      // Authenticated and on login page → redirect to appropriate home
      if (authenticated != null && isLoginPage) {
        return switch (authenticated.role) {
          UserRole.owner => AppRoutes.ownerDashboard,
          UserRole.manager => AppRoutes.ownerDashboard,
          UserRole.cashier => AppRoutes.cashierShift,
          UserRole.kitchen => AppRoutes.kitchen,
          UserRole.inventory => AppRoutes.ownerInventory,
        };
      }

      // Inventory users must stay in the inventory area.
      // This fixes cases where they land on Owner/Manager dashboard routes.
      if (authenticated != null && authenticated.role == UserRole.inventory) {
        final inventoryPrefix = AppRoutes.ownerInventory; // '/owner/inventory'
        if (!currentPath.startsWith(inventoryPrefix)) {
          return AppRoutes.ownerInventory;
        }
      }

      // Role-based access control for routes
      if (authenticated != null) {
        // Kitchen users cannot access owner/cashier routes
        if (authenticated.role == UserRole.kitchen &&
            !currentPath.startsWith('/kitchen')) {
          return AppRoutes.kitchen;
        }

        // Cashier cannot access owner routes — send them to shift gate first.
        if (authenticated.role == UserRole.cashier &&
            currentPath.startsWith('/owner')) {
          return AppRoutes.cashierShift;
        }
      }

      return null; // No redirect needed
    },
    routes: [
      // Login
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),

      // Cashier Routes
      GoRoute(
        path: AppRoutes.cashierShift,
        builder: (context, state) => const ShiftOpeningScreen(),
      ),
      GoRoute(
        path: AppRoutes.cashierCloseShift,
        builder: (context, state) {
          final shiftId = state.uri.queryParameters['shiftId'];
          return ShiftClosingScreen(shiftId: shiftId);
        },
      ),
      GoRoute(
        path: AppRoutes.cashierPos,
        builder: (context, state) => const CashierPosScreen(),
      ),
      GoRoute(
        path: AppRoutes.cashierOrders,
        builder: (context, state) => const OrderHistoryScreen(),
      ),

      // Kitchen Route
      GoRoute(
        path: AppRoutes.kitchen,
        builder: (context, state) => const KitchenDisplayScreen(),
      ),

      // Owner Dashboard Shell (with sidebar navigation)
      ShellRoute(
        builder: (context, state, child) {
          return _OwnerShell(child: child);
        },
        routes: [
          GoRoute(
            path: AppRoutes.ownerDashboard,
            builder: (context, state) =>
                const OwnerDashboardScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerKitchen,
            builder: (context, state) =>
                const KitchenDisplayScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerOrders,
            builder: (context, state) =>
                const OrderHistoryScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerProducts,
            builder: (context, state) =>
                const ProductManagementScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerCategories,
            builder: (context, state) =>
                const CategoryManagementScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerModifiers,
            builder: (context, state) =>
                const ModifierManagementScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerStaff,
            builder: (context, state) =>
                const StaffManagementScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerRoles,
            builder: (context, state) =>
                const RolesPermissionsScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerTables,
            builder: (context, state) =>
                const TableManagementScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerRiders,
            builder: (context, state) =>
                const RiderManagementScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerShifts,
            builder: (context, state) =>
                const ShiftHistoryScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerReports,
            builder: (context, state) =>
                const ReportsScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerInventory,
            builder: (context, state) =>
                const InventoryDashboardScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerSuppliers,
            builder: (context, state) =>
                const SuppliersScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerActivityLog,
            builder: (context, state) =>
                const ActivityLogsScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerBackups,
            builder: (context, state) =>
                const SettingsScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerPrinters,
            builder: (context, state) =>
                const SettingsScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerDevices,
            builder: (context, state) =>
                const SettingsScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerSettings,
            builder: (context, state) =>
                const SettingsScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerCoupons,
            builder: (context, state) =>
                const CouponManagementScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerDeliveryProfile,
            builder: (context, state) =>
                const DeliveryProfileScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerCommission,
            builder: (context, state) =>
                const CommissionSettingsScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerPayouts,
            builder: (context, state) =>
                const PayoutRequestsScreen(),
          ),
          GoRoute(
            path: AppRoutes.ownerSupport,
            builder: (context, state) =>
                const MerchantSupportScreen(),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Text('Page not found: ${state.uri.path}'),
      ),
    ),
  );
});

// ---------------------------------------------------------------------------
// Owner Shell (Sidebar Layout)
// ---------------------------------------------------------------------------

/// Owner dashboard shell with sidebar navigation.
class _OwnerShell extends StatelessWidget {
  const _OwnerShell({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          const OwnerSidebar(),
          Expanded(child: child),
        ],
      ),
    );
  }
}


