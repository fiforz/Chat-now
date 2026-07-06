import 'dart:io';

import 'package:flutter/services.dart';

class WindowsNotifications {
  static const MethodChannel _channel = MethodChannel('chat_now/windows');

  static Future<void> showBackgroundMessage({
    required String title,
    required String body,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    try {
      await _channel.invokeMethod<void>(
        'showBackgroundNotification',
        <String, String>{
          'title': title,
          'body': body,
        },
      );
    } catch (_) {
      // Notifications are best-effort; message sync must not depend on them.
    }
  }
}
