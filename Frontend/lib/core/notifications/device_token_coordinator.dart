typedef DeviceTokenAction = Future<void> Function(String userId, String token);

class DeviceTokenCoordinator {
  DeviceTokenCoordinator({required this.activate, required this.deactivate});

  final DeviceTokenAction activate;
  final DeviceTokenAction deactivate;

  final Set<(String, String)> _pendingDeactivations = {};
  String? _registeredUserId;
  String? _registeredToken;

  String? get registeredUserId => _registeredUserId;
  String? get registeredToken => _registeredToken;

  Future<void> sync({
    required String userId,
    required String token,
    bool force = false,
  }) async {
    if (userId.isEmpty || token.isEmpty) return;
    if (!force && _registeredUserId == userId && _registeredToken == token) {
      await _deactivatePending();
      return;
    }

    final previousUserId = _registeredUserId;
    final previousToken = _registeredToken;
    await activate(userId, token);

    if (previousUserId != null &&
        previousToken != null &&
        (previousUserId != userId || previousToken != token)) {
      _pendingDeactivations.add((previousUserId, previousToken));
    }

    _registeredUserId = userId;
    _registeredToken = token;
    await _deactivatePending();
  }

  Future<void> clear({required String userId, required String token}) async {
    if (userId.isEmpty || token.isEmpty) return;
    _pendingDeactivations.add((userId, token));
    final registeredUserId = _registeredUserId;
    final registeredToken = _registeredToken;
    if (registeredUserId != null && registeredToken != null) {
      _pendingDeactivations.add((registeredUserId, registeredToken));
    }

    _registeredUserId = null;
    _registeredToken = null;
    await _deactivatePending();
  }

  Future<void> deactivateRegistered() async {
    final userId = _registeredUserId;
    final token = _registeredToken;
    if (userId != null &&
        token != null &&
        userId.isNotEmpty &&
        token.isNotEmpty) {
      _pendingDeactivations.add((userId, token));
    }
    _registeredUserId = null;
    _registeredToken = null;
    await _deactivatePending();
  }

  Future<void> _deactivatePending() async {
    for (final (userId, token) in _pendingDeactivations.toList()) {
      await deactivate(userId, token);
      _pendingDeactivations.remove((userId, token));
    }
  }
}
