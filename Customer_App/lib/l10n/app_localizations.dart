/// English & Egyptian Arabic strings for the customer app.
library;

import 'package:flutter/material.dart';

class AppLocalizations {
  AppLocalizations(this.locale);

  final Locale locale;

  bool get isArabic => locale.languageCode == 'ar';

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const supportedLocales = [
    Locale('en'),
    Locale('ar', 'EG'),
  ];

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  String t(String en, String arEg) => isArabic ? arEg : en;

  // Common
  String get appName => t('Restora', 'ريستورا');
  String get save => t('Save', 'حفظ');
  String get cancel => t('Cancel', 'إلغاء');
  String get delete => t('Delete', 'حذف');
  String get edit => t('Edit', 'تعديل');
  String get add => t('Add', 'إضافة');
  String get loading => t('Loading…', 'جاري التحميل…');
  String get retry => t('Retry', 'حاول تاني');
  String get couldNotSend => t('Could not send', 'مش قادر يبعت');

  // Nav
  String get navHome => t('Home', 'الرئيسية');
  String get navOrders => t('Orders', 'طلباتي');
  String get navProfile => t('Profile', 'حسابي');
  String get cart => t('Cart', 'السلة');

  // Profile / settings
  String get account => t('Account', 'الحساب');
  String get preferences => t('Preferences', 'الإعدادات');
  String get support => t('Support', 'الدعم');
  String get personalInfo => t('Personal information', 'البيانات الشخصية');
  String get personalInfoSub => t('Name, phone', 'الاسم والموبايل');
  String get savedAddresses => t('Saved addresses', 'العناوين المحفوظة');
  String get savedAddressesSub => t('Delivery locations', 'أماكن التوصيل');
  String get savedCards => t('Saved cards', 'البطاقات المحفوظة');
  String get savedCardsSub => t('Payment methods', 'طرق الدفع');
  String get notifications => t('Notifications', 'الإشعارات');
  String get notificationsSub => t('Order updates & offers', 'تحديثات الطلبات والعروض');
  String get language => t('Language', 'اللغة');
  String get languageEnglish => t('English', 'English');
  String get languageArabic => t('Arabic (Egypt)', 'العربية (مصر)');
  String get helpSupport => t('Help & support', 'المساعدة والدعم');
  String get signOut => t('Sign out', 'تسجيل الخروج');

  // Permissions
  String get permissionsTitle => t('Allow access', 'السماح بالوصول');
  String get permissionsBody => t(
        'Restora needs location and notifications to deliver your orders and show nearby restaurants.',
        'ريستورا محتاجة الموقع والإشعارات عشان نوصل طلباتك ونعرض المطاعم القريبة منك.',
      );
  String get locationPermission => t('Location', 'الموقع');
  String get locationPermissionSub => t(
        'Find your address and delivery zone',
        'تحديد عنوانك ومنطقة التوصيل',
      );
  String get notificationPermission => t('Notifications', 'الإشعارات');
  String get notificationPermissionSub => t(
        'Order status and delivery updates',
        'تحديثات حالة الطلب والتوصيل',
      );
  String get continueBtn => t('Continue', 'متابعة');
  String get skipForNow => t('Skip for now', 'تخطي دلوقتي');

  // Addresses
  String get addAddress => t('Add address', 'إضافة عنوان');
  String get useMyLocation => t('Use my current location', 'استخدم موقعي الحالي');
  String get locating => t('Getting location…', 'جاري تحديد الموقع…');
  String get streetAddress => t('Street address', 'الشارع');
  String get city => t('City', 'المدينة');
  String get labelHomeWork => t('Label (Home, Work)', 'التسمية (البيت، الشغل)');

  // Restaurant
  String get deliveryFee => t('Delivery fee', 'رسوم التوصيل');
  String get minOrder => t('Min order', 'الحد الأدنى');
  String get noItems => t('No items available', 'مفيش أصناف متاحة');

  // Checkout / payment
  String get checkout => t('Checkout', 'إتمام الطلب');
  String get payment => t('Payment', 'الدفع');
  String get payCash => t('Cash on delivery', 'كاش عند الاستلام');
  String get payCardDelivery => t('Card on delivery', 'بطاقة عند الاستلام');
  String get paySavedCard => t('Saved card (online)', 'بطاقة محفوظة (أونلاين)');
  String get addNewCard => t('Add new card', 'إضافة بطاقة جديدة');
  String get cardNumber => t('Card number', 'رقم البطاقة');
  String get cardHolder => t('Cardholder name', 'اسم حامل البطاقة');
  String get expiry => t('Expiry (MM/YY)', 'انتهاء (شهر/سنة)');
  String get placeOrder => t('Place order', 'اطلب دلوقتي');
  String get paymentProcessing => t('Processing payment…', 'جاري الدفع…');
  String get paymentSuccess => t('Payment successful', 'تم الدفع بنجاح');

  // Cards
  String get noSavedCards => t('No saved cards', 'مفيش بطاقات محفوظة');
  String get defaultCard => t('Default', 'افتراضي');
  String get setDefault => t('Set as default', 'تعيين كافتراضي');

  // Orders
  String get yourOrders => t('Your orders', 'طلباتك');
  String get yourCart => t('Your cart', 'سلتك');
  String get liked => t('Liked', 'المفضلة');
  String get myVouchers => t('My vouchers', 'كوبوناتي');

  /// Order status shown to the customer. Keys match `orders.status`.
  String orderStatus(String status) => switch (status) {
        'pending' => t('Waiting for restaurant', 'في انتظار المطعم'),
        'confirmed' => t('Order confirmed', 'تم تأكيد الطلب'),
        'rejected' => t('Rejected', 'مرفوض'),
        'preparing' => t('Preparing your food', 'جاري تحضير طلبك'),
        'ready' => t('Ready for pickup', 'جاهز للاستلام'),
        'driver_assigned' => t('Driver assigned', 'تم تعيين مندوب'),
        'driver_arrived_at_restaurant' =>
          t('Driver at restaurant', 'المندوب في المطعم'),
        'out_for_delivery' => t('Out for delivery', 'في الطريق إليك'),
        'picked_up' => t('Picked up', 'تم الاستلام'),
        'on_the_way' => t('On the way', 'في الطريق'),
        'driver_arrived' => t('Driver arrived', 'المندوب وصل'),
        'delivered' => t('Delivered', 'تم التوصيل'),
        'completed' => t('Completed', 'مكتمل'),
        'cancelled' => t('Cancelled', 'ملغي'),
        'refunded' => t('Refunded', 'تم الاسترداد'),
        _ => status.replaceAll('_', ' '),
      };
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' ||
      (locale.languageCode == 'ar' && (locale.countryCode == 'EG' || locale.countryCode == null));

  @override
  Future<AppLocalizations> load(Locale locale) async =>
      AppLocalizations(locale);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
