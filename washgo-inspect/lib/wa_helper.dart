import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class WaHelper {
  static const List<String> codes = [
    '+90',
    '+966',
    '+971',
    '+962',
    '+964',
    '+963',
    '+20',
    '+965',
    '+974',
    '+49',
    '+1',
    '+44',
  ];

  static String formatFull(String code, String rawPhone) {
    var clean = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.startsWith('00')) clean = clean.substring(2);
    if (clean.startsWith('0')) clean = clean.replaceFirst(RegExp(r'^0+'), '');
    final countryCode = code.replaceAll(RegExp(r'[^0-9]'), '');
    if (countryCode.isEmpty) {
      throw const FormatException('A country calling code is required.');
    }
    if (!clean.startsWith(countryCode)) clean = '$countryCode$clean';
    if (clean.length < 8 || clean.length > 15 || clean.startsWith('0')) {
      throw const FormatException('Enter a valid international phone number.');
    }
    return '+$clean';
  }

  static Uri whatsappUri({required String phone, String? text}) {
    final numOnly = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (numOnly.length < 8 || numOnly.length > 15 || numOnly.startsWith('0')) {
      throw const FormatException('Enter a valid WhatsApp phone number.');
    }
    return Uri.https(
      'wa.me',
      '/$numOnly',
      text == null ? null : {'text': text},
    );
  }

  static Uri rawWhatsAppUri({String? phone, required String text}) {
    final normalizedPhone = phone?.replaceAll(RegExp(r'[^0-9]'), '');
    if (normalizedPhone != null &&
        (normalizedPhone.length < 8 ||
            normalizedPhone.length > 15 ||
            normalizedPhone.startsWith('0'))) {
      throw const FormatException('Enter a valid WhatsApp phone number.');
    }
    return Uri.https(
      'wa.me',
      normalizedPhone == null ? '/' : '/$normalizedPhone',
      {'text': text},
    );
  }

  static Future<bool> sendRawWhatsApp({
    String? phone,
    required String text,
    BuildContext? context,
  }) async {
    final launched = await launchUrl(
      rawWhatsAppUri(phone: phone, text: text),
      mode: LaunchMode.platformDefault,
      webOnlyWindowName: '_top',
    );
    if (!launched && context?.mounted == true) {
      ScaffoldMessenger.of(
        context!,
      ).showSnackBar(const SnackBar(content: Text('Could not open WhatsApp.')));
    }
    return launched;
  }

  static Uri mapsUri(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw const FormatException('Coordinates are outside valid map bounds.');
    }
    return Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '$latitude,$longitude',
    });
  }

  static Future<void> openWhatsApp({
    required String phone,
    required String name,
    required String plate,
    required String lang,
    BuildContext? context,
  }) async {
    final numOnly = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (numOnly.isEmpty) return;
    String msg = 'مرحباً $name، سيارتك ($plate) أصبحت جاهزة للاستلام! 🚗✨';
    if (lang == 'tr') {
      msg =
          'Merhaba $name, ($plate) plakalı aracınız yıkandı ve teslime hazır! 🚗✨';
    }
    if (lang == 'en') {
      msg =
          'Hello $name, your car ($plate) is washed and ready for pick-up! 🚗✨';
    }
    if (lang == 'fr') {
      msg = 'Bonjour $name, votre voiture ($plate) est lavée et prête ! 🚗✨';
    }
    await sendRawWhatsApp(phone: numOnly, text: msg, context: context);
  }

  static Widget phoneRow({
    required String code,
    required ValueChanged<String> onCodeChanged,
    required TextEditingController ctrl,
    required String label,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 95,
          child: DropdownButtonFormField<String>(
            initialValue: codes.contains(code) ? code : '+90',
            items: codes
                .map(
                  (c) => DropdownMenuItem(
                    value: c,
                    child: Text(c, textDirection: TextDirection.ltr),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) onCodeChanged(v);
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: ctrl,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: label),
          ),
        ),
      ],
    );
  }
}
