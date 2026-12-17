import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:urbanheat_ai/core/notifications/push_notification_service.dart';
import 'package:urbanheat_ai/data/models/planning_model.dart';
import 'package:urbanheat_ai/data/repositories/notification_repository.dart';
import 'package:urbanheat_ai/data/repositories/planning_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NotificationRepository', () {
    test(
      'keeps notification caches separate for authenticated accounts',
      () async {
        SharedPreferences.setMockInitialValues({
          'urbanheat_notifications_account-a': '[${_notificationJson('a-1')}]',
          'urbanheat_notifications_account-b': '[${_notificationJson('b-1')}]',
        });
        final preferences = await SharedPreferences.getInstance();

        final accountA = NotificationRepository(
          preferences: preferences,
          remoteStore: FakeNotificationRemoteStore(
            userId: 'account-a',
            failFetch: true,
          ),
        );
        final accountB = NotificationRepository(
          preferences: preferences,
          remoteStore: FakeNotificationRemoteStore(
            userId: 'account-b',
            failFetch: true,
          ),
        );

        expect((await accountA.loadNotifications()).single.id, 'a-1');
        expect((await accountB.loadNotifications()).single.id, 'b-1');
      },
    );

    test('uses the guest namespace and provides demo notifications', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final repository = NotificationRepository(
        preferences: preferences,
        remoteStore: FakeNotificationRemoteStore(),
      );

      final notifications = await repository.loadNotifications();

      expect(notifications, hasLength(3));
      expect(preferences.getString('urbanheat_notifications_guest'), isNotNull);
    });

    test('works in guest mode before Supabase is initialized', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final repository = NotificationRepository(preferences: preferences);

      expect(await repository.loadNotifications(), hasLength(3));
    });

    test(
      'remote empty results replace cached and demo notifications',
      () async {
        SharedPreferences.setMockInitialValues({
          'urbanheat_notifications_account-a': '[${_notificationJson('old')}]',
        });
        final preferences = await SharedPreferences.getInstance();
        final repository = NotificationRepository(
          preferences: preferences,
          remoteStore: FakeNotificationRemoteStore(userId: 'account-a'),
        );

        expect(await repository.loadNotifications(), isEmpty);
        expect(
          preferences.getString('urbanheat_notifications_account-a'),
          '[]',
        );
      },
    );

    test('read updates are remotely scoped and locally persisted', () async {
      SharedPreferences.setMockInitialValues({
        'urbanheat_notifications_account-a': '[${_notificationJson('n-1')}]',
      });
      final preferences = await SharedPreferences.getInstance();
      final remote = FakeNotificationRemoteStore(userId: 'account-a');
      final repository = NotificationRepository(
        preferences: preferences,
        remoteStore: remote,
      );

      expect(
        await repository.markAsRead('n-1'),
        NotificationWriteResult.synced,
      );
      expect(remote.readIds, ['n-1']);
      expect(remote.readUsers, ['account-a']);
      expect(
        preferences
            .getString('urbanheat_notifications_account-a')
            ?.contains('"is_read":true'),
        isTrue,
      );

      expect(await repository.markAllAsRead(), NotificationWriteResult.synced);
      expect(remote.markAllUsers, ['account-a']);
      expect(
        preferences
            .getString('urbanheat_notifications_account-a')
            ?.contains('"is_read":false'),
        isFalse,
      );
    });

    test(
      'remote read errors fall back to local state without throwing',
      () async {
        SharedPreferences.setMockInitialValues({
          'urbanheat_notifications_account-a': '[${_notificationJson('n-1')}]',
        });
        final preferences = await SharedPreferences.getInstance();
        final remote =
            FakeNotificationRemoteStore(userId: 'account-a', failWrites: true)
              ..notifications.add(
                jsonDecode(_notificationJson('n-1')) as Map<String, dynamic>,
              );
        final repository = NotificationRepository(
          preferences: preferences,
          remoteStore: remote,
        );

        expect(
          await repository.markAsRead('n-1'),
          NotificationWriteResult.localOnly,
        );
        expect(
          preferences
              .getString('urbanheat_notifications_account-a')
              ?.contains('"is_read":true'),
          isTrue,
        );
        expect((await repository.loadNotifications()).single.isRead, isTrue);
      },
    );

    test('empty list produces zero unread count on notifier', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final repository = NotificationRepository(
        preferences: preferences,
        remoteStore: FakeNotificationRemoteStore(userId: 'account-a'),
      );

      expect(await repository.getUnreadCount(), 0);
      expect(repository.unreadCountNotifier.value, 0);
    });

    test(
      'one unread notification produces unread count 1 and reading clears it',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final remote = FakeNotificationRemoteStore(userId: 'account-a')
          ..notifications.add(
            jsonDecode(_notificationJson('n-unread')) as Map<String, dynamic>,
          );
        final repository = NotificationRepository(
          preferences: preferences,
          remoteStore: remote,
        );

        await repository.loadNotifications();
        expect(repository.unreadCountNotifier.value, 1);

        await repository.markAsRead('n-unread');
        expect(repository.unreadCountNotifier.value, 0);
      },
    );

    test('markAllAsRead clears unread count notifier', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final remote = FakeNotificationRemoteStore(userId: 'account-a')
        ..notifications.addAll([
          jsonDecode(_notificationJson('n-1')) as Map<String, dynamic>,
          jsonDecode(_notificationJson('n-2')) as Map<String, dynamic>,
        ]);
      final repository = NotificationRepository(
        preferences: preferences,
        remoteStore: remote,
      );

      await repository.loadNotifications();
      expect(repository.unreadCountNotifier.value, 2);

      await repository.markAllAsRead();
      expect(repository.unreadCountNotifier.value, 0);
    });

    test(
      'remote errors fall back safely without showing stale unread counts',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final repository = NotificationRepository(
          preferences: preferences,
          remoteStore: FakeNotificationRemoteStore(
            userId: 'account-a',
            failFetch: true,
          ),
        );
        repository.unreadCountNotifier.value = 5;

        final loaded = await repository.loadNotifications();
        expect(loaded, isEmpty);
        expect(repository.unreadCountNotifier.value, 0);
      },
    );

    test('persists notification preference and deduplicates real event notifications', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final repository = NotificationRepository(
        preferences: preferences,
        remoteStore: FakeNotificationRemoteStore(
          userId: 'account-a',
          failFetch: true,
        ),
      );

      expect(await repository.getInAppNotificationsEnabled(), isTrue);
      expect(
        await repository.recordEventNotificationIfNew(
          type: 'prediction_update',
          title: 'Weekly prediction available',
          message: 'New Model 1 & Model 2 output for 2026-09-28.',
          targetWeek: '2026-09-28',
          gridId: 1,
        ),
        isTrue,
      );
      expect(
        await repository.recordEventNotificationIfNew(
          type: 'prediction_update',
          title: 'Weekly prediction available',
          message: 'Duplicate rebuild event.',
          targetWeek: '2026-09-28',
          gridId: 1,
        ),
        isFalse,
      );
      expect(
        await repository.recordEventNotificationIfNew(
          type: 'calibration',
          title: 'Calibration',
          message: 'Should never be fabricated.',
          targetWeek: '2026-09-28',
        ),
        isFalse,
      );
      expect(repository.unreadCountNotifier.value, 1);

      await repository.setInAppNotificationsEnabled(false);
      expect(await repository.getInAppNotificationsEnabled(), isFalse);
      expect(
        await repository.recordEventNotificationIfNew(
          type: 'hotspot',
          title: 'Hotspot alert',
          message: 'Should not fire when disabled.',
          targetWeek: '2026-10-05',
          gridId: 2,
        ),
        isFalse,
      );

      await repository.clearUserSessionCache('account-a');
      expect(repository.unreadCountNotifier.value, 0);
      expect(
        preferences.getString('urbanheat_notifications_account-a'),
        isNull,
      );
    });

    test('stores in-app and push preferences independently', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final remote = FakeNotificationRemoteStore(userId: 'account-a');
      final repository = NotificationRepository(
        preferences: preferences,
        remoteStore: remote,
      );

      expect(await repository.getInAppNotificationsEnabled(), isTrue);
      expect(await repository.getPushNotificationsEnabled(), isTrue);

      await repository.setPushNotificationsEnabled(false);
      expect(await repository.getInAppNotificationsEnabled(), isTrue);
      expect(await repository.getPushNotificationsEnabled(), isFalse);
      expect(remote.preferences['account-a'], {
        'in_app_enabled': true,
        'push_enabled': false,
      });

      await repository.setInAppNotificationsEnabled(false);
      expect(await repository.getInAppNotificationsEnabled(), isFalse);
      expect(await repository.getPushNotificationsEnabled(), isFalse);
      expect(remote.preferenceWrites.last, {
        'user_id': 'account-a',
        'in_app_enabled': false,
        'push_enabled': false,
      });
    });

    test('restores remote preferences into the local account cache', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final remote = FakeNotificationRemoteStore(userId: 'account-a')
        ..preferences['account-a'] = {
          'in_app_enabled': false,
          'push_enabled': true,
        };
      final repository = NotificationRepository(
        preferences: preferences,
        remoteStore: remote,
      );

      final loaded = await repository.loadPreferences(forceRefresh: true);

      expect(loaded.inAppEnabled, isFalse);
      expect(loaded.pushEnabled, isTrue);
      expect(
        preferences.getBool('urbanheat_notifications_in_app_account-a'),
        isFalse,
      );
      expect(
        preferences.getBool('urbanheat_notifications_push_account-a'),
        isTrue,
      );
    });

    test(
      'falls back to persisted preferences when remote is unavailable',
      () async {
        SharedPreferences.setMockInitialValues({
          'urbanheat_notifications_in_app_account-a': false,
          'urbanheat_notifications_push_account-a': true,
        });
        final preferences = await SharedPreferences.getInstance();
        final repository = NotificationRepository(
          preferences: preferences,
          remoteStore: FakeNotificationRemoteStore(
            userId: 'account-a',
            failFetch: true,
          ),
        );

        final loaded = await repository.loadPreferences(forceRefresh: true);

        expect(loaded.inAppEnabled, isFalse);
        expect(loaded.pushEnabled, isTrue);
      },
    );

    test('keeps preferences isolated between accounts', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final remoteA = FakeNotificationRemoteStore(userId: 'account-a')
        ..preferences['account-a'] = {
          'in_app_enabled': false,
          'push_enabled': true,
        };
      final remoteB = FakeNotificationRemoteStore(userId: 'account-b')
        ..preferences['account-b'] = {
          'in_app_enabled': true,
          'push_enabled': false,
        };

      final accountA = NotificationRepository(
        preferences: preferences,
        remoteStore: remoteA,
      );
      final accountB = NotificationRepository(
        preferences: preferences,
        remoteStore: remoteB,
      );

      expect(
        (await accountA.loadPreferences(forceRefresh: true)).inAppEnabled,
        isFalse,
      );
      expect(
        (await accountB.loadPreferences(forceRefresh: true)).pushEnabled,
        isFalse,
      );
      expect(
        preferences.getBool('urbanheat_notifications_in_app_account-a'),
        isFalse,
      );
      expect(
        preferences.getBool('urbanheat_notifications_in_app_account-b'),
        isTrue,
      );
    });
  });

  group('PlanningRepository', () {
    test('creates stable UUID-shaped planning IDs', () {
      final first = PlanningItem.newId();
      final second = PlanningItem.newId();
      final uuidV4 = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-'
        r'[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );

      expect(uuidV4.hasMatch(first), isTrue);
      expect(uuidV4.hasMatch(second), isTrue);
      expect(first, isNot(second));
    });

    test('write payload permits database-generated IDs', () {
      final now = DateTime.utc(2026, 1, 1);
      final item = PlanningItem(
        id: '',
        userId: 'untrusted-ui-user',
        title: 'Database-generated ID',
        description: '',
        scheduledAt: now.add(const Duration(days: 1)),
        status: PlanningStatus.upcoming,
        createdAt: now,
        updatedAt: now,
      );

      final payload = planningWritePayload(item, 'account-a');

      expect(payload.containsKey('id'), isFalse);
      expect(payload['user_id'], 'account-a');
    });

    test('keeps planning caches separate for authenticated accounts', () async {
      SharedPreferences.setMockInitialValues({
        'urbanheat_plannings_account-a': '[${_planningJson('a-1', 'A')}]',
        'urbanheat_plannings_account-b': '[${_planningJson('b-1', 'B')}]',
      });
      final preferences = await SharedPreferences.getInstance();
      final accountA = PlanningRepository(
        preferences: preferences,
        remoteStore: FakePlanningRemoteStore(
          userId: 'account-a',
          failFetch: true,
        ),
      );
      final accountB = PlanningRepository(
        preferences: preferences,
        remoteStore: FakePlanningRemoteStore(
          userId: 'account-b',
          failFetch: true,
        ),
      );

      expect((await accountA.loadPlannings()).single.id, 'a-1');
      expect((await accountB.loadPlannings()).single.id, 'b-1');
    });

    test('guest planning uses guest cache and demo data', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final repository = PlanningRepository(
        preferences: preferences,
        remoteStore: FakePlanningRemoteStore(),
      );

      expect(await repository.loadPlannings(), hasLength(3));
      expect(preferences.getString('urbanheat_plannings_guest'), isNotNull);
    });

    test(
      'supports remote planning insert, update, completion, and delete',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final remote = FakePlanningRemoteStore(userId: 'account-a');
        final repository = PlanningRepository(
          preferences: preferences,
          remoteStore: remote,
        );
        final now = DateTime.now();
        final newItem = PlanningItem(
          id: 'temporary-id',
          userId: 'untrusted-user-value',
          title: 'Review hotspot',
          description: '',
          scheduledAt: now.add(const Duration(days: 1)),
          status: PlanningStatus.upcoming,
          createdAt: now,
          updatedAt: now,
        );

        expect(
          await repository.savePlanning(newItem),
          PlanningWriteResult.synced,
        );
        expect(remote.insertUsers, ['account-a']);
        final inserted = (await repository.loadPlannings()).single;
        expect(inserted.id, 'remote-1');
        expect(inserted.userId, 'account-a');

        expect(
          await repository.savePlanning(inserted.copyWith(title: 'Updated')),
          PlanningWriteResult.synced,
        );
        expect(remote.updateIds, ['remote-1']);
        expect(remote.updateUsers, ['account-a']);

        expect(
          await repository.markCompleted('remote-1'),
          PlanningWriteResult.synced,
        );
        expect(remote.completedIds, ['remote-1']);
        expect(remote.completedUsers, ['account-a']);
        expect(
          (await repository.loadPlannings()).single.status,
          PlanningStatus.completed,
        );

        expect(
          await repository.deletePlanning('remote-1'),
          PlanningWriteResult.synced,
        );
        expect(remote.deletedIds, ['remote-1']);
        expect(remote.deletedUsers, ['account-a']);
      },
    );

    test(
      'reminder creation, edit, completion, and deletion sync local scheduler',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final scheduler = _FakeReminderScheduler();
        final notifications = NotificationRepository(
          preferences: preferences,
          remoteStore: FakeNotificationRemoteStore(
            userId: 'account-a',
            failFetch: true,
          ),
        );
        final repository = PlanningRepository(
          preferences: preferences,
          remoteStore: FakePlanningRemoteStore(userId: 'account-a'),
          reminderScheduler: scheduler,
          notifications: notifications,
        );
        final now = DateTime.now();
        final item = PlanningItem(
          id: 'tmp-1',
          userId: 'account-a',
          title: 'Canopy Audit',
          description: 'Inspect corridor',
          scheduledAt: now.add(const Duration(days: 2)),
          status: PlanningStatus.upcoming,
          createdAt: now,
          updatedAt: now,
        );

        await repository.savePlanning(item);
        expect(scheduler.scheduledIds, ['remote-1']);
        expect(notifications.unreadCountNotifier.value, 1);

        final saved = (await repository.loadPlannings()).single;
        await repository.savePlanning(saved.copyWith(title: 'Updated Audit'));
        expect(scheduler.scheduledIds, ['remote-1', 'remote-1']);
        expect(notifications.unreadCountNotifier.value, 1);

        await repository.markCompleted('remote-1');
        expect(scheduler.cancelledIds, ['remote-1']);

        await repository.deletePlanning('remote-1');
        expect(scheduler.cancelledIds, ['remote-1', 'remote-1']);
      },
    );

    test('empty remote results do not show cached account data', () async {
      SharedPreferences.setMockInitialValues({
        'urbanheat_plannings_account-a':
            '[${_planningJson('cached', 'Cached')}]',
      });
      final preferences = await SharedPreferences.getInstance();
      final repository = PlanningRepository(
        preferences: preferences,
        remoteStore: FakePlanningRemoteStore(userId: 'account-a'),
      );

      expect(await repository.loadPlannings(), isEmpty);
      expect(preferences.getString('urbanheat_plannings_account-a'), '[]');
    });

    test('pending local upserts synchronize before loading', () async {
      SharedPreferences.setMockInitialValues({
        'urbanheat_plannings_account-a':
            '[${_planningJson('local-1', 'Offline planning')}]',
        'urbanheat_plannings_pending_account-a': '{"local-1":"upsert"}',
      });
      final preferences = await SharedPreferences.getInstance();
      final repository = PlanningRepository(
        preferences: preferences,
        remoteStore: FakePlanningRemoteStore(userId: 'account-a'),
      );

      final plannings = await repository.loadPlannings();

      expect(plannings.single.id, 'local-1');
      expect(plannings.single.title, 'Offline planning');
      expect(
        preferences.getString('urbanheat_plannings_pending_account-a'),
        isNull,
      );
    });

    test('pending local deletes synchronize before loading', () async {
      SharedPreferences.setMockInitialValues({
        'urbanheat_plannings_account-a':
            '[${_planningJson('local-1', 'Deleted planning')}]',
        'urbanheat_plannings_pending_account-a': '{"local-1":"delete"}',
      });
      final preferences = await SharedPreferences.getInstance();
      final repository = PlanningRepository(
        preferences: preferences,
        remoteStore: FakePlanningRemoteStore(userId: 'account-a'),
      );

      expect(await repository.loadPlannings(), isEmpty);
      expect(
        preferences.getString('urbanheat_plannings_pending_account-a'),
        isNull,
      );
    });

    test(
      'failed pending upsert remains persisted for a later retry',
      () async {
        SharedPreferences.setMockInitialValues({
          'urbanheat_plannings_account-a':
              '[${_planningJson('local-1', 'Offline planning')}]',
          'urbanheat_plannings_pending_account-a':
              '{"local-1":{"operation":"upsert","updated_at":"2026-01-01T00:00:00Z"}}',
        });
        final preferences = await SharedPreferences.getInstance();
        final remote = FakePlanningRemoteStore(
          userId: 'account-a',
          failWrites: true,
        );
        final firstRepository = PlanningRepository(
          preferences: preferences,
          remoteStore: remote,
        );

        final failed = await firstRepository.synchronizePending();
        expect(failed.status, PlanningSyncStatus.partialFailure);
        expect(
          preferences.getString('urbanheat_plannings_pending_account-a'),
          isNotNull,
        );

        remote.failWrites = false;
        final restartedRepository = PlanningRepository(
          preferences: preferences,
          remoteStore: remote,
        );
        final synced = await restartedRepository.synchronizePending();

        expect(synced.status, PlanningSyncStatus.synced);
        expect(
          preferences.getString('urbanheat_plannings_pending_account-a'),
          isNull,
        );
        expect(remote.rows.single['id'], 'local-1');
        expect(remote.rows.single['title'], 'Offline planning');
      },
    );

    test(
      'pending synchronization preserves newer remote data',
      () async {
        SharedPreferences.setMockInitialValues({
          'urbanheat_plannings_account-a':
              '[${_planningJson('local-1', 'Stale local title')}]',
          'urbanheat_plannings_pending_account-a':
              '{"local-1":{"operation":"upsert","updated_at":"2026-01-01T00:00:00Z"}}',
        });
        final preferences = await SharedPreferences.getInstance();
        final remote = FakePlanningRemoteStore(userId: 'account-a');
        final remoteRow =
            jsonDecode(_planningJson('local-1', 'Newer remote title'))
                as Map<String, dynamic>;
        remoteRow['updated_at'] = '2026-01-02T00:00:00Z';
        remote.rows.add(remoteRow);
        final repository = PlanningRepository(
          preferences: preferences,
          remoteStore: remote,
        );

        final result = await repository.synchronizePending();

        expect(result.status, PlanningSyncStatus.conflict);
        expect(result.conflictCount, 1);
        expect(
          preferences.getString('urbanheat_plannings_pending_account-a'),
          isNull,
        );
        expect(remote.rows.single['title'], 'Newer remote title');
        expect(
          (await repository.loadPlannings()).single.title,
          'Newer remote title',
        );
      },
    );

    test(
      'failed pending delete remains queued for a later retry',
      () async {
        SharedPreferences.setMockInitialValues({
          'urbanheat_plannings_account-a':
              '[${_planningJson('local-1', 'Deleted planning')}]',
          'urbanheat_plannings_pending_account-a':
              '{"local-1":{"operation":"delete","updated_at":"2026-01-02T00:00:00Z"}}',
        });
        final preferences = await SharedPreferences.getInstance();
        final remote = FakePlanningRemoteStore(
          userId: 'account-a',
          failWrites: true,
        );
        remote.rows.add(
          jsonDecode(_planningJson('local-1', 'Deleted planning'))
              as Map<String, dynamic>,
        );
        final repository = PlanningRepository(
          preferences: preferences,
          remoteStore: remote,
        );

        final failed = await repository.synchronizePending();
        expect(failed.status, PlanningSyncStatus.partialFailure);
        expect(
          preferences.getString('urbanheat_plannings_pending_account-a'),
          isNotNull,
        );

        remote.failWrites = false;
        final retried = await repository.synchronizePending();
        expect(retried.status, PlanningSyncStatus.synced);
        expect(remote.rows, isEmpty);
        expect(
          preferences.getString('urbanheat_plannings_pending_account-a'),
          isNull,
        );
      },
    );

    test(
      'remote errors preserve local CRUD fallback without throwing',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final remote =
            FakePlanningRemoteStore(
                userId: 'account-a',
                failFetch: true,
                failWrites: true,
              )
              ..rows.add(
                jsonDecode(_planningJson('local-1', 'Stale remote value'))
                    as Map<String, dynamic>,
              );
        final repository = PlanningRepository(
          preferences: preferences,
          remoteStore: remote,
        );
        final now = DateTime.now();
        final item = PlanningItem(
          id: 'local-1',
          userId: 'account-a',
          title: 'Local fallback',
          description: '',
          scheduledAt: now.add(const Duration(days: 1)),
          status: PlanningStatus.upcoming,
          createdAt: now,
          updatedAt: now,
        );

        expect(await repository.loadPlannings(), isEmpty);
        expect(
          await repository.savePlanning(item),
          PlanningWriteResult.localOnly,
        );
        expect(
          (await repository.loadPlannings()).single.title,
          'Local fallback',
        );
        remote.failFetch = false;
        expect(
          (await repository.loadPlannings()).single.title,
          'Local fallback',
        );
        expect(
          await repository.markCompleted('local-1'),
          PlanningWriteResult.localOnly,
        );
        expect(
          (await repository.loadPlannings()).single.status,
          PlanningStatus.completed,
        );
        expect(
          await repository.deletePlanning('local-1'),
          PlanningWriteResult.localOnly,
        );
        expect(await repository.loadPlannings(), isEmpty);
      },
    );
  });

  test('works in guest mode before Supabase is initialized', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final repository = PlanningRepository(preferences: preferences);

    expect(await repository.loadPlannings(), hasLength(3));
  });
}

String _notificationJson(String id) =>
    '{"id":"$id","user_id":"account-a","title":"Alert","message":"Message",'
    '"type":"general","is_read":false,"created_at":"2026-01-01T00:00:00Z"}';

String _planningJson(String id, String title) =>
    '{"id":"$id","user_id":"account-a","title":"$title","description":"",'
    '"scheduled_at":"2026-01-02T00:00:00Z","status":"upcoming",'
    '"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}';

class FakeNotificationRemoteStore implements NotificationRemoteStore {
  FakeNotificationRemoteStore({
    this.userId,
    this.failFetch = false,
    this.failWrites = false,
  });

  final String? userId;
  final bool failFetch;
  final bool failWrites;
  final List<String> readIds = [];
  final List<String> readUsers = [];
  final List<String> markAllUsers = [];
  final List<Map<String, dynamic>> notifications = [];
  final Map<String, Map<String, dynamic>> preferences = {};
  final List<Map<String, dynamic>> preferenceWrites = [];

  @override
  String? get authenticatedUserId => userId;

  @override
  Future<List<Map<String, dynamic>>> fetchNotifications(String userId) async {
    if (failFetch) throw Exception('network unavailable');
    return notifications;
  }

  @override
  Future<void> markNotificationRead(String id, String userId) async {
    if (failWrites) throw Exception('permission denied');
    readIds.add(id);
    readUsers.add(userId);
  }

  @override
  Future<void> markAllNotificationsRead(String userId) async {
    if (failWrites) throw Exception('permission denied');
    markAllUsers.add(userId);
  }

  @override
  Future<Map<String, dynamic>?> fetchPreferences(String userId) async {
    if (failFetch) throw Exception('network unavailable');
    return preferences[userId];
  }

  @override
  Future<void> upsertPreferences(
    String userId, {
    required bool inAppEnabled,
    required bool pushEnabled,
  }) async {
    if (failWrites) throw Exception('permission denied');
    final payload = {
      'in_app_enabled': inAppEnabled,
      'push_enabled': pushEnabled,
    };
    preferences[userId] = payload;
    preferenceWrites.add({'user_id': userId, ...payload});
  }
}

class _FakeReminderScheduler implements ReminderScheduler {
  final List<String> scheduledIds = [];
  final List<String> cancelledIds = [];

  @override
  Future<void> scheduleReminder(PlanningItem item) async {
    scheduledIds.add(item.id);
  }

  @override
  Future<void> cancelReminder(String planningId) async {
    cancelledIds.add(planningId);
  }
}

class FakePlanningRemoteStore implements PlanningRemoteStore {
  FakePlanningRemoteStore({
    this.userId,
    this.failFetch = false,
    this.failWrites = false,
  });

  final String? userId;
  bool failFetch;
  bool failWrites;
  final List<Map<String, dynamic>> rows = [];
  final List<String> insertUsers = [];
  final List<String> updateIds = [];
  final List<String> updateUsers = [];
  final List<String> deletedIds = [];
  final List<String> deletedUsers = [];
  final List<String> completedIds = [];
  final List<String> completedUsers = [];

  @override
  String? get authenticatedUserId => userId;

  @override
  Future<List<Map<String, dynamic>>> fetchPlannings(String userId) async {
    if (failFetch) throw Exception('network unavailable');
    return rows.where((row) => row['user_id'] == userId).toList();
  }

  @override
  Future<Map<String, dynamic>?> fetchPlanning(
    String id,
    String userId,
  ) async {
    if (failFetch) throw Exception('network unavailable');
    for (final row in rows) {
      if (row['id'] == id && row['user_id'] == userId) {
        return Map<String, dynamic>.from(row);
      }
    }
    return null;
  }

  @override
  Future<Map<String, dynamic>> insertPlanning(
    PlanningItem item,
    String userId,
  ) async {
    _failIfNeeded();
    insertUsers.add(userId);
    final row = item.toJson()
      ..['id'] = 'remote-${insertUsers.length}'
      ..['user_id'] = userId;
    rows.add(row);
    return row;
  }

  @override
  Future<Map<String, dynamic>?> updatePlanning(
    PlanningItem item,
    String userId,
  ) async {
    _failIfNeeded();
    updateIds.add(item.id);
    updateUsers.add(userId);
    for (var index = 0; index < rows.length; index++) {
      if (rows[index]['id'] == item.id && rows[index]['user_id'] == userId) {
        final row = item.toJson()..['user_id'] = userId;
        rows[index] = row;
        return row;
      }
    }
    return null;
  }

  @override
  Future<Map<String, dynamic>> upsertPlanning(
    PlanningItem item,
    String userId,
  ) async {
    _failIfNeeded();
    final row = item.toJson()..['user_id'] = userId;
    final index = rows.indexWhere(
      (candidate) =>
          candidate['id'] == item.id && candidate['user_id'] == userId,
    );
    if (index >= 0) {
      rows[index] = row;
    } else {
      rows.add(row);
    }
    return row;
  }

  @override
  Future<bool> deletePlanning(String id, String userId) async {
    _failIfNeeded();
    deletedIds.add(id);
    deletedUsers.add(userId);
    final existingCount = rows.length;
    rows.removeWhere((row) => row['id'] == id && row['user_id'] == userId);
    return rows.length < existingCount;
  }

  @override
  Future<bool> markPlanningCompleted(
    String id,
    String userId,
    DateTime updatedAt,
  ) async {
    _failIfNeeded();
    completedIds.add(id);
    completedUsers.add(userId);
    for (final row in rows) {
      if (row['id'] == id && row['user_id'] == userId) {
        row['status'] = PlanningStatus.completed.value;
        row['updated_at'] = updatedAt.toIso8601String();
        return true;
      }
    }
    return false;
  }

  void _failIfNeeded() {
    if (failWrites) throw Exception('permission denied');
  }
}
