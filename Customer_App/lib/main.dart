import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/app.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/services/auth_service.dart';
import 'package:restora_customer/services/cart_service.dart';
import 'package:restora_customer/services/favourites_service.dart';
import 'package:restora_customer/services/locale_service.dart';
import 'package:restora_customer/services/background_notification_service.dart';
import 'package:restora_customer/services/fcm_service.dart';
import 'package:restora_customer/services/push_notification_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: '.env').timeout(const Duration(seconds: 2));
  } catch (_) {}

  final stripeKey = dotenv.env['STRIPE_PUBLISHABLE_KEY'];
  if (stripeKey != null && stripeKey.isNotEmpty) {
    try {
      Stripe.publishableKey = stripeKey;
      await Stripe.instance.applySettings();
    } catch (_) {
      // Stripe Payment Sheet needs FlutterFragmentActivity; don't block startup.
    }
  }

  await Supabase.initialize(
    url: dotenv.env['SUPABASE_URL'] ?? kFallbackUrl,
    publishableKey: dotenv.env['SUPABASE_ANON_KEY'] ?? kFallbackAnonKey,
    authOptions: const FlutterAuthClientOptions(
      authFlowType: AuthFlowType.pkce,
    ),
  );

  try {
    await FcmService.instance.init();
  } catch (_) {
    // Push is optional — don't block app startup on FCM failures.
  }
  await PushNotificationService.instance.init();
  await BackgroundNotificationService.instance.configure();

  final auth = AuthService();
  final locale = LocaleService(auth);
  await locale.load();

  final cart = CartService();
  await cart.loadPersisted();

  final favourites = FavouritesService();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider.value(value: locale),
        ChangeNotifierProvider.value(value: cart),
        ChangeNotifierProvider.value(value: favourites),
      ],
      child: const RestoraCustomerApp(),
    ),
  );
}
