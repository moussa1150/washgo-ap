import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SessionHelper {
  static const _accountKeys = [
    'user_phone',
    'user_plate',
    'user_name',
    'user_model',
    'last_wash_id',
    'last_wash_name',
    'last_srv_name',
    'last_car_type',
    'last_srv_price',
  ];

  static Future<void> signOutAndClearLocalData() async {
    final prefs = await SharedPreferences.getInstance();
    await Supabase.instance.client.auth.signOut();
    for (final key in _accountKeys) {
      await prefs.remove(key);
    }
  }
}
