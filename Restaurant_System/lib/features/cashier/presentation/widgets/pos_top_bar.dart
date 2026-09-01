/// ISIS MARKET — POS Top Bar
///
/// Displays shift info, connectivity status, time, and quick actions.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/network/connectivity_service.dart';
import 'package:intl/intl.dart';

class PosTopBar extends ConsumerWidget {
  const PosTopBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authStateProvider);
    final connectivity = ref.watch(connectivityStateProvider);

    final userName =
        authState is Authenticated ? authState.displayName : 'Unknown';

    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: AppTheme.surfaceBg,
        border: Border(
          bottom: BorderSide(color: AppTheme.borderColor),
        ),
      ),
      child: Row(
        children: [
          // Logo / Title
          const Icon(Icons.restaurant_rounded,
              color: AppTheme.primaryColor, size: 24),
          const SizedBox(width: 10),
          Text(
            AppConfig.appName.toUpperCase(),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
              letterSpacing: 1.5,
            ),
          ),

          const SizedBox(width: 24),

          // Connectivity dot
          connectivity.when(
            data: (state) => _ConnectivityDot(
              isOnline: state == ConnectivityState.online,
            ),
            loading: () => const _ConnectivityDot(isOnline: false),
            error: (_, __) => const _ConnectivityDot(isOnline: false),
          ),

          const Spacer(),

          // Current time
          _LiveClock(),

          const SizedBox(width: 24),

          // Cashier name
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.person_rounded,
                    size: 16, color: AppTheme.primaryColor),
                const SizedBox(width: 6),
                Text(
                  userName,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primaryColor,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 12),

          // Orders button
          _TopBarButton(
            icon: Icons.receipt_long_rounded,
            label: 'Orders',
            onTap: () => context.push(AppRoutes.cashierOrders),
          ),

          const SizedBox(width: 8),

          // Close shift only — sign out is blocked until the shift is closed.
          _TopBarButton(
            icon: Icons.lock_clock_rounded,
            label: 'Close Shift',
            onTap: () => context.go(AppRoutes.cashierCloseShift),
          ),
        ],
      ),
    );
  }
}

class _ConnectivityDot extends StatelessWidget {
  const _ConnectivityDot({required this.isOnline});
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isOnline ? 'Online' : 'Offline',
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isOnline ? AppTheme.success : AppTheme.warning,
          boxShadow: [
            BoxShadow(
              color: (isOnline ? AppTheme.success : AppTheme.warning)
                  .withValues(alpha: 0.5),
              blurRadius: 6,
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBarButton extends StatelessWidget {
  const _TopBarButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        onTap: onTap,
        child: Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: AppTheme.textSecondary),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveClock extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: Stream.periodic(const Duration(seconds: 30)),
      builder: (context, _) {
        final now = DateTime.now();
        return Text(
          DateFormat('hh:mm a  •  EEE, MMM d').format(now),
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            color: AppTheme.textTertiary,
          ),
        );
      },
    );
  }
}
