import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

Future<void> requestWashGoNotificationPermission() async {
  if (web.window.has('Notification') &&
      web.Notification.permission == 'default') {
    await web.Notification.requestPermission().toDart;
  }
}

Future<void> showWashGoNotification(String title, String body) async {
  if (web.window.has('Notification')) {
    if (web.Notification.permission == 'default') {
      await web.Notification.requestPermission().toDart;
    }
    if (web.Notification.permission == 'granted') {
      web.Notification(
        title,
        web.NotificationOptions(body: body, tag: 'washgo-$title'),
      );
    }
  }
  if (web.window.navigator.has('vibrate')) {
    web.window.navigator.vibrate([150, 80, 150].toJS);
  }

  if (!web.window.has('AudioContext')) return;
  final audioContext = web.AudioContext();
  final oscillator = audioContext.createOscillator();
  final gain = audioContext.createGain();
  oscillator.frequency.value = 880;
  gain.gain.value = 0.12;
  oscillator.connect(gain);
  gain.connect(audioContext.destination);
  oscillator.start();
  oscillator.stop(audioContext.currentTime + 0.15);
}
