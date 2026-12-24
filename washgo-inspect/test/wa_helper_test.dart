import 'package:flutter_test/flutter_test.dart';
import 'package:washgo/wa_helper.dart';

void main() {
  group('WaHelper URLs', () {
    test('builds a WhatsApp deep link with properly encoded message text', () {
      final uri = WaHelper.whatsappUri(
        phone: '+90 (532) 123-4567',
        text: 'Ready for pickup? & thanks',
      );

      expect(uri.scheme, 'https');
      expect(uri.host, 'wa.me');
      expect(uri.path, '/905321234567');
      expect(uri.queryParameters['text'], 'Ready for pickup? & thanks');
    });

    test('builds a WhatsApp share link without a recipient', () {
      final uri = WaHelper.rawWhatsAppUri(text: 'Daily report: 1250 TRY');

      expect(uri.host, 'wa.me');
      expect(uri.path, '/');
      expect(uri.queryParameters['text'], 'Daily report: 1250 TRY');
    });

    test('validates an optional recipient in a raw WhatsApp link', () {
      final uri = WaHelper.rawWhatsAppUri(
        phone: '+90 (532) 123-4567',
        text: 'Ready for pickup',
      );

      expect(uri.path, '/905321234567');
      expect(
        () => WaHelper.rawWhatsAppUri(phone: '123', text: 'Hello'),
        throwsFormatException,
      );
    });

    test('builds a Google Maps search URL from coordinates', () {
      final uri = WaHelper.mapsUri(37.0662, 37.3833);

      expect(uri.scheme, 'https');
      expect(uri.host, 'www.google.com');
      expect(uri.path, '/maps/search/');
      expect(uri.queryParameters['api'], '1');
      expect(uri.queryParameters['query'], '37.0662,37.3833');
    });

    test('normalizes a local phone with leading zeroes', () {
      expect(
        WaHelper.formatFull('+90', '0090 (532) 123-4567'),
        '+905321234567',
      );
      expect(WaHelper.formatFull('+90', '0532 123 4567'), '+905321234567');
    });

    test('normalizes local and international numbers without prefixing twice',
        () {
      expect(WaHelper.normalizeFull('0532 123 4567'), '+905321234567');
      expect(WaHelper.normalizeFull('+966 50 123 4567'), '+966501234567');
      expect(WaHelper.normalizeFull('00966 50 123 4567'), '+966501234567');
    });

    test('rejects invalid WhatsApp phone numbers', () {
      expect(
        () => WaHelper.whatsappUri(phone: 'not a number'),
        throwsFormatException,
      );
    });

    test('rejects out-of-range map coordinates', () {
      expect(() => WaHelper.mapsUri(91, 0), throwsFormatException);
      expect(() => WaHelper.mapsUri(0, double.nan), throwsFormatException);
    });
  });
}
