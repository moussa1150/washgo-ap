import 'package:flutter/services.dart';

Future<void> requestWashGoNotificationPermission() async {}

Future<void> showWashGoNotification(String title, String body) async {
  await SystemSound.play(SystemSoundType.alert);
}
