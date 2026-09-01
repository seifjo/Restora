/// ISIS MARKET — Product Management Screen (Owner)
///
/// Full CRUD for products: list, add, edit, toggle active/available.
/// Filterable by category with search.
///
/// Reference: PDF Section 8
library;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/product_dao.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/logging/activity_logger.dart';
import 'package:isis_market/core/storage/image_upload_service.dart';
import 'package:isis_market/core/sync/cloud_sync_service.dart';
import 'package:isis_market/features/cashier/presentation/widgets/category_tabs.dart';
import 'package:isis_market/features/cashier/presentation/widgets/product_grid.dart';
import 'package:isis_market/features/owner/presentation/screens/category_management_screen.dart';
import 'package:uuid/uuid.dart';

/// Provider for all products with search + category filter.
final ownerProductsProvider = FutureProvider<List<Product>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];

  final search = ref.watch(productSearchProvider);
  final categoryId = ref.watch(productCategoryFilterProvider);

  final db = ref.watch(appDatabaseProvider);
  final dao = ProductDao(db);
  final restaurantId = authState.restaurantId;

  List<Product> products;
  if (search != null && search.isNotEmpty) {
    products = await dao.searchProductsForManagement(
      restaurantId,
      search,
      categoryId: categoryId,
    );
  } else if (categoryId != null) {
    products = await dao.getProductsByCategoryForManagement(categoryId);
  } else {
    products = await dao.getProductsForManagement(restaurantId);
  }
  return products;
});

/// Search query state.
final productSearchProvider = StateProvider<String?>((ref) => null);

/// Category filter for product list (null = all).
final productCategoryFilterProvider = StateProvider<String?>((ref) => null);

class ProductManagementScreen extends ConsumerWidget {
  const ProductManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productsAsync = ref.watch(ownerProductsProvider);
    final categoriesAsync = ref.watch(categoriesManageProvider);
    final categoryFilter = ref.watch(productCategoryFilterProvider);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textPrimary),
                  tooltip: 'Back',
                  onPressed: () => context.go(AppRoutes.ownerDashboard),
                ),
                const SizedBox(width: 8),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Products',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Manage your product catalog',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                // Category filter
                SizedBox(
                  width: 180,
                  height: 40,
                  child: categoriesAsync.when(
                    data: (cats) => DropdownButtonFormField<String?>(
                      initialValue: categoryFilter,
                      dropdownColor: AppTheme.surfaceBg,
                      decoration: InputDecoration(
                        hintText: 'All categories',
                        filled: true,
                        fillColor: AppTheme.surfaceBg,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 12),
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusSm),
                          borderSide:
                              const BorderSide(color: AppTheme.borderColor),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusSm),
                          borderSide:
                              const BorderSide(color: AppTheme.borderColor),
                        ),
                      ),
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: AppTheme.textPrimary,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('All categories'),
                        ),
                        ...cats.map((c) => DropdownMenuItem<String?>(
                              value: c.id,
                              child: Text(c.name),
                            )),
                      ],
                      onChanged: (v) => ref
                          .read(productCategoryFilterProvider.notifier)
                          .state = v,
                    ),
                    loading: () => const SizedBox.shrink(),
                    error: (_, __) => const SizedBox.shrink(),
                  ),
                ),
                const SizedBox(width: 12),
                // Search
                SizedBox(
                  width: 280,
                  height: 40,
                  child: TextField(
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      color: AppTheme.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search products...',
                      prefixIcon: const Icon(Icons.search_rounded,
                          color: AppTheme.textTertiary, size: 20),
                      filled: true,
                      fillColor: AppTheme.surfaceBg,
                      contentPadding: const EdgeInsets.symmetric(vertical: 0),
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                        borderSide:
                            const BorderSide(color: AppTheme.borderColor),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                        borderSide:
                            const BorderSide(color: AppTheme.borderColor),
                      ),
                    ),
                    onChanged: (value) {
                      ref.read(productSearchProvider.notifier).state =
                          value.isEmpty ? null : value;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                // Add Product
                SizedBox(
                  height: 40,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text(
                      'Add Product',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryColor,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                      ),
                      elevation: 0,
                    ),
                    onPressed: () => _showProductDialog(context, ref),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Product table
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: AppTheme.surfaceBg,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  border: Border.all(color: AppTheme.borderColor),
                ),
                child: productsAsync.when(
                  data: (products) {
                    if (products.isEmpty) {
                      return const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.inventory_2_outlined,
                                size: 56, color: AppTheme.textTertiary),
                            SizedBox(height: 12),
                            Text('No products yet',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 16,
                                  color: AppTheme.textTertiary,
                                )),
                          ],
                        ),
                      );
                    }

                    return _ProductDataTable(products: products);
                  },
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(
                    child: Text('Error: $e',
                        style: const TextStyle(color: AppTheme.error)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showProductDialog(BuildContext context, WidgetRef ref,
      {Product? existing}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ProductFormDialog(existing: existing),
    );
  }
}

// ---------------------------------------------------------------------------
// Product Data Table
// ---------------------------------------------------------------------------

class _ProductDataTable extends ConsumerWidget {
  const _ProductDataTable({required this.products});
  final List<Product> products;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoriesManageProvider).valueOrNull ?? [];
    final categoryNames = {
      for (final c in categories) c.id: c.name,
    };

    return SingleChildScrollView(
      child: DataTable(
        headingRowColor: WidgetStateProperty.all(
          AppTheme.primaryColor.withValues(alpha: 0.05),
        ),
        dataRowMinHeight: 56,
        dataRowMaxHeight: 56,
        columnSpacing: 24,
        columns: const [
          DataColumn(label: Text('Product', style: _headerStyle)),
          DataColumn(label: Text('Category', style: _headerStyle)),
          DataColumn(
              label: Text('Price', style: _headerStyle), numeric: true),
          DataColumn(label: Text('Status', style: _headerStyle)),
          DataColumn(label: Text('Actions', style: _headerStyle)),
        ],
        rows: products.map((p) {
          return DataRow(cells: [
            // Product name + image
            DataCell(Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: p.imageUrl != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(p.imageUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Icon(
                                  Icons.fastfood_rounded,
                                  size: 18,
                                  color: AppTheme.primaryColor)),
                        )
                      : const Icon(Icons.fastfood_rounded,
                          size: 18, color: AppTheme.primaryColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      if (p.sku != null)
                        Text(
                          p.sku!,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            color: AppTheme.textTertiary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            )),
            // Category
            DataCell(Text(
              categoryNames[p.categoryId] ?? p.categoryId,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                color: AppTheme.textSecondary,
              ),
            )),
            // Price
            DataCell(Text(
              '\$${p.price.toStringAsFixed(2)}',
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            )),
            // Status
            DataCell(_StatusBadge(
              isActive: p.isActive,
              isAvailable: p.isAvailable,
            )),
            // Actions
            DataCell(Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded,
                      size: 18, color: AppTheme.error),
                  tooltip: 'Delete',
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        backgroundColor: AppTheme.surfaceBg,
                        title: const Text('Delete product?',
                            style: TextStyle(color: AppTheme.textPrimary)),
                        content: Text(
                          'Permanently delete "${p.name}" from the catalog?\n'
                          'Past orders keep the product name on their receipts.',
                          style: const TextStyle(color: AppTheme.textSecondary),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.error),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Delete'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true) return;
                    final db = ref.read(appDatabaseProvider);
                    final dao = ProductDao(db);
                    await dao.deleteProduct(p.id);
                    try {
                      await CloudSyncService(db).deleteProductRemote(p.id);
                    } catch (_) {}
                    await ref.read(activityLoggerProvider).log(
                          action: 'DELETE',
                          entityType: 'product',
                          entityId: p.id,
                          description: 'Permanently deleted product: ${p.name}',
                        );
                    ref.invalidate(ownerProductsProvider);
                    ref.invalidate(productsProvider);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                            content: Text('"${p.name}" permanently deleted')),
                      );
                    }
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.edit_rounded,
                      size: 18, color: AppTheme.textSecondary),
                  tooltip: 'Edit',
                  onPressed: () {
                    showDialog(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => _ProductFormDialog(existing: p),
                    );
                  },
                ),
                IconButton(
                  icon: Icon(
                    p.isActive
                        ? Icons.toggle_on_rounded
                        : Icons.toggle_off_rounded,
                    size: 28,
                    color: p.isActive ? AppTheme.success : AppTheme.textTertiary,
                  ),
                  tooltip: p.isActive ? 'Disable' : 'Enable',
                  onPressed: () async {
                    final db = ref.read(appDatabaseProvider);
                    final dao = ProductDao(db);
                    await dao.toggleProductActive(p.id, !p.isActive);
                    ref.invalidate(ownerProductsProvider);
                  },
                ),
              ],
            )),
          ]);
        }).toList(),
      ),
    );
  }

  static const _headerStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: AppTheme.textTertiary,
    letterSpacing: 0.5,
  );
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.isActive, required this.isAvailable});
  final bool isActive;
  final bool isAvailable;

  @override
  Widget build(BuildContext context) {
    final label = !isActive
        ? 'Disabled'
        : isAvailable
            ? 'Active'
            : 'Unavailable';
    final color = !isActive
        ? AppTheme.textTertiary
        : isAvailable
            ? AppTheme.success
            : AppTheme.warning;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Product Form Dialog (Add / Edit)
// ---------------------------------------------------------------------------

class _ProductFormDialog extends ConsumerStatefulWidget {
  const _ProductFormDialog({this.existing});
  final Product? existing;

  @override
  ConsumerState<_ProductFormDialog> createState() =>
      _ProductFormDialogState();
}

class _ProductFormDialogState extends ConsumerState<_ProductFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late final TextEditingController _descController;
  late final TextEditingController _skuController;
  late final TextEditingController _stockController;
  String? _selectedCategoryId;
  String? _imageUrl;
  bool _isActive = true;
  bool _trackInventory = false;
  bool _isLoading = false;
  String? _errorMessage;

  /// Fixed for the lifetime of the form so an image picked before saving is
  /// uploaded under the same id the product is then created with. Generating
  /// one id per use left the photo orphaned under a path no product owned.
  final String _newProductId = const Uuid().v4();

  String get _productId => widget.existing?.id ?? _newProductId;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _nameController =
        TextEditingController(text: widget.existing?.name ?? '');
    _priceController = TextEditingController(
        text: widget.existing?.price.toStringAsFixed(2) ?? '');
    _descController =
        TextEditingController(text: widget.existing?.description ?? '');
    _skuController =
        TextEditingController(text: widget.existing?.sku ?? '');
    _stockController = TextEditingController(
        text: (widget.existing?.stockQuantity ?? 0).toStringAsFixed(0));
    _selectedCategoryId = widget.existing?.categoryId;
    _imageUrl = widget.existing?.imageUrl;
    _isActive = widget.existing?.isActive ?? true;
    _trackInventory = widget.existing?.trackInventory ?? false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureCatalog();
    });
  }

  Future<void> _pickImage() async {
    final upload = ref.read(imageUploadServiceProvider);
    final picked = await upload.pickImage();
    if (picked == null) return;

    setState(() => _isLoading = true);
    try {
      final auth = ref.read(authStateProvider);
      if (auth is! Authenticated) return;
      final productId = _productId;
      final url = await upload.uploadProductImage(
        restaurantId: auth.restaurantId,
        productId: productId,
        bytes: picked.bytes,
        extension: picked.extension,
      );
      if (url != null) setState(() => _imageUrl = url);
    } catch (e) {
      setState(() => _errorMessage = 'Image upload failed: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _ensureCatalog() async {
    final authState = ref.read(authStateProvider);
    if (authState is! Authenticated) return;
    final db = ref.read(appDatabaseProvider);
    await ProductDao(db).ensureDefaultCatalog(authState.restaurantId);
    if (!mounted) return;
    ref.invalidate(categoriesManageProvider);
    ref.invalidate(categoriesProvider);
  }

  Future<void> _quickAddCategory(BuildContext context) async {
    final nameController = TextEditingController();
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceBg,
        title: const Text(
          'New Category',
          style: TextStyle(
            fontFamily: 'Inter',
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        ),
        content: TextField(
          controller: nameController,
          autofocus: true,
          style: const TextStyle(
            fontFamily: 'Inter',
            color: AppTheme.textPrimary,
          ),
          decoration: InputDecoration(
            hintText: 'Category name',
            filled: true,
            fillColor: AppTheme.inputBg,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            ),
          ),
          onSubmitted: (value) => Navigator.pop(ctx, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.pop(ctx, nameController.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryColor,
              foregroundColor: Colors.white,
            ),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (created == null || created.isEmpty) return;

    final authState = ref.read(authStateProvider);
    if (authState is! Authenticated) return;
    final db = ref.read(appDatabaseProvider);
    final id = const Uuid().v4();
    await ProductDao(db).insertCategory(CategoriesCompanion.insert(
      id: id,
      restaurantId: authState.restaurantId,
      name: created,
      color: const Value('#E8A838'),
    ));
    ref.invalidate(categoriesManageProvider);
    ref.invalidate(categoriesProvider);
    setState(() => _selectedCategoryId = id);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _descController.dispose();
    _skuController.dispose();
    _stockController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    final priceText = _priceController.text.trim();

    if (name.isEmpty) {
      setState(() => _errorMessage = 'Product name is required.');
      return;
    }
    if (priceText.isEmpty || double.tryParse(priceText) == null) {
      setState(() => _errorMessage = 'Valid price is required.');
      return;
    }
    if (_selectedCategoryId == null) {
      setState(() => _errorMessage = 'Please select a category.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final authState = ref.read(authStateProvider);
      if (authState is! Authenticated) return;

      final db = ref.read(appDatabaseProvider);
      final dao = ProductDao(db);
      final price = double.parse(priceText);
      final productId = _productId;
      final imageUrl = _imageUrl;

      if (_isEditing) {
        await dao.updateProduct(ProductsCompanion(
          id: Value(productId),
          name: Value(name),
          price: Value(price),
          categoryId: Value(_selectedCategoryId!),
          imageUrl: Value(imageUrl),
          description: Value(_descController.text.trim().isEmpty
              ? null
              : _descController.text.trim()),
          sku: Value(_skuController.text.trim().isEmpty
              ? null
              : _skuController.text.trim()),
          isActive: Value(_isActive),
          trackInventory: Value(_trackInventory),
          stockQuantity: Value(
              double.tryParse(_stockController.text.trim()) ?? 0),
        ));
      } else {
        await dao.insertProduct(ProductsCompanion.insert(
          id: productId,
          restaurantId: authState.restaurantId,
          categoryId: _selectedCategoryId!,
          name: name,
          price: price,
          imageUrl: Value(imageUrl),
          description: Value(_descController.text.trim().isEmpty
              ? null
              : _descController.text.trim()),
          sku: Value(_skuController.text.trim().isEmpty
              ? null
              : _skuController.text.trim()),
          isActive: Value(_isActive),
          trackInventory: Value(_trackInventory),
          stockQuantity: Value(
              double.tryParse(_stockController.text.trim()) ?? 0),
        ));
      }

      await ref.read(activityLoggerProvider).log(
            action: _isEditing ? 'UPDATE' : 'CREATE',
            entityType: 'product',
            entityId: productId,
            description:
                '${_isEditing ? 'Updated' : 'Created'} product: $name',
          );

      AppLogger.instance.info(
        '${_isEditing ? 'Updated' : 'Created'} product: $name',
        tag: 'ProductManagement',
      );

      try {
        await CloudSyncService(db).syncCatalog(authState.restaurantId);
      } catch (e) {
        AppLogger.instance.warning(
          'Product saved locally; catalog cloud sync failed: $e',
          tag: 'ProductManagement',
        );
      }

      ref.invalidate(ownerProductsProvider);
      ref.invalidate(productsProvider);
      ref.invalidate(categoriesProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppTheme.surfaceBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(28),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Text(
                    _isEditing ? 'Edit Product' : 'Add Product',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded,
                        color: AppTheme.textTertiary),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Product image
              Center(
                child: GestureDetector(
                  onTap: _isLoading ? null : _pickImage,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      color: AppTheme.inputBg,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      border: Border.all(color: AppTheme.borderColor),
                      image: _imageUrl != null
                          ? DecorationImage(
                              image: NetworkImage(_imageUrl!),
                              fit: BoxFit.cover,
                            )
                          : null,
                    ),
                    child: _imageUrl == null
                        ? const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_a_photo_rounded,
                                  color: AppTheme.textTertiary, size: 32),
                              SizedBox(height: 6),
                              Text('Add photo',
                                  style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 12,
                                      color: AppTheme.textTertiary)),
                            ],
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 20),

              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withValues(alpha: 0.1),
                    borderRadius:
                        BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: Text(_errorMessage!,
                      style: const TextStyle(
                          color: AppTheme.error, fontSize: 13)),
                ),
                const SizedBox(height: 16),
              ],

              // Name
              _buildLabel('Product Name *'),
              const SizedBox(height: 6),
              _buildTextField(_nameController, 'Enter product name'),
              const SizedBox(height: 16),

              // Price + SKU row
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildLabel('Price *'),
                        const SizedBox(height: 6),
                        _buildTextField(_priceController, '0.00',
                            isNumber: true),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildLabel('SKU'),
                        const SizedBox(height: 6),
                        _buildTextField(_skuController, 'Optional'),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Category dropdown
              Row(
                children: [
                  Expanded(child: _buildLabel('Category *')),
                  TextButton.icon(
                    onPressed: () => _quickAddCategory(context),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('New category'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.primaryColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Consumer(
                builder: (context, ref, _) {
                  final catsAsync = ref.watch(categoriesManageProvider);
                  return catsAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ),
                    error: (e, _) => Text(
                      'Failed to load categories: $e',
                      style: const TextStyle(
                          color: AppTheme.error, fontSize: 13),
                    ),
                    data: (allCats) {
                      final cats =
                          allCats.where((c) => c.isActive).toList();
                      if (cats.isEmpty) {
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.inputBg,
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm),
                            border: Border.all(color: AppTheme.borderColor),
                          ),
                          child: const Text(
                            'No categories yet. Tap “New category” above, then try again.',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        );
                      }

                      final selectedId = cats.any(
                              (c) => c.id == _selectedCategoryId)
                          ? _selectedCategoryId
                          : null;

                      return DropdownButtonFormField<String>(
                        key: ValueKey(
                            '${cats.map((c) => c.id).join()}-$selectedId'),
                        initialValue: selectedId,
                        dropdownColor: AppTheme.surfaceBg,
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: AppTheme.inputBg,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm),
                            borderSide: const BorderSide(
                                color: AppTheme.borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm),
                            borderSide: const BorderSide(
                                color: AppTheme.borderColor),
                          ),
                        ),
                        hint: const Text('Select category',
                            style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                color: AppTheme.textTertiary)),
                        style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            color: AppTheme.textPrimary),
                        items: cats
                            .map((c) => DropdownMenuItem(
                                  value: c.id,
                                  child: Text(c.name),
                                ))
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _selectedCategoryId = v),
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 16),

              // Description
              _buildLabel('Description'),
              const SizedBox(height: 6),
              _buildTextField(_descController, 'Optional description',
                  maxLines: 3),
              const SizedBox(height: 16),

              // Toggles
              Row(
                children: [
                  Expanded(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Active',
                          style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 14,
                              color: AppTheme.textPrimary)),
                      value: _isActive,
                      onChanged: (v) => setState(() => _isActive = v),
                      activeTrackColor: AppTheme.success,
                    ),
                  ),
                  Expanded(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Track Inventory',
                          style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 14,
                              color: AppTheme.textPrimary)),
                      value: _trackInventory,
                      onChanged: (v) =>
                          setState(() => _trackInventory = v),
                      activeTrackColor: AppTheme.primaryColor,
                    ),
                  ),
                ],
              ),
              if (_trackInventory) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _stockController,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  style: const TextStyle(
                      fontFamily: 'Inter', color: AppTheme.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Stock quantity',
                    filled: true,
                    fillColor: AppTheme.inputBg,
                    border: OutlineInputBorder(
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusSm),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),

              // Save
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusMd),
                    ),
                    elevation: 0,
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.5, color: Colors.white),
                        )
                      : Text(
                          _isEditing ? 'Save Changes' : 'Create Product',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppTheme.textSecondary,
      ),
    );
  }

  Widget _buildTextField(TextEditingController controller, String hint,
      {bool isNumber = false, int maxLines = 1}) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: isNumber
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      inputFormatters:
          isNumber ? [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))] : null,
      style: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 14,
        color: AppTheme.textPrimary,
      ),
      decoration: InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: AppTheme.inputBg,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          borderSide: const BorderSide(color: AppTheme.borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          borderSide: const BorderSide(color: AppTheme.borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          borderSide:
              const BorderSide(color: AppTheme.primaryColor, width: 2),
        ),
      ),
    );
  }
}
