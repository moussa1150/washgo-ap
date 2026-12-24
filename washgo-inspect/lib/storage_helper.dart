import 'package:supabase_flutter/supabase_flutter.dart';

class WashgoStorage {
  static const bucket = 'car_images';

  static Future<String?> signedUrl(SupabaseClient client, Object? storedValue) {
    final path = _objectPath(storedValue);
    if (path == null) return Future.value(null);
    return client.storage.from(bucket).createSignedUrl(path, 3600);
  }

  static String? _objectPath(Object? storedValue) {
    if (storedValue is! String || storedValue.isEmpty) return null;
    final uri = Uri.tryParse(storedValue);
    if (uri != null && uri.hasScheme) {
      final segments = uri.pathSegments;
      final bucketIndex = segments.indexOf(bucket);
      if (bucketIndex < 0 || bucketIndex + 1 >= segments.length) return null;
      return segments.skip(bucketIndex + 1).join('/');
    }
    if (!storedValue.contains('/')) return storedValue;
    return null;
  }
}