/// ISIS MARKET — Permission System
///
/// Centralized permission keys and checking.
/// Permissions are represented as string keys (e.g., 'orders.create')
/// rather than hard-coded screen checks. This makes the system easy to extend.
///
/// Reference: PDF Sections 4, 18
library;

/// All permission keys used in ISIS MARKET.
///
/// These keys are stored in the database and checked at both
/// the UI level (hide/show) and the use-case level (enforce).
abstract final class PermissionKeys {
  // Orders
  static const ordersCreate = 'orders.create';
  static const ordersCancel = 'orders.cancel';
  static const ordersRefund = 'orders.refund';
  static const ordersViewAll = 'orders.view_all';
  static const ordersReprint = 'orders.reprint';

  // Discounts
  static const discountsApply = 'discounts.apply';
  static const discountsOverrideLimit = 'discounts.override_limit';

  // Products
  static const productsView = 'products.view';
  static const productsManage = 'products.manage';
  static const productsChangePrice = 'products.change_price';

  // Categories
  static const categoriesManage = 'categories.manage';

  // Staff
  static const staffView = 'staff.view';
  static const staffManage = 'staff.manage';

  // Roles
  static const rolesManage = 'roles.manage';

  // Reports
  static const reportsView = 'reports.view';

  // Inventory
  static const inventoryManage = 'inventory.manage';
  static const inventoryView = 'inventory.view';

  // Activity Logs
  static const activityLogsView = 'activity_logs.view';

  // Backups
  static const backupsCreate = 'backups.create';
  static const backupsRestore = 'backups.restore';

  // Settings
  static const settingsManage = 'settings.manage';

  // Printers
  static const printersManage = 'printers.manage';

  // Devices
  static const devicesManage = 'devices.manage';

  // Shifts
  static const shiftsView = 'shifts.view';
  static const shiftsManage = 'shifts.manage';
  static const shiftsApproveVariance = 'shifts.approve_variance';

  // Tables
  static const tablesManage = 'tables.manage';

  // Kitchen
  static const kitchenView = 'kitchen.view';
  static const kitchenUpdateStatus = 'kitchen.update_status';

  // Cash
  static const cashMovements = 'cash.movements';

  /// All permission keys as a list (useful for seeding).
  static const List<String> all = [
    ordersCreate, ordersCancel, ordersRefund, ordersViewAll, ordersReprint,
    discountsApply, discountsOverrideLimit,
    productsView, productsManage, productsChangePrice,
    categoriesManage,
    staffView, staffManage,
    rolesManage,
    reportsView,
    inventoryManage, inventoryView,
    activityLogsView,
    backupsCreate, backupsRestore,
    settingsManage,
    printersManage,
    devicesManage,
    shiftsView, shiftsManage, shiftsApproveVariance,
    tablesManage,
    kitchenView, kitchenUpdateStatus,
    cashMovements,
  ];

  /// Human-readable descriptions for each permission key.
  static const Map<String, String> descriptions = {
    ordersCreate: 'Create new orders',
    ordersCancel: 'Cancel existing orders',
    ordersRefund: 'Process order refunds',
    ordersViewAll: 'View all orders (not just own)',
    ordersReprint: 'Reprint order receipts',
    discountsApply: 'Apply discounts to orders',
    discountsOverrideLimit: 'Override maximum discount limit',
    productsView: 'View product catalog',
    productsManage: 'Add, edit, and disable products',
    productsChangePrice: 'Change product prices',
    categoriesManage: 'Manage product categories',
    staffView: 'View staff members',
    staffManage: 'Add, edit, disable staff members',
    rolesManage: 'Manage roles and permissions',
    reportsView: 'View sales and analytics reports',
    inventoryManage: 'Manage inventory and stock',
    inventoryView: 'View inventory status',
    activityLogsView: 'View activity audit logs',
    backupsCreate: 'Create database backups',
    backupsRestore: 'Restore database from backup',
    settingsManage: 'Manage restaurant settings',
    printersManage: 'Configure and manage printers',
    devicesManage: 'Manage registered devices',
    shiftsView: 'View shift history',
    shiftsManage: 'Manage shifts',
    shiftsApproveVariance: 'Approve shift cash variance',
    tablesManage: 'Manage restaurant tables',
    kitchenView: 'View kitchen display',
    kitchenUpdateStatus: 'Update kitchen order status',
    cashMovements: 'Record cash in/out movements',
  };

  /// Permission categories for grouping in the UI.
  static const Map<String, List<String>> categories = {
    'Orders': [ordersCreate, ordersCancel, ordersRefund, ordersViewAll, ordersReprint],
    'Discounts': [discountsApply, discountsOverrideLimit],
    'Products': [productsView, productsManage, productsChangePrice],
    'Categories': [categoriesManage],
    'Staff': [staffView, staffManage],
    'Roles': [rolesManage],
    'Reports': [reportsView],
    'Inventory': [inventoryManage, inventoryView],
    'Activity Logs': [activityLogsView],
    'Backups': [backupsCreate, backupsRestore],
    'Settings': [settingsManage],
    'Printers': [printersManage],
    'Devices': [devicesManage],
    'Shifts': [shiftsView, shiftsManage, shiftsApproveVariance],
    'Tables': [tablesManage],
    'Kitchen': [kitchenView, kitchenUpdateStatus],
    'Cash': [cashMovements],
  };
}

/// User roles in ISIS MARKET.
enum UserRole {
  owner('Owner'),
  manager('Manager'),
  cashier('Cashier'),
  kitchen('Kitchen Staff'),
  inventory('Inventory Staff');

  const UserRole(this.displayName);
  final String displayName;

  /// Label shown in staff add/edit UI (owner shown as Partner).
  String get staffPickerLabel =>
      this == UserRole.owner ? 'Partner' : displayName;

  static String badgeLabelForRole(String roleName) {
    if (roleName == UserRole.owner.name) return 'PARTNER';
    return roleName.toUpperCase().replaceAll('_', ' ');
  }

  /// Default permissions for each role (initial seed values).
  /// The owner can customize these through the Roles & Permissions UI.
  List<String> get defaultPermissions => switch (this) {
    UserRole.owner => PermissionKeys.all,
    UserRole.manager => [
      PermissionKeys.ordersCreate,
      PermissionKeys.ordersCancel,
      PermissionKeys.ordersRefund,
      PermissionKeys.ordersViewAll,
      PermissionKeys.ordersReprint,
      PermissionKeys.discountsApply,
      PermissionKeys.discountsOverrideLimit,
      PermissionKeys.productsView,
      PermissionKeys.productsManage,
      PermissionKeys.categoriesManage,
      PermissionKeys.tablesManage,
      PermissionKeys.staffView,
      PermissionKeys.reportsView,
      PermissionKeys.inventoryView,
      PermissionKeys.inventoryManage,
      PermissionKeys.activityLogsView,
      PermissionKeys.shiftsView,
      PermissionKeys.shiftsManage,
      PermissionKeys.kitchenView,
      PermissionKeys.kitchenUpdateStatus,
      PermissionKeys.cashMovements,
    ],
    UserRole.cashier => [
      PermissionKeys.ordersCreate,
      PermissionKeys.productsView,
      PermissionKeys.discountsApply,
      PermissionKeys.cashMovements,
    ],
    UserRole.kitchen => [
      PermissionKeys.kitchenView,
      PermissionKeys.kitchenUpdateStatus,
    ],
    UserRole.inventory => [
      PermissionKeys.inventoryManage,
      PermissionKeys.inventoryView,
      PermissionKeys.productsView,
    ],
  };
}
