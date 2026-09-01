/// Stripe payments via Supabase Edge Functions.
///
/// Card details are only ever entered in Stripe's own sheet, so no card data
/// passes through this app. The amount charged is decided by the backend from
/// the order record — nothing here can change what the customer pays.
library;

import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PaymentResult {
  const PaymentResult({
    required this.success,
    this.transactionId,
    this.errorMessage,
    this.cancelled = false,
  });

  final bool success;
  final String? transactionId;
  final String? errorMessage;

  /// The customer dismissed the sheet. Worth distinguishing so the UI can stay
  /// quiet instead of showing a failure they caused deliberately.
  final bool cancelled;
}

class PaymentGatewayService {
  SupabaseClient get _client => Supabase.instance.client;

  /// Whether online card payment can be offered at all. Without a publishable
  /// key the Stripe sheet cannot open, so the option is hidden rather than
  /// pretending a payment succeeded.
  bool get isOnlineEnabled {
    final key = dotenv.env['STRIPE_PUBLISHABLE_KEY'];
    return key != null &&
        key.isNotEmpty &&
        !key.startsWith('pk_test_REPLACE') &&
        !key.startsWith('pk_live_REPLACE');
  }

  /// Charges an existing order.
  ///
  /// The order must already exist: that is what ties the charge to a known
  /// amount and lets a failed attempt be retried without ordering again.
  Future<PaymentResult> payForOrder({
    required String orderId,
    String merchantName = 'Restora',
  }) async {
    if (!isOnlineEnabled) {
      return const PaymentResult(
        success: false,
        errorMessage: 'Card payment is not available right now.',
      );
    }

    try {
      final response = await withTimeout(
        _client.functions.invoke(
          'create-payment-intent',
          body: {'order_id': orderId},
        ),
      );

      final data = Map<String, dynamic>.from(response.data as Map);
      final clientSecret = data['client_secret'] as String?;
      if (clientSecret == null || clientSecret.isEmpty) {
        return const PaymentResult(
          success: false,
          errorMessage: 'Could not start payment',
        );
      }

      await Stripe.instance.initPaymentSheet(
        paymentSheetParameters: SetupPaymentSheetParameters(
          paymentIntentClientSecret: clientSecret,
          merchantDisplayName: merchantName,
          // Passing the Stripe customer lets the sheet list saved cards and
          // offer to remember a new one.
          customerId: data['customer_id'] as String?,
          customerEphemeralKeySecret: data['ephemeral_key'] as String?,
          allowsDelayedPaymentMethods: false,
        ),
      );

      await Stripe.instance.presentPaymentSheet();

      return PaymentResult(
        success: true,
        transactionId: data['id'] as String?,
      );
    } on StripeException catch (e) {
      if (e.error.code == FailureCode.Canceled) {
        return const PaymentResult(
          success: false,
          cancelled: true,
          errorMessage: 'Payment cancelled',
        );
      }
      return PaymentResult(
        success: false,
        errorMessage: e.error.localizedMessage ?? e.error.message,
      );
    } on FunctionException catch (e) {
      return PaymentResult(success: false, errorMessage: _functionError(e));
    } catch (e) {
      return PaymentResult(success: false, errorMessage: _unexpectedError(e));
    }
  }

  /// Saves a card for later without charging anything, using a SetupIntent.
  Future<PaymentResult> addCard({String merchantName = 'Restora'}) async {
    if (!isOnlineEnabled) {
      return const PaymentResult(
        success: false,
        errorMessage: 'Card payment is not available right now.',
      );
    }

    try {
      final response = await withTimeout(
        _client.functions.invoke('create-setup-intent'),
      );

      final data = Map<String, dynamic>.from(response.data as Map);
      final clientSecret = data['client_secret'] as String?;
      if (clientSecret == null || clientSecret.isEmpty) {
        return const PaymentResult(
          success: false,
          errorMessage: 'Could not add card',
        );
      }

      await Stripe.instance.initPaymentSheet(
        paymentSheetParameters: SetupPaymentSheetParameters(
          setupIntentClientSecret: clientSecret,
          merchantDisplayName: merchantName,
          customerId: data['customer_id'] as String?,
          customerEphemeralKeySecret: data['ephemeral_key'] as String?,
        ),
      );

      await Stripe.instance.presentPaymentSheet();

      // Recorded here as well as by the webhook: waiting on webhook delivery
      // would show "card added" over an empty list.
      final setupIntentId = data['id'] as String?;
      if (setupIntentId != null) {
        await withTimeout(
          _client.functions.invoke(
            'sync-setup-intent',
            body: {'setup_intent_id': setupIntentId},
          ),
        );
      }

      return PaymentResult(success: true, transactionId: setupIntentId);
    } on StripeException catch (e) {
      if (e.error.code == FailureCode.Canceled) {
        return const PaymentResult(
          success: false,
          cancelled: true,
          errorMessage: 'Cancelled',
        );
      }
      return PaymentResult(
        success: false,
        errorMessage: e.error.localizedMessage ?? e.error.message,
      );
    } on FunctionException catch (e) {
      return PaymentResult(success: false, errorMessage: _functionError(e));
    } catch (e) {
      return PaymentResult(success: false, errorMessage: _unexpectedError(e));
    }
  }

  /// Removes an order whose card payment never completed, so an unpaid order is
  /// never left behind. Returns false when the backend declined to discard it
  /// (already paid or already released), in which case the order stands.
  Future<bool> discardUnpaidOrder(String orderId) async {
    try {
      final result = await withTimeout(
        _client.rpc(
          'discard_unpaid_online_order',
          params: {'p_order_id': orderId},
        ),
      );
      if (result is Map) return result['discarded'] == true;
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Flags an order as one the customer intends to pay online, so it stays
  /// distinguishable from a pay-on-delivery card order even if the charge never
  /// gets off the ground. Failure here is not fatal to the order.
  Future<void> markOrderPaysOnline(String orderId) async {
    try {
      await withTimeout(
        _client.rpc('mark_order_pays_online', params: {'p_order_id': orderId}),
      );
    } catch (_) {
      // Best effort: the order is already placed and must not be blocked.
    }
  }

  /// Payment state of one of the customer's own orders, used to show whether
  /// an order still needs paying.
  Future<OrderPaymentState?> fetchOrderPayment(String orderId) async {
    try {
      final result = await withTimeout(
        _client.rpc('get_my_order_payment', params: {'p_order_id': orderId}),
      );
      if (result is! Map) return null;
      final map = Map<String, dynamic>.from(result);
      if (map['found'] != true) return null;
      return OrderPaymentState.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  /// Payment failures need to name their cause: a generic "something went
  /// wrong" leaves no way to tell a declined card from a misconfigured key.
  /// Genuine connectivity problems still get the friendly offline wording.
  String _unexpectedError(Object e) {
    final friendly = friendlyAppError(e);
    if (isOfflineMessage(friendly)) return friendly;

    final raw = e is PlatformException
        ? (e.message ?? e.details?.toString() ?? e.code)
        : e.toString();
    final trimmed = raw.replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
    return trimmed.isEmpty ? friendly : trimmed;
  }

  /// The edge functions answer failures with `{"error": "..."}`. The Supabase
  /// client throws on any non-2xx reply, putting that decoded body in
  /// [FunctionException.details], so read the reason from there instead of
  /// falling back to a generic message.
  String _functionError(FunctionException e) {
    final details = e.details;
    if (details is Map && details['error'] != null) {
      return details['error'].toString();
    }
    if (details is String && details.trim().isNotEmpty) return details;
    return 'Could not reach the payment service. Please try again.';
  }
}

class OrderPaymentState {
  const OrderPaymentState({
    required this.status,
    required this.method,
    required this.provider,
    required this.amount,
    required this.currency,
    required this.requiresPayment,
    this.failureReason,
  });

  factory OrderPaymentState.fromMap(Map<String, dynamic> m) =>
      OrderPaymentState(
        status: m['status']?.toString() ?? 'pending',
        method: m['method']?.toString() ?? 'cash',
        provider: m['provider']?.toString(),
        amount: (m['amount'] as num?)?.toDouble() ?? 0,
        currency: m['currency']?.toString() ?? 'usd',
        requiresPayment: m['requires_payment'] == true,
        failureReason: m['failure_reason']?.toString(),
      );

  final String status;
  final String method;
  final String? provider;
  final double amount;
  final String currency;
  final bool requiresPayment;
  final String? failureReason;

  bool get isPaid => status == 'paid';
}
