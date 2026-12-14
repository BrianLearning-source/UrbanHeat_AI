// ignore_for_file: prefer_initializing_formals

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/notification_model.dart';

enum NotificationWriteResult { synced, localOnly }

class NotificationPreferences {
  const NotificationPreferences({
    required this.inAppEnabled,
    required this.pushEnabled,
  });

  final bool inAppEnabled;
  final bool pushEnabled;

  NotificationPreferences copyWith({bool? inAppEnabled, bool? pushEnabled}) {
    return NotificationPreferences(
      inAppEnabled: inAppEnabled ?? this.inAppEnabled,
      pushEnabled: pushEnabled ?? this.pushEnabled,
    );
  }
}

abstract interface class NotificationRemoteStore {
  String? get authenticatedUserId;

  Future<List<Map<String, dynamic>>> fetchNotifications(String userId);

  Future<void> markNotificationRead(String id, String userId);

  Future<void> markAllNotificationsRead(String userId);

  Future<Map<String, dynamic>?> fetchPreferences(String userId);

  Future<void> upsertPreferences(
    String userId, {
    required bool inAppEnabled,
    required bool pushEnabled,
  });
}

class SupabaseNotificationRemoteStore implements NotificationRemoteStore {
  SupabaseClient? get _client {
    try {
      final supabase = Supabase.instance;
      return supabase.isInitialized ? supabase.client : null;
    } on AssertionError {
      return null;
    }
  }

  @override
  String? get authenticatedUserId {
    final client = _client;
    if (client?.auth.currentSession == null) return null;
    return client?.auth.currentUser?.id;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchNotifications(String userId) async {
    final response = await _requiredClient
        .from('notifications')
        .select()
        .eq('user_id', userId)
        .order('created_at', ascending: false);
    return (response as List).cast<Map<String, dynamic>>();
  }

  @override
  Future<void> markNotificationRead(String id, String userId) async {
    final response = await _requiredClient
        .from('notifications')
        .update({'is_read': true})
        .eq('id', id)
        .eq('user_id', userId)
        .select('id');
    if ((response as List).isEmpty) {
      throw StateError('The notification was not found for this user.');
    }
  }

  @override
  Future<void> markAllNotificationsRead(String userId) async {
    await _requiredClient
        .from('notifications')
        .update({'is_read': true})
        .eq('user_id', userId)
        .eq('is_read', false);
  }

  @override
  Future<Map<String, dynamic>?> fetchPreferences(String userId) async {
    final response = await _requiredClient
        .from('user_notification_preferences')
        .select('in_app_enabled,push_enabled')
        .eq('user_id', userId)
        .maybeSingle();
    return response;
  }

  @override
  Future<void> upsertPreferences(
    String userId, {
    required bool inAppEnabled,
    required bool pushEnabled,
  }) async {
    await _requiredClient.from('user_notification_preferences').upsert({
      'user_id': userId,
      'in_app_enabled': inAppEnabled,
      'push_enabled': pushEnabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'user_id');
  }

  SupabaseClient get _requiredClient {
    final client = _client;
    if (client == null) {
      throw StateError('Supabase is not initialized.');
    }
    return client;
  }
}

class NotificationRepository {
  NotificationRepository({
    SharedPreferences? preferences,
    NotificationRemoteStore? remoteStore,
  }) : _preferences = preferences,
       _remoteStore = remoteStore ?? SupabaseNotificationRemoteStore();

  final SharedPreferences? _preferences;
  final NotificationRemoteStore _remoteStore;
  final ValueNotifier<int> unreadCountNotifier = ValueNotifier<int>(0);

  String? _preferencesUserId;
  NotificationPreferences? _cachedPreferences;

  void _syncUnreadCount(List<AppNotification> notifications) {
    final unread = notifications
        .where((notification) => !notification.isRead)
        .length;
    if (unreadCountNotifier.value != unread) {
      unreadCountNotifier.value = unread;
    }
  }

  Future<SharedPreferences> get _storage async =>
      _preferences ?? await SharedPreferences.getInstance();

  String _storageKey(String? userId) =>
      'urbanheat_notifications_${userId ?? 'guest'}';

  String _pendingKey(String userId) =>
      'urbanheat_notifications_pending_$userId';

  String _enabledKey(String? userId) =>
      'urbanheat_notifications_enabled_${userId ?? 'guest'}';

  String _inAppEnabledKey(String? userId) =>
      'urbanheat_notifications_in_app_${userId ?? 'guest'}';

  String _pushEnabledKey(String? userId) =>
      'urbanheat_notifications_push_${userId ?? 'guest'}';

  NotificationPreferences _readLocalPreferences(
    SharedPreferences storage,
    String? userId,
  ) {
    final legacy = storage.getBool(_enabledKey(userId));
    return NotificationPreferences(
      inAppEnabled: storage.getBool(_inAppEnabledKey(userId)) ?? legacy ?? true,
      pushEnabled: storage.getBool(_pushEnabledKey(userId)) ?? legacy ?? true,
    );
  }

  Future<void> _persistPreferences(
    SharedPreferences storage,
    String? userId,
    NotificationPreferences preferences,
  ) async {
    await storage.setBool(_inAppEnabledKey(userId), preferences.inAppEnabled);
    await storage.setBool(_pushEnabledKey(userId), preferences.pushEnabled);
  }

  bool _readRemoteBool(Object? value, bool fallback) {
    if (value is bool) return value;
    if (value == 1) return true;
    if (value == 0) return false;
    if (value is String) {
      if (value.toLowerCase() == 'true') return true;
      if (value.toLowerCase() == 'false') return false;
    }
    return fallback;
  }

  Future<NotificationPreferences> loadPreferences({
    bool forceRefresh = false,
  }) async {
    final userId = _remoteStore.authenticatedUserId;
    if (!forceRefresh &&
        _cachedPreferences != null &&
        _preferencesUserId == userId) {
      return _cachedPreferences!;
    }

    final storage = await _storage;
    final local = _readLocalPreferences(storage, userId);
    if (userId == null) {
      _cachedPreferences = local;
      _preferencesUserId = userId;
      return local;
    }

    try {
      final remote = await _remoteStore.fetchPreferences(userId);
      if (remote != null) {
        final preferences = NotificationPreferences(
          inAppEnabled: _readRemoteBool(
            remote['in_app_enabled'],
            local.inAppEnabled,
          ),
          pushEnabled: _readRemoteBool(
            remote['push_enabled'],
            local.pushEnabled,
          ),
        );
        await _persistPreferences(storage, userId, preferences);
        _cachedPreferences = preferences;
        _preferencesUserId = userId;
        return preferences;
      }
    } catch (error) {
      debugPrint(
        'Unable to load remote notification preferences; using local cache: '
        '$error',
      );
    }

    _cachedPreferences = local;
    _preferencesUserId = userId;
    return local;
  }

  Future<bool> getInAppNotificationsEnabled() async {
    final preferences = await loadPreferences();
    return preferences.inAppEnabled;
  }

  Future<bool> getPushNotificationsEnabled() async {
    final preferences = await loadPreferences();
    return preferences.pushEnabled;
  }

  @Deprecated(
    'Use getInAppNotificationsEnabled or getPushNotificationsEnabled.',
  )
  Future<bool> getNotificationsEnabled() => getInAppNotificationsEnabled();

  Future<void> setInAppNotificationsEnabled(bool enabled) async {
    final current = await loadPreferences();
    await _savePreferences(current.copyWith(inAppEnabled: enabled));
  }

  Future<void> setPushNotificationsEnabled(bool enabled) async {
    final current = await loadPreferences();
    await _savePreferences(current.copyWith(pushEnabled: enabled));
  }

  @Deprecated(
    'Use setInAppNotificationsEnabled or setPushNotificationsEnabled.',
  )
  Future<void> setNotificationsEnabled(bool enabled) async {
    await setInAppNotificationsEnabled(enabled);
    await setPushNotificationsEnabled(enabled);
  }

  Future<void> _savePreferences(NotificationPreferences preferences) async {
    final userId = _remoteStore.authenticatedUserId;
    final storage = await _storage;
    await _persistPreferences(storage, userId, preferences);
    _cachedPreferences = preferences;
    _preferencesUserId = userId;

    if (userId == null) return;
    try {
      await _remoteStore.upsertPreferences(
        userId,
        inAppEnabled: preferences.inAppEnabled,
        pushEnabled: preferences.pushEnabled,
      );
    } catch (error) {
      debugPrint(
        'Unable to save remote notification preferences; kept locally: $error',
      );
    }
  }

  /// Records a deduplicated local notification for a real app event when
  /// notification preferences are enabled (never fabricates calibration alerts).
  Future<bool> recordEventNotificationIfNew({
    required String type,
    required String title,
    required String message,
    required String targetWeek,
    int? gridId,
    String? targetRoute,
  }) async {
    if (type == 'calibration') return false;
    if (!await getInAppNotificationsEnabled()) return false;
    final userId = _remoteStore.authenticatedUserId;
    final eventId = 'evt_${type}_${gridId ?? 'city'}_$targetWeek';
    final existing = await _readLocalNotifications(userId);
    if (existing.any((item) => item.id == eventId)) {
      return false;
    }
    final created = AppNotification(
      id: eventId,
      userId: userId ?? 'guest',
      title: title,
      message: message,
      type: type,
      isRead: false,
      createdAt: DateTime.now(),
      targetRoute: targetRoute,
    );
    final updated = _deduplicateById([created, ...existing]);
    await _persistLocal(updated, userId);
    _syncUnreadCount(updated);
    return true;
  }

  List<AppNotification> get _seedNotifications => [
    AppNotification(
      id: 'n-1',
      userId: 'guest',
      title: 'Heat alert',
      message: 'Lowokwaru grid is trending 1.2°C above the weekly average.',
      type: 'heat_alert',
      isRead: false,
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      targetRoute: '/heatmap',
    ),
    AppNotification(
      id: 'n-2',
      userId: 'guest',
      title: 'Mitigation reminder',
      message: 'Review canopy mitigation actions for the central corridor.',
      type: 'planning',
      isRead: false,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      targetRoute: '/planning',
    ),
    AppNotification(
      id: 'n-3',
      userId: 'guest',
      title: 'Observation update',
      message: 'The latest satellite scan has been published for review.',
      type: 'system',
      isRead: true,
      createdAt: DateTime.now().subtract(const Duration(days: 3)),
      targetRoute: '/heatmap/prediction',
    ),
  ];

  Future<List<AppNotification>> loadNotifications() async {
    final userId = _remoteStore.authenticatedUserId;
    if (userId != null) {
      try {
        final response = await _remoteStore.fetchNotifications(userId);
        final remoteNotifications = response
            .map(AppNotification.fromJson)
            .toList();
        if (remoteNotifications.isEmpty) {
          await _persistLocal([], userId);
          await _clearPending(userId);
          _syncUnreadCount(const []);
          return [];
        }

        final pending = await _flushPendingReads(userId);
        final notifications = _deduplicateById(
          remoteNotifications.map((notification) {
            if (pending['all'] == true ||
                (pending['ids'] as List? ?? const []).contains(
                  notification.id,
                )) {
              return notification.copyWith(isRead: true);
            }
            return notification;
          }).toList(),
        );
        await _persistLocal(notifications, userId);
        _syncUnreadCount(notifications);
        return notifications;
      } catch (error) {
        debugPrint(
          'Unable to load remote notifications; using account cache: $error',
        );
        final cached = _deduplicateById(await _readLocalNotifications(userId));
        _syncUnreadCount(cached);
        return cached;
      }
    }

    final localNotifications = _deduplicateById(
      await _readLocalNotifications(null),
    );
    if (localNotifications.isNotEmpty) {
      _syncUnreadCount(localNotifications);
      return localNotifications;
    }

    final seeded = _seedNotifications;
    await _persistLocal(seeded, null);
    _syncUnreadCount(seeded);
    return seeded;
  }

  Future<int> getUnreadCount() async {
    final notifications = await loadNotifications();
    return notifications.where((notification) => !notification.isRead).length;
  }

  Future<NotificationWriteResult> markAsRead(String id) async {
    final userId = _remoteStore.authenticatedUserId;
    var synced = false;
    if (userId != null) {
      try {
        await _remoteStore.markNotificationRead(id, userId);
        synced = true;
        await _removePendingId(userId, id);
      } catch (error) {
        debugPrint(
          'Unable to mark remote notification as read; saving locally: $error',
        );
      }
    }

    final notifications = await _readLocalNotifications(userId);
    final updated = notifications
        .map(
          (notification) => notification.id == id
              ? notification.copyWith(isRead: true)
              : notification,
        )
        .toList();
    if (userId != null && !synced) {
      await _addPendingId(userId, id);
    }
    await _persistLocal(updated, userId);
    _syncUnreadCount(updated);
    return synced
        ? NotificationWriteResult.synced
        : NotificationWriteResult.localOnly;
  }

  Future<NotificationWriteResult> markAllAsRead() async {
    final userId = _remoteStore.authenticatedUserId;
    var synced = false;
    if (userId != null) {
      try {
        await _remoteStore.markAllNotificationsRead(userId);
        synced = true;
        await _clearPending(userId);
      } catch (error) {
        debugPrint(
          'Unable to mark remote notifications as read; saving locally: $error',
        );
      }
    }

    final notifications = await _readLocalNotifications(userId);
    final updated = notifications
        .map((notification) => notification.copyWith(isRead: true))
        .toList();
    if (userId != null && !synced) {
      await _writePending(userId, {'all': true, 'ids': <String>[]});
    }
    await _persistLocal(updated, userId);
    _syncUnreadCount(updated);
    return synced
        ? NotificationWriteResult.synced
        : NotificationWriteResult.localOnly;
  }

  Future<void> _persistLocal(
    List<AppNotification> notifications,
    String? userId,
  ) async {
    final storage = await _storage;
    final payload = jsonEncode(
      notifications.map((notification) => notification.toJson()).toList(),
    );
    await storage.setString(_storageKey(userId), payload);
  }

  Future<List<AppNotification>> _readLocalNotifications(String? userId) async {
    final storage = await _storage;
    final encoded = storage.getString(_storageKey(userId));
    if (encoded == null || encoded.isEmpty) return [];

    try {
      final decoded = jsonDecode(encoded) as List;
      return decoded
          .map((json) => AppNotification.fromJson(json as Map<String, dynamic>))
          .toList();
    } on FormatException catch (error) {
      debugPrint('Ignoring malformed local notification cache: $error');
      return [];
    } on TypeError catch (error) {
      debugPrint('Ignoring malformed local notification cache: $error');
      return [];
    }
  }

  Future<Map<String, dynamic>> _readPending(String userId) async {
    final storage = await _storage;
    final encoded = storage.getString(_pendingKey(userId));
    if (encoded == null || encoded.isEmpty) {
      return {'all': false, 'ids': <String>[]};
    }
    try {
      return jsonDecode(encoded) as Map<String, dynamic>;
    } on FormatException catch (error) {
      debugPrint('Ignoring malformed notification sync state: $error');
      return {'all': false, 'ids': <String>[]};
    } on TypeError catch (error) {
      debugPrint('Ignoring malformed notification sync state: $error');
      return {'all': false, 'ids': <String>[]};
    }
  }

  Future<void> _addPendingId(String userId, String id) async {
    final pending = await _readPending(userId);
    final ids = Set<String>.from(pending['ids'] as List? ?? const [])..add(id);
    await _writePending(userId, {
      'all': pending['all'] == true,
      'ids': ids.toList(),
    });
  }

  Future<void> _removePendingId(String userId, String id) async {
    final pending = await _readPending(userId);
    final ids = Set<String>.from(pending['ids'] as List? ?? const <String>[])
      ..remove(id);
    await _writePending(userId, {
      'all': pending['all'] == true,
      'ids': ids.toList(),
    });
  }

  Future<void> _writePending(
    String userId,
    Map<String, dynamic> pending,
  ) async {
    final storage = await _storage;
    await storage.setString(_pendingKey(userId), jsonEncode(pending));
  }

  Future<Map<String, dynamic>> _flushPendingReads(String userId) async {
    final pending = await _readPending(userId);
    if (pending['all'] == true) {
      try {
        await _remoteStore.markAllNotificationsRead(userId);
        await _clearPending(userId);
        return {'all': false, 'ids': <String>[]};
      } catch (error) {
        debugPrint('Unable to sync pending mark-all-read: $error');
        return pending;
      }
    }

    final pendingIds = List<String>.from(pending['ids'] as List? ?? const []);
    for (final id in pendingIds) {
      try {
        await _remoteStore.markNotificationRead(id, userId);
        await _removePendingId(userId, id);
      } catch (error) {
        debugPrint('Unable to sync pending notification read ($id): $error');
      }
    }
    return _readPending(userId);
  }

  List<AppNotification> _deduplicateById(List<AppNotification> notifications) {
    final seen = <String>{};
    final result = <AppNotification>[];
    for (final notification in notifications) {
      if (notification.id.isEmpty || seen.add(notification.id)) {
        result.add(notification);
      }
    }
    return result;
  }

  Future<void> _clearPending(String userId) async {
    final storage = await _storage;
    await storage.remove(_pendingKey(userId));
  }

  /// Clears authenticated user-scoped notification cache on logout.
  Future<void> clearUserSessionCache([String? explicitUserId]) async {
    final userId = explicitUserId ?? _remoteStore.authenticatedUserId;
    final storage = await _storage;
    if (userId != null && userId.isNotEmpty) {
      await storage.remove(_storageKey(userId));
      await storage.remove(_pendingKey(userId));
    }
    _cachedPreferences = null;
    _preferencesUserId = null;
    unreadCountNotifier.value = 0;
  }
}

final notificationRepository = NotificationRepository();
