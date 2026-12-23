import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'wa_helper.dart';

class AuthOtpHelper {
  static const String _adminWhatsApp = '905382089910';

  static String detectCountryCode(BuildContext context) {
    final country = View.of(context).platformDispatcher.locale.countryCode
        ?.toUpperCase();
    const map = {
      'TR': '+90',
      'SA': '+966',
      'AE': '+971',
      'KW': '+965',
      'QA': '+974',
      'BH': '+973',
      'OM': '+968',
      'JO': '+962',
      'EG': '+20',
      'IQ': '+964',
      'SY': '+963',
      'LB': '+961',
      'DE': '+49',
      'FR': '+33',
      'GB': '+44',
      'US': '+1',
    };
    return map[country] ?? '+90';
  }

  static Future<void> sendOtpToAdminAndOpenWa({
    required String fullPhone,
    required String roleLabel,
  }) async {
    await Supabase.instance.client.functions.invoke(
      'request-pin-reset',
      body: {'phone': fullPhone, 'role': roleLabel},
    );

    const waText =
        'مرحباً إدارة WashGo، أرغب في استعادة رمز الدخول. يرجى التحقق من طلب الاستعادة المرسل إلى الإدارة.';
    final waUrl = WaHelper.whatsappUri(phone: _adminWhatsApp, text: waText);
    final launched = await launchUrl(
      waUrl,
      mode: LaunchMode.platformDefault,
      webOnlyWindowName: '_top',
    );
    if (!launched) {
      throw StateError('Could not open WhatsApp.');
    }
  }

  static Future<bool> verifyAndReset({
    required String fullPhone,
    required String otpCode,
    required String newPin,
    required String role,
  }) async {
    final response = await Supabase.instance.client.functions.invoke(
      'verify-pin-reset',
      body: {
        'phone': fullPhone,
        'otp': otpCode.trim(),
        'newPin': newPin.trim(),
        'role': role,
      },
    );
    return response.data is Map && response.data['verified'] == true;
  }
}
