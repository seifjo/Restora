/// ISIS MARKET — Shift Closing Screen
///
/// Displays shift summary and requires closing cash count.
/// Calculates variance and records the shift close.
///
/// Reference: PDF Section 11
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/shift_dao.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/storage/secure_storage_service.dart';
import 'package:isis_market/features/cashier/presentation/screens/cashier_pos_screen.dart';

class ShiftClosingScreen extends ConsumerStatefulWidget {
  const ShiftClosingScreen({super.key, this.shiftId});

  /// When set (owner/manager closing another cashier's shift), load this shift.
  final String? shiftId;

  @override
  ConsumerState<ShiftClosingScreen> createState() =>
      _ShiftClosingScreenState();
}

class _ShiftClosingScreenState extends ConsumerState<ShiftClosingScreen> {
  final _closingCashController = TextEditingController();
  final _varianceReasonController = TextEditingController();
  bool _isLoading = false;
  String? _errorMessage;
  Shift? _shift;
  Map<String, dynamic>? _summary;
  bool _closingAsManager = false;

  @override
  void initState() {
    super.initState();
    _loadShiftData();
  }

  @override
  void dispose() {
    _closingCashController.dispose();
    _varianceReasonController.dispose();
    super.dispose();
  }

  Future<void> _loadShiftData() async {
    try {
      final authState = ref.read(authStateProvider);
      if (authState is! Authenticated) return;

      final db = ref.read(appDatabaseProvider);
      final shiftDao = ShiftDao(db);

      Shift? shift;
      if (widget.shiftId != null && widget.shiftId!.isNotEmpty) {
        shift = await shiftDao.getShiftById(widget.shiftId!);
        _closingAsManager = true;
      } else {
        final deviceId =
            await ref.read(secureStorageProvider).getOrCreateDeviceId();
        shift = await shiftDao.getActiveShift(authState.userId, deviceId);
      }

      if (shift == null) {
        if (mounted) {
          context.go(
            _closingAsManager ? AppRoutes.ownerShifts : AppRoutes.cashierShift,
          );
        }
        return;
      }

      // Only open/active shifts can be closed.
      if (shift.status != 'open' && shift.status != 'active') {
        if (mounted) {
          setState(() => _errorMessage = 'This shift is already closed.');
        }
        return;
      }

      final summary = await shiftDao.getShiftSummary(shift.id);

      if (mounted) {
        setState(() {
          _shift = shift;
          _summary = summary;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
            () => _errorMessage = 'Failed to load shift data: $e');
      }
    }
  }

  double get _expectedCash {
    if (_shift == null || _summary == null) return 0;
    return _shift!.openingCash +
        (_summary!['cash_sales'] as double? ?? 0) +
        (_summary!['cash_in'] as double? ?? 0) -
        (_summary!['cash_out'] as double? ?? 0);
  }

  double get _closingCash =>
      double.tryParse(_closingCashController.text) ?? 0;

  double get _variance => _closingCash - _expectedCash;

  Future<void> _closeShift() async {
    if (_closingCashController.text.trim().isEmpty) {
      setState(
          () => _errorMessage = 'Please count and enter closing cash.');
      return;
    }

    // Require variance reason if significant
    if (_variance.abs() > 1.0 &&
        _varianceReasonController.text.trim().isEmpty) {
      setState(() => _errorMessage =
          'Cash variance detected. Please provide a reason.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final db = ref.read(appDatabaseProvider);
      final shiftDao = ShiftDao(db);

      await shiftDao.closeShift(
        shiftId: _shift!.id,
        closingCash: _closingCash,
        expectedCash: _expectedCash,
        cashVariance: _variance,
        totalSales: (_summary?['total_sales'] as double?) ?? 0,
        totalOrders: (_summary?['total_orders'] as int?) ?? 0,
        totalCashSales: (_summary?['cash_sales'] as double?) ?? 0,
        totalCardSales: (_summary?['card_sales'] as double?) ?? 0,
        totalWalletSales: (_summary?['wallet_sales'] as double?) ?? 0,
        totalOtherSales: 0,
        totalDiscounts: (_summary?['total_discounts'] as double?) ?? 0,
        totalRefunds: 0,
        totalCancellations: (_summary?['total_cancellations'] as int?) ?? 0,
        totalCashIn: (_summary?['cash_in'] as double?) ?? 0,
        totalCashOut: (_summary?['cash_out'] as double?) ?? 0,
        varianceReason: _varianceReasonController.text.trim().isEmpty
            ? null
            : _varianceReasonController.text.trim(),
      );

      AppLogger.instance.info(
        'Shift ${_shift!.id} closed. '
        'Expected: \$$_expectedCash, Actual: \$$_closingCash, '
        'Variance: \$$_variance',
        tag: 'ShiftClosing',
      );

      if (mounted) {
        ref.read(activeShiftProvider.notifier).state = null;
        if (_closingAsManager) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Shift closed successfully',
                  style: TextStyle(fontFamily: 'Inter')),
              backgroundColor: AppTheme.success,
              behavior: SnackBarBehavior.floating,
            ),
          );
          context.go(AppRoutes.ownerShifts);
        } else {
          await _showClosedOptions();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to close shift: $e';
        });
      }
    }
  }

  Future<void> _showClosedOptions() async {
    if (!mounted) return;

    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          title: const Text(
            'Shift Closed',
            style: TextStyle(
              fontFamily: 'Inter',
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
          content: const Text(
            'Your shift was closed successfully. Open a new shift or sign out.',
            style: TextStyle(
              fontFamily: 'Inter',
              color: AppTheme.textSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop('logout'),
              child: const Text(
                'Sign Out',
                style: TextStyle(
                  fontFamily: 'Inter',
                  color: AppTheme.error,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop('open'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.success,
                foregroundColor: Colors.white,
              ),
              child: const Text(
                'Open New Shift',
                style: TextStyle(fontFamily: 'Inter'),
              ),
            ),
          ],
        );
      },
    );

    if (!mounted) return;

    if (choice == 'logout') {
      await ref.read(authStateProvider.notifier).logout();
      return;
    }

    context.go(AppRoutes.cashierShift);
  }

  @override
  Widget build(BuildContext context) {
    if (_shift == null) {
      return const Scaffold(
        backgroundColor: AppTheme.scaffoldBg,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Column(
        children: [
          // Back button row
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textPrimary),
                tooltip: 'Back',
                onPressed: () => context.go(
                  _closingAsManager
                      ? AppRoutes.ownerShifts
                      : AppRoutes.cashierPos,
                ),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Container(
          width: 560,
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: AppTheme.surfaceBg,
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            border: Border.all(color: AppTheme.borderColor),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.3),
                blurRadius: 40,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppTheme.warning, Color(0xFFE65100)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(Icons.lock_clock_rounded,
                        size: 32, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Close Shift',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 24),

                // Shift summary
                _SummaryRow('Opening Cash',
                    '\$${_shift!.openingCash.toStringAsFixed(2)}'),
                _SummaryRow(
                    'Total Sales',
                    '\$${(_summary?['total_sales'] as double? ?? 0).toStringAsFixed(2)}'),
                _SummaryRow(
                    'Cash Sales',
                    '\$${(_summary?['cash_sales'] as double? ?? 0).toStringAsFixed(2)}'),
                _SummaryRow(
                    'Card Sales',
                    '\$${(_summary?['card_sales'] as double? ?? 0).toStringAsFixed(2)}'),
                _SummaryRow(
                    'Cash In',
                    '\$${(_summary?['cash_in'] as double? ?? 0).toStringAsFixed(2)}'),
                _SummaryRow(
                    'Cash Out',
                    '\$${(_summary?['cash_out'] as double? ?? 0).toStringAsFixed(2)}'),
                _SummaryRow(
                    'Total Orders',
                    '${_summary?['total_orders'] ?? 0}'),

                const SizedBox(height: 8),
                const Divider(color: AppTheme.borderColor),
                const SizedBox(height: 8),

                _SummaryRow('Expected Cash',
                    '\$${_expectedCash.toStringAsFixed(2)}',
                    isBold: true),

                const SizedBox(height: 24),

                // Closing cash input
                const Text(
                  'Closing Cash Count',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _closingCashController,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                  ],
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
                    hintText: '0.00',
                    prefixIcon: const Padding(
                      padding: EdgeInsets.only(left: 16, top: 8),
                      child: Text('\$',
                          style: TextStyle(
                              fontSize: 20, color: AppTheme.textSecondary)),
                    ),
                    filled: true,
                    fillColor: AppTheme.inputBg,
                    border: OutlineInputBorder(
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusMd),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusMd),
                      borderSide:
                          const BorderSide(color: AppTheme.borderColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusMd),
                      borderSide: const BorderSide(
                          color: AppTheme.primaryColor, width: 2),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 16),

                // Variance display
                if (_closingCash > 0) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _variance.abs() < 1.0
                          ? AppTheme.success.withValues(alpha: 0.1)
                          : AppTheme.error.withValues(alpha: 0.1),
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Variance',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: _variance.abs() < 1.0
                                ? AppTheme.success
                                : AppTheme.error,
                          ),
                        ),
                        Text(
                          '${_variance >= 0 ? '+' : ''}\$${_variance.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: _variance.abs() < 1.0
                                ? AppTheme.success
                                : AppTheme.error,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Variance reason
                if (_variance.abs() > 1.0) ...[
                  const Text(
                    'Variance Reason *',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _varianceReasonController,
                    maxLines: 2,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      color: AppTheme.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Explain the cash variance...',
                      filled: true,
                      fillColor: AppTheme.inputBg,
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                        borderSide:
                            const BorderSide(color: AppTheme.borderColor),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Error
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

                // Close shift button
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _closeShift,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.warning,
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
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.lock_rounded, size: 20),
                              SizedBox(width: 8),
                              Text('Close Shift',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  )),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: TextButton(
                    onPressed: () => context.go(
                      _closingAsManager
                          ? AppRoutes.ownerShifts
                          : AppRoutes.cashierPos,
                    ),
                    child: const Text('Cancel',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          color: AppTheme.textTertiary,
                        )),
                  ),
                ),
              ],
            ),
          ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow(this.label, this.value, {this.isBold = false});
  final String label;
  final String value;
  final bool isBold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: isBold ? 15 : 14,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w400,
              color:
                  isBold ? AppTheme.textPrimary : AppTheme.textSecondary,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: isBold ? 16 : 14,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
              color: AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
