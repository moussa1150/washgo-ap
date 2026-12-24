import 'package:flutter/services.dart';

import 'washgo_alerts_stub.dart'
    if (dart.library.html) 'washgo_alerts_web.dart'
    as platform;

class WashGoAlerts {
  static Future<void> requestPermission() =>
      platform.requestWashGoNotificationPermission();

  static Future<void> notify({
    required String title,
    required String body,
  }) async {
    await HapticFeedback.vibrate();
    await platform.showWashGoNotification(title, body);
  }
}
