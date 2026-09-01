/// Local notification preferences (SharedPreferences).
library;

import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  static const _keyOrderUpdates = 'notify_order_updates';
  static const _keyPromotions = 'notify_promotions';

  Future<bool> get orderUpdates async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_keyOrderUpdates) ?? true;
  }

  Future<bool> get promotions async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_keyPromotions) ?? true;
  }

  Future<void> setOrderUpdates(bool value) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_keyOrderUpdates, value);
  }

  Future<void> setPromotions(bool value) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_keyPromotions, value);
  }
}
