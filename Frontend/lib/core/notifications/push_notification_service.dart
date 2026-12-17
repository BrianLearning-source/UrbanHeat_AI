import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../../data/models/planning_model.dart';
import '../../data/repositories/notification_repository.dart';
import '../navigation/internal_route.dart';
import 'device_token_coordinator.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (error) {
    debugPrint('Firebase background init skipped: $error');
  }
}

abstract interface class ReminderScheduler {
  Future<void> scheduleReminder(PlanningItem item);
  Future<void> cancelReminder(String planningId);
}

class PushNotificationService implements ReminderScheduler {
  PushNotificationService() {
    _deviceTokens = DeviceTokenCoordinator(
      activate: _upsertToken,
      deactivate: (userId, token) => _deactivateToken(userId, token: token),
    );
  }

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  late final DeviceTokenCoordinator _deviceTokens;

  bool _initialized = false;
  bool _firebaseReady = false;
  bool _localReady = false;
  bool _systemPermissionGranted = true;
  String? _currentToken;
  void Function(String route)? _onNavigate;

  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  Future<void> _tokenSyncQueue = Future<void>.value();

  bool get isFirebaseConfigured => _firebaseReady;
  bool get isSystemPermissionGranted => _systemPermissionGranted;

  static const AndroidNotificationChannel _androidChannel =
      AndroidNotificationChannel(
        'urbanheat_alerts',
        'UrbanHeat AI Alerts',
        description:
            'Heat alerts, weekly model updates, and planning reminders.',
        importance: Importance.high,
      );

  Future<void> initialize({void Function(String route)? onNavigate}) async {
    _onNavigate = onNavigate;
    if (_initialized) return;
    _initialized = true;

    try {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    } catch (error) {
      debugPrint('FCM background handler registration failed: $error');
    }

    await _initLocalNotifications();
    await _initFirebaseMessaging();
    _listenToAuthStateChanges();
  }

  Future<void> _initLocalNotifications() async {
    try {
      tz.initializeTimeZones();
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const settings = InitializationSettings(android: androidSettings);
      await _localNotifications.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) {
          final route = sanitizeInternalRoute(response.payload);
          if (route != null) {
            _onNavigate?.call(route);
          }
        },
      );

      final androidPlugin = _androidPlugin;
      await androidPlugin?.createNotificationChannel(_androidChannel);
      final enabled = await androidPlugin?.areNotificationsEnabled();
      if (enabled != null) {
        _systemPermissionGranted = enabled;
      }
      _localReady = true;
    } catch (error) {
      debugPrint('Local notifications unavailable on this platform: $error');
    }
  }

  Future<void> _initFirebaseMessaging() async {
    try {
      await Firebase.initializeApp();
      _firebaseReady = true;
    } catch (error) {
      _firebaseReady = false;
      debugPrint('Firebase not configured yet; FCM push disabled ($error).');
      return;
    }

    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      _systemPermissionGranted =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;

      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        _currentToken = token;
      }

      _tokenRefreshSubscription ??= messaging.onTokenRefresh.listen((newToken) {
        _currentToken = newToken;
        final userId = _currentUserId;
        if (userId == null) return;
        unawaited(
          _enqueueTokenSync(() => _performTokenSync(userId, token: newToken)),
        );
      });

      FirebaseMessaging.onMessage.listen((message) {
        unawaited(_handleForegroundMessage(message));
      });

      FirebaseMessaging.onMessageOpenedApp.listen(_handleOpenedMessage);

      final initialMessage = await messaging.getInitialMessage();
      _handleOpenedMessage(initialMessage);
    } catch (error) {
      debugPrint('FCM setup incomplete: $error');
    }
  }

  void _listenToAuthStateChanges() {
    final auth = _supabaseClient?.auth;
    if (auth == null) return;

    _authSubscription ??= auth.onAuthStateChange.listen(
      (state) {
        final event = state.event;
        final userId = state.session?.user.id;

        if (event == AuthChangeEvent.signedOut) {
          unawaited(_enqueueTokenSync(_deviceTokens.deactivateRegistered));
          return;
        }

        if (event == AuthChangeEvent.passwordRecovery) return;
        if (userId == null) return;

        if (event == AuthChangeEvent.signedIn ||
            event == AuthChangeEvent.initialSession) {
          unawaited(notificationRepository.loadPreferences(forceRefresh: true));
        }

        final force = event == AuthChangeEvent.signedIn;
        unawaited(
          _enqueueTokenSync(() => _performTokenSync(userId, force: force)),
        );
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Notification auth listener error: $error');
      },
    );

    final currentUserId = _currentUserId;
    if (currentUserId != null) {
      unawaited(_enqueueTokenSync(() => _performTokenSync(currentUserId)));
    }
  }

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    unawaited(notificationRepository.loadNotifications());
    if (!_localReady) return;
    if (!await notificationRepository.getPushNotificationsEnabled()) return;
    final title = message.notification?.title ?? 'UrbanHeat AI';
    final body = message.notification?.body ?? '';
    final route = _routeFromMessage(message);
    try {
      await _localNotifications.show(
        id: message.hashCode & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _androidChannel.id,
            _androidChannel.name,
            channelDescription: _androidChannel.description,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        payload: route,
      );
    } catch (error) {
      debugPrint('Unable to display foreground local notification: $error');
    }
  }

  void _handleOpenedMessage(RemoteMessage? message) {
    if (message == null) return;
    final route = _routeFromMessage(message);
    if (route != null) {
      _onNavigate?.call(route);
    }
  }

  String? _routeFromMessage(RemoteMessage message) {
    final raw = message.data['action_route'] ?? message.data['target_route'];
    return sanitizeInternalRoute(raw?.toString());
  }

  Future<void> registerTokenForCurrentUser([String? explicitToken]) async {
    final userId = _currentUserId;
    if (userId == null) return;
    await _enqueueTokenSync(
      () => _performTokenSync(userId, token: explicitToken, force: true),
    );
  }

  Future<void> clearDeviceTokenForCurrentUser({String? userId}) async {
    final resolvedUserId =
        userId ?? _currentUserId ?? _deviceTokens.registeredUserId;
    var token = _deviceTokens.registeredToken ?? _currentToken;
    if ((token == null || token.isEmpty) && _firebaseReady) {
      token = await _resolveToken();
    }
    if (resolvedUserId == null || token == null || token.isEmpty) {
      return _enqueueTokenSync(() async {
        await _deviceTokens.deactivateRegistered();
      });
    }
    await _enqueueTokenSync(
      () => _deviceTokens.clear(userId: resolvedUserId, token: token!),
    );
  }

  Future<bool> requestSystemPermission() async {
    var granted = _systemPermissionGranted;
    if (_firebaseReady) {
      try {
        final settings = await FirebaseMessaging.instance.requestPermission();
        granted =
            settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
      } catch (error) {
        debugPrint('FCM permission request failed: $error');
      }
    }

    final androidPlugin = _androidPlugin;
    if (androidPlugin != null) {
      try {
        final requested = await androidPlugin.requestNotificationsPermission();
        final enabled = await androidPlugin.areNotificationsEnabled();
        if (enabled != null) {
          granted = enabled;
        } else if (requested != null) {
          granted = granted && requested;
        }
      } catch (error) {
        debugPrint('Local notification permission request failed: $error');
      }
    }

    _systemPermissionGranted = granted;
    return granted;
  }

  Future<void> _enqueueTokenSync(Future<void> Function() task) {
    final next = _tokenSyncQueue.then((_) async {
      try {
        await task();
      } catch (error) {
        debugPrint('Device token sync skipped: $error');
      }
    });
    _tokenSyncQueue = next;
    return next;
  }

  Future<void> _performTokenSync(
    String userId, {
    String? token,
    bool force = false,
  }) async {
    if (!_firebaseReady) return;
    final resolvedToken = await _resolveToken(token);
    if (resolvedToken == null || resolvedToken.isEmpty) return;

    final activeUserId = _currentUserId;
    if (activeUserId != userId) return;
    await _deviceTokens.sync(
      userId: userId,
      token: resolvedToken,
      force: force,
    );
  }

  Future<String?> _resolveToken([String? explicitToken]) async {
    if (explicitToken != null && explicitToken.isNotEmpty) {
      _currentToken = explicitToken;
      return explicitToken;
    }
    if (_currentToken != null && _currentToken!.isNotEmpty) {
      return _currentToken;
    }
    if (!_firebaseReady) return null;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        _currentToken = token;
      }
      return _currentToken;
    } catch (error) {
      debugPrint('Unable to read FCM token: $error');
      return null;
    }
  }

  Future<void> _upsertToken(String userId, String token) async {
    final client = _supabaseClient;
    if (client == null) return;
    await client.from('user_device_tokens').upsert({
      'user_id': userId,
      'token': token,
      'platform': kIsWeb ? 'web' : 'android',
      'is_active': true,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'user_id,token');
  }

  Future<void> _deactivateToken(String userId, {String? token}) async {
    final client = _supabaseClient;
    final resolvedToken = token ?? _currentToken;
    if (client == null || resolvedToken == null || resolvedToken.isEmpty) {
      return;
    }
    await client
        .from('user_device_tokens')
        .update({
          'is_active': false,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('user_id', userId)
        .eq('token', resolvedToken);
  }

  @override
  Future<void> scheduleReminder(PlanningItem item) async {
    if (!_localReady || item.status == PlanningStatus.completed) return;
    final scheduled = item.scheduledAt;
    if (!scheduled.isAfter(DateTime.now())) return;
    try {
      await _localNotifications.zonedSchedule(
        id: _reminderId(item.id),
        title: 'Planning Reminder: ${item.title}',
        body: item.description.isNotEmpty
            ? item.description
            : 'Scheduled mitigation planning task is due.',
        scheduledDate: tz.TZDateTime.from(scheduled, tz.local),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _androidChannel.id,
            _androidChannel.name,
            channelDescription: _androidChannel.description,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: '/planning',
      );
    } catch (error) {
      debugPrint('Unable to schedule local reminder: $error');
    }
  }

  @override
  Future<void> cancelReminder(String planningId) async {
    if (!_localReady) return;
    try {
      await _localNotifications.cancel(id: _reminderId(planningId));
    } catch (error) {
      debugPrint('Unable to cancel local reminder: $error');
    }
  }

  int _reminderId(String planningId) => planningId.hashCode & 0x7fffffff;

  AndroidFlutterLocalNotificationsPlugin? get _androidPlugin =>
      _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

  String? get _currentUserId {
    final client = _supabaseClient;
    if (client == null || client.auth.currentSession == null) return null;
    return client.auth.currentUser?.id;
  }

  SupabaseClient? get _supabaseClient {
    try {
      final supabase = Supabase.instance;
      return supabase.isInitialized ? supabase.client : null;
    } on AssertionError {
      return null;
    }
  }
}

final pushNotificationService = PushNotificationService();
