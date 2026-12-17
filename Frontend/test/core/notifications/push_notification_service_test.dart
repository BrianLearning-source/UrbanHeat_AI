import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/core/notifications/push_notification_service.dart';

void main() {
  test('background handler completes when Firebase is unavailable', () async {
    await firebaseMessagingBackgroundHandler(
      RemoteMessage(data: const {'action_route': '/urban-heat'}),
    );
  });

  test('Android manifest declares notification permission and channel', () async {
    final manifest = await File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsString();

    expect(manifest, contains('android.permission.POST_NOTIFICATIONS'));
    expect(
      manifest,
      contains('com.google.firebase.messaging.default_notification_channel_id'),
    );
    expect(manifest, contains('urbanheat_alerts'));
  });
}
