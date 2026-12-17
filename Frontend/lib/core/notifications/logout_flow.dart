import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/repositories/notification_repository.dart';
import '../../features/auth/domain/repositories/auth_repository.dart';
import 'push_notification_service.dart';

Future<void> performAuthenticatedLogout(AuthRepository authRepository) async {
  final userId = _currentUserId();

  try {
    await pushNotificationService.clearDeviceTokenForCurrentUser(
      userId: userId,
    );
  } catch (error) {
    debugPrint('Device token cleanup during logout failed: $error');
  }

  try {
    await notificationRepository.clearUserSessionCache(userId);
  } catch (error) {
    debugPrint('Notification cache cleanup during logout failed: $error');
  }

  notificationRepository.unreadCountNotifier.value = 0;
  await authRepository.signOut();
}

String? _currentUserId() {
  try {
    final supabase = Supabase.instance;
    if (!supabase.isInitialized) return null;
    return supabase.client.auth.currentUser?.id;
  } on AssertionError {
    return null;
  }
}
