import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/core/notifications/device_token_coordinator.dart';

void main() {
  late List<String> events;
  late DeviceTokenCoordinator coordinator;

  setUp(() {
    events = <String>[];
    coordinator = DeviceTokenCoordinator(
      activate: (userId, token) async {
        events.add('activate:$userId:$token');
      },
      deactivate: (userId, token) async {
        events.add('deactivate:$userId:$token');
      },
    );
  });

  test('activates token for the first authenticated user', () async {
    await coordinator.sync(userId: 'user-a', token: 'token-1');

    expect(coordinator.registeredUserId, 'user-a');
    expect(coordinator.registeredToken, 'token-1');
    expect(events, ['activate:user-a:token-1']);
  });

  test('does not re-activate an unchanged token', () async {
    await coordinator.sync(userId: 'user-a', token: 'token-1');
    await coordinator.sync(userId: 'user-a', token: 'token-1');

    expect(events, ['activate:user-a:token-1']);
  });

  test('force re-activates the same token', () async {
    await coordinator.sync(userId: 'user-a', token: 'token-1');
    await coordinator.sync(userId: 'user-a', token: 'token-1', force: true);

    expect(events, ['activate:user-a:token-1', 'activate:user-a:token-1']);
  });

  test('switching accounts deactivates the previous user token', () async {
    await coordinator.sync(userId: 'user-a', token: 'token-1');
    await coordinator.sync(userId: 'user-b', token: 'token-1');

    expect(coordinator.registeredUserId, 'user-b');
    expect(events, [
      'activate:user-a:token-1',
      'activate:user-b:token-1',
      'deactivate:user-a:token-1',
    ]);
  });

  test('token refresh deactivates the previous token', () async {
    await coordinator.sync(userId: 'user-a', token: 'token-1');
    await coordinator.sync(userId: 'user-a', token: 'token-2');

    expect(coordinator.registeredToken, 'token-2');
    expect(events, [
      'activate:user-a:token-1',
      'activate:user-a:token-2',
      'deactivate:user-a:token-1',
    ]);
  });

  test('failed account cleanup remains queued for retry', () async {
    var failDeactivation = true;
    coordinator = DeviceTokenCoordinator(
      activate: (userId, token) async {
        events.add('activate:$userId:$token');
      },
      deactivate: (userId, token) async {
        events.add('deactivate:$userId:$token');
        if (failDeactivation) throw StateError('deactivation failed');
      },
    );
    await coordinator.sync(userId: 'user-a', token: 'token-1');

    await expectLater(
      coordinator.sync(userId: 'user-b', token: 'token-1'),
      throwsA(isA<StateError>()),
    );
    expect(coordinator.registeredUserId, 'user-b');

    failDeactivation = false;
    await coordinator.sync(userId: 'user-b', token: 'token-1');

    expect(coordinator.registeredUserId, 'user-b');
    expect(events, [
      'activate:user-a:token-1',
      'activate:user-b:token-1',
      'deactivate:user-a:token-1',
      'deactivate:user-a:token-1',
    ]);
  });

  test('logout cleanup deactivates and clears the registered token', () async {
    await coordinator.sync(userId: 'user-a', token: 'token-1');
    await coordinator.deactivateRegistered();

    expect(coordinator.registeredUserId, isNull);
    expect(coordinator.registeredToken, isNull);
    expect(events, ['activate:user-a:token-1', 'deactivate:user-a:token-1']);
  });

  test('clear deactivates an explicit user token', () async {
    await coordinator.sync(userId: 'user-a', token: 'token-1');
    await coordinator.clear(userId: 'user-a', token: 'token-1');

    expect(coordinator.registeredUserId, isNull);
    expect(events, ['activate:user-a:token-1', 'deactivate:user-a:token-1']);
  });

  test(
    'clear deactivates both explicit and stale registered account tokens',
    () async {
      await coordinator.sync(userId: 'user-a', token: 'token-1');

      await coordinator.clear(userId: 'user-b', token: 'token-1');

      expect(coordinator.registeredUserId, isNull);
      expect(events, [
        'activate:user-a:token-1',
        'deactivate:user-b:token-1',
        'deactivate:user-a:token-1',
      ]);
    },
  );

  test('empty identifiers are ignored', () async {
    await coordinator.sync(userId: '', token: 'token-1');
    await coordinator.sync(userId: 'user-a', token: '');
    await coordinator.clear(userId: '', token: '');

    expect(events, isEmpty);
  });
}
