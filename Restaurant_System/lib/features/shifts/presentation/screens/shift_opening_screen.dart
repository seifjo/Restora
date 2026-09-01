/// ISIS MARKET — Shift Opening Screen
///
/// Cashier must open a shift (enter opening cash) before taking orders.
/// This is the mandatory gate between login and the POS screen.
///
/// Reference: PDF Section 5 (Step 2), Section 11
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
import 'package:uuid/uuid.dart';

class ShiftOpeningScreen extends ConsumerStatefulWidget {
  const ShiftOpeningScreen({super.key});

  @override
  ConsumerState<ShiftOpeningScreen> createState() => _ShiftOpeningScreenState();
}

class _ShiftOpeningScreenState extends ConsumerState<ShiftOpeningScreen> {
  final _cashController = TextEditingController();
  final _cashFocusNode = FocusNode();
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    // Always start on the opening-cash form after login.
    // Never auto-skip into POS from a leftover open shift.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(activeShiftProvider.notifier).state = null;
      _cashFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _cashController.dispose();
    _cashFocusNode.dispose();
    super.dispose();
  }

  Future<void> _openShift() async {
    final cashText = _cashController.text.trim();
    if (cashText.isEmpty) {
      setState(() => _errorMessage = 'Please enter the opening cash amount.');
      return;
    }

    final openingCash = double.tryParse(cashText);
    if (openingCash == null || openingCash < 0) {
      setState(() => _errorMessage = 'Please enter a valid amount.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final authState = ref.read(authStateProvider);
      if (authState is! Authenticated) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Not authenticated. Please login again.';
        });
        return;
      }

      final db = ref.read(appDatabaseProvider);
      final shiftDao = ShiftDao(db);
      final deviceId = await ref
          .read(secureStorageProvider)
          .getOrCreateDeviceId();

      // Close leftover open shifts so login always requires opening cash again.
      await shiftDao.forceCloseOpenShifts(
        cashierId: authState.userId,
        deviceId: deviceId,
      );

      final shiftId = const Uuid().v4();

      await shiftDao.openShift(
        ShiftsCompanion.insert(
          id: shiftId,
          restaurantId: authState.restaurantId,
          cashierId: authState.userId,
          deviceId: deviceId,
          openingCash: openingCash,
        ),
      );

      AppLogger.instance.info(
        'Shift opened: $shiftId with cash: $openingCash',
        tag: 'ShiftOpening',
      );

      if (mounted) {
        ref.read(activeShiftProvider.notifier).state = shiftId;
        context.go(AppRoutes.cashierPos);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to open shift: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: KeyboardListener(
        focusNode: FocusNode(),
        onKeyEvent: (event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.enter) {
            _openShift();
          }
        },
        child: Center(
          child: Container(
            width: 480,
            padding: const EdgeInsets.all(40),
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Shift icon
                Center(
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppTheme.primaryColor, AppTheme.primaryDark],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.primaryColor.withValues(alpha: 0.3),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.point_of_sale_rounded,
                      size: 36,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Title
                const Text(
                  'Open Shift',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Enter the opening cash amount to start your shift.\nYou can sign out here before opening a shift.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 32),

                // Error
                if (_errorMessage != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.error.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      border: Border.all(
                        color: AppTheme.error.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: AppTheme.error,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Cash input
                const Text(
                  'Opening Cash',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _cashController,
                  focusNode: _cashFocusNode,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                  ],
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                    letterSpacing: 1,
                  ),
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
                    hintText: '0.00',
                    hintStyle: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textTertiary.withValues(alpha: 0.4),
                    ),
                    prefixIcon: const Padding(
                      padding: EdgeInsets.only(left: 16, top: 12),
                      child: Text(
                        '\$',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 24,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    filled: true,
                    fillColor: AppTheme.inputBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      borderSide: const BorderSide(color: AppTheme.borderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      borderSide: const BorderSide(color: AppTheme.borderColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      borderSide: const BorderSide(
                        color: AppTheme.primaryColor,
                        width: 2,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                  ),
                  onSubmitted: (_) => _openShift(),
                ),
                const SizedBox(height: 32),

                // Quick amount buttons
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [50, 100, 200, 500].map((amount) {
                    return _QuickAmountChip(
                      amount: amount,
                      onTap: () {
                        _cashController.text = amount.toString();
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 32),

                // Open button
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _openShift,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.success,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppTheme.success.withValues(
                        alpha: 0.5,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      ),
                      elevation: 0,
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.play_arrow_rounded, size: 22),
                              SizedBox(width: 8),
                              Text(
                                'Open Shift',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 16),

                // Logout link
                Center(
                  child: TextButton.icon(
                    icon: const Icon(
                      Icons.logout_rounded,
                      size: 18,
                      color: AppTheme.textTertiary,
                    ),
                    label: const Text(
                      'Sign Out',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                    onPressed: () {
                      ref.read(authStateProvider.notifier).logout();
                    },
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

class _QuickAmountChip extends StatelessWidget {
  const _QuickAmountChip({required this.amount, required this.onTap});
  final int amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.inputBg,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(color: AppTheme.borderColor),
        ),
        child: Text(
          '\$$amount',
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}
