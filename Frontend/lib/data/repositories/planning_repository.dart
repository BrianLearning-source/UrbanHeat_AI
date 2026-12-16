// ignore_for_file: prefer_initializing_formals

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/notifications/push_notification_service.dart';
import '../models/planning_model.dart';
import 'notification_repository.dart';

enum PlanningWriteResult { synced, localOnly, conflict }

enum PlanningSyncStatus { noPending, synced, partialFailure, conflict }

class PlanningSyncResult {
  const PlanningSyncResult({
    required this.status,
    required this.attemptedCount,
    required this.failedCount,
    required this.conflictCount,
  });

  final PlanningSyncStatus status;
  final int attemptedCount;
  final int failedCount;
  final int conflictCount;
}

Map<String, dynamic> planningWritePayload(
  PlanningItem item,
  String userId, {
  bool includeSourceContext = true,
}) {
  final payload = <String, dynamic>{
    'user_id': userId,
    'title': item.title,
    'description': item.description,
    'scheduled_at': item.scheduledAt.toUtc().toIso8601String(),
    'status': item.status.value,
    'created_at': item.createdAt.toUtc().toIso8601String(),
    'updated_at': item.updatedAt.toUtc().toIso8601String(),
  };
  if (item.id.isNotEmpty) {
    payload['id'] = item.id;
  }
  if (includeSourceContext && item.hasSourceContext) {
    payload['source_type'] = item.sourceType;
    payload['source_point_id'] = item.sourcePointId;
    payload['source_week_start'] = item.sourceWeekStart?.toIso8601String().substring(0, 10);
    payload['source_recommendation_id'] = item.sourceRecommendationId;
    payload['source_latitude'] = item.sourceLatitude;
    payload['source_longitude'] = item.sourceLongitude;
    payload['source_label'] = item.sourceLabel;
  }
  return payload;
}

bool _isMissingSourceContextColumnError(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains('source_') && (text.contains('column') || text.contains('schema cache') || text.contains('pgrst'));
}

abstract interface class PlanningRemoteStore {
  String? get authenticatedUserId;

  Future<List<Map<String, dynamic>>> fetchPlannings(String userId);

  Future<Map<String, dynamic>?> fetchPlanning(String id, String userId);

  Future<Map<String, dynamic>> insertPlanning(
    PlanningItem item,
    String userId,
  );

  Future<Map<String, dynamic>?> updatePlanning(
    PlanningItem item,
    String userId,
  );

  Future<Map<String, dynamic>> upsertPlanning(
    PlanningItem item,
    String userId,
  );

  Future<bool> deletePlanning(String id, String userId);

  Future<bool> markPlanningCompleted(
    String id,
    String userId,
    DateTime updatedAt,
  );
}

class SupabasePlanningRemoteStore implements PlanningRemoteStore {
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
  Future<List<Map<String, dynamic>>> fetchPlannings(String userId) async {
    final client = _requiredClient;
    _assertAuthenticatedUser(client, userId);
    final response = await client
        .from('user_plannings')
        .select()
        .eq('user_id', userId)
        .order('scheduled_at', ascending: true);
    return (response as List).cast<Map<String, dynamic>>();
  }

  @override
  Future<Map<String, dynamic>?> fetchPlanning(
    String id,
    String userId,
  ) async {
    final client = _requiredClient;
    _assertAuthenticatedUser(client, userId);
    return client
        .from('user_plannings')
        .select()
        .eq('id', id)
        .eq('user_id', userId)
        .maybeSingle();
  }

  @override
  Future<Map<String, dynamic>> insertPlanning(
    PlanningItem item,
    String userId,
  ) async {
    final client = _requiredClient;
    _assertAuthenticatedUser(client, userId);
    try {
      return await client
          .from('user_plannings')
          .insert(planningWritePayload(item, userId))
          .select()
          .single();
    } catch (e) {
      if (!_isMissingSourceContextColumnError(e) || !item.hasSourceContext) rethrow;
      return await client
          .from('user_plannings')
          .insert(planningWritePayload(item, userId, includeSourceContext: false))
          .select()
          .single();
    }
  }

  @override
  Future<Map<String, dynamic>?> updatePlanning(
    PlanningItem item,
    String userId,
  ) async {
    final client = _requiredClient;
    _assertAuthenticatedUser(client, userId);
    try {
      return await client
          .from('user_plannings')
          .update(planningWritePayload(item, userId)..remove('created_at'))
          .eq('id', item.id)
          .eq('user_id', userId)
          .select()
          .maybeSingle();
    } catch (e) {
      if (!_isMissingSourceContextColumnError(e) || !item.hasSourceContext) rethrow;
      return await client
          .from('user_plannings')
          .update(planningWritePayload(item, userId, includeSourceContext: false)..remove('created_at'))
          .eq('id', item.id)
          .eq('user_id', userId)
          .select()
          .maybeSingle();
    }
  }

  @override
  Future<Map<String, dynamic>> upsertPlanning(
    PlanningItem item,
    String userId,
  ) async {
    final client = _requiredClient;
    _assertAuthenticatedUser(client, userId);
    try {
      return await client
          .from('user_plannings')
          .upsert(planningWritePayload(item, userId), onConflict: 'id')
          .select()
          .single();
    } catch (e) {
      if (!_isMissingSourceContextColumnError(e) || !item.hasSourceContext) rethrow;
      return await client
          .from('user_plannings')
          .upsert(planningWritePayload(item, userId, includeSourceContext: false), onConflict: 'id')
          .select()
          .single();
    }
  }

  @override
  Future<bool> deletePlanning(String id, String userId) async {
    final client = _requiredClient;
    _assertAuthenticatedUser(client, userId);
    final response = await client
        .from('user_plannings')
        .delete()
        .eq('id', id)
        .eq('user_id', userId)
        .select('id');
    return (response as List).isNotEmpty;
  }

  @override
  Future<bool> markPlanningCompleted(
    String id,
    String userId,
    DateTime updatedAt,
  ) async {
    final client = _requiredClient;
    _assertAuthenticatedUser(client, userId);
    final response = await client
        .from('user_plannings')
        .update({
          'status': PlanningStatus.completed.value,
          'updated_at': updatedAt.toUtc().toIso8601String(),
        })
        .eq('id', id)
        .eq('user_id', userId)
        .select('id')
        .maybeSingle();
    return response != null;
  }

  void _assertAuthenticatedUser(SupabaseClient client, String userId) {
    final sessionUserId = client.auth.currentSession?.user.id;
    if (sessionUserId != userId) {
      throw StateError(
        'The authenticated session does not match the requested planning user.',
      );
    }
  }

  SupabaseClient get _requiredClient {
    final client = _client;
    if (client == null) {
      throw StateError('Supabase is not initialized.');
    }
    return client;
  }
}

class _PendingPlanningOperation {
  const _PendingPlanningOperation({
    required this.operation,
    required this.updatedAt,
  });

  final String operation;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'operation': operation,
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  factory _PendingPlanningOperation.fromStored(Object value) {
    if (value is String) {
      return _PendingPlanningOperation(
        operation: value,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
    }
    if (value is Map) {
      final operation = value['operation']?.toString();
      if (operation == 'upsert' || operation == 'delete') {
        return _PendingPlanningOperation(
          operation: operation!,
          updatedAt:
              DateTime.tryParse(value['updated_at']?.toString() ?? '')?.toUtc() ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        );
      }
    }
    throw const FormatException('Invalid planning pending operation.');
  }
}

class PlanningRepository {
  PlanningRepository({
    SharedPreferences? preferences,
    PlanningRemoteStore? remoteStore,
    ReminderScheduler? reminderScheduler,
    NotificationRepository? notifications,
  }) : _preferences = preferences,
       _remoteStore = remoteStore ?? SupabasePlanningRemoteStore(),
       _reminderScheduler = reminderScheduler ?? pushNotificationService,
       _notifications = notifications ?? notificationRepository;

  final SharedPreferences? _preferences;
  final PlanningRemoteStore _remoteStore;
  final ReminderScheduler _reminderScheduler;
  final NotificationRepository _notifications;
  bool _lastRemoteSyncFailed = false;

  bool get lastRemoteSyncFailed => _lastRemoteSyncFailed;

  Future<SharedPreferences> get _storage async =>
      _preferences ?? await SharedPreferences.getInstance();

  String _storageKey(String? userId) =>
      'urbanheat_plannings_${userId ?? 'guest'}';

  String _pendingKey(String userId) =>
      'urbanheat_plannings_pending_$userId';

  List<PlanningItem> get _seedPlannings => [
    PlanningItem(
      id: 'p-1',
      userId: 'guest',
      title: 'Review mitigation notes',
      description:
          'Summarize the hottest corridor findings and ranking update.',
      scheduledAt: DateTime.now().add(const Duration(days: 1, hours: 3)),
      status: PlanningStatus.upcoming,
      createdAt: DateTime.now().subtract(const Duration(days: 2)),
      updatedAt: DateTime.now().subtract(const Duration(days: 1)),
    ),
    PlanningItem(
      id: 'p-2',
      userId: 'guest',
      title: 'Canopy impact check',
      description: 'Inspect the shading density across commercial nodes.',
      scheduledAt: DateTime.now().add(const Duration(days: 4)),
      status: PlanningStatus.upcoming,
      createdAt: DateTime.now().subtract(const Duration(days: 4)),
      updatedAt: DateTime.now().subtract(const Duration(days: 1)),
    ),
    PlanningItem(
      id: 'p-3',
      userId: 'guest',
      title: 'Report final recommendation',
      description:
          'Finalize the mitigation brief for the next stakeholder review.',
      scheduledAt: DateTime.now().subtract(const Duration(days: 1)),
      status: PlanningStatus.completed,
      createdAt: DateTime.now().subtract(const Duration(days: 6)),
      updatedAt: DateTime.now().subtract(const Duration(days: 1)),
    ),
  ];

  Future<List<PlanningItem>> loadPlannings() async {
    final userId = _remoteStore.authenticatedUserId;
    if (userId != null) {
      await synchronizePending();
      try {
        final response = await _remoteStore.fetchPlannings(userId);
        final remotePlannings = response.map(PlanningItem.fromJson).toList();
        final pending = await _readPending(userId);
        final local = await _readLocalPlannings(userId);
        final localById = {for (final item in local) item.id: item};
        final remoteById = {for (final item in remotePlannings) item.id: item};

        final planningsById = {...remoteById};
        for (final entry in pending.entries) {
          if (entry.value.operation == 'delete') {
            planningsById.remove(entry.key);
          } else {
            final localItem = localById[entry.key];
            if (localItem != null) {
              planningsById[entry.key] = localItem;
            }
          }
        }
        final plannings = planningsById.values.toList()
          ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
        await _persistLocal(plannings, userId);
        _lastRemoteSyncFailed = false;
        return plannings;
      } catch (error) {
        _lastRemoteSyncFailed = true;
        debugPrint(
          'Unable to load remote plannings; using account cache: $error',
        );
        return _readLocalPlannings(userId);
      }
    }

    _lastRemoteSyncFailed = false;

    final localPlannings = await _readLocalPlannings(null);
    if (localPlannings.isNotEmpty) {
      return localPlannings;
    }

    final seeded = _seedPlannings;
    await _persistLocal(seeded, null);
    return seeded;
  }

  Future<PlanningSyncResult> synchronizePending() async {
    final userId = _remoteStore.authenticatedUserId;
    if (userId == null) {
      return const PlanningSyncResult(
        status: PlanningSyncStatus.noPending,
        attemptedCount: 0,
        failedCount: 0,
        conflictCount: 0,
      );
    }

    final pending = await _readPending(userId);
    if (pending.isEmpty) {
      return const PlanningSyncResult(
        status: PlanningSyncStatus.noPending,
        attemptedCount: 0,
        failedCount: 0,
        conflictCount: 0,
      );
    }

    final local = await _readLocalPlannings(userId);
    final localById = {for (final item in local) item.id: item};
    var failedCount = 0;
    var conflictCount = 0;

    for (final entry in pending.entries) {
      final id = entry.key;
      final operation = entry.value;
      try {
        if (operation.operation == 'delete') {
          final remote = await _remoteStore.fetchPlanning(id, userId);
          if (remote != null &&
              _updatedAt(remote).isAfter(operation.updatedAt.toUtc())) {
            conflictCount++;
            localById[id] = PlanningItem.fromJson(remote);
            await _removePending(userId, id);
            continue;
          }
          await _remoteStore.deletePlanning(id, userId);
          localById.remove(id);
          await _removePending(userId, id);
          continue;
        }

        final localItem = localById[id];
        if (localItem == null) {
          failedCount++;
          debugPrint(
            'Pending planning upsert $id has no local record; preserving it.',
          );
          continue;
        }

        final remote = await _remoteStore.fetchPlanning(id, userId);
        if (remote != null &&
            _updatedAt(remote).isAfter(localItem.updatedAt.toUtc())) {
          conflictCount++;
          localById[id] = PlanningItem.fromJson(remote);
          await _removePending(userId, id);
          continue;
        }

        final saved = await _remoteStore.upsertPlanning(localItem, userId);
        localById[id] = PlanningItem.fromJson(saved);
        await _removePending(userId, id);
      } catch (error) {
        failedCount++;
        debugPrint('Unable to synchronize pending planning $id: $error');
      }
    }

    await _persistLocal(localById.values.toList(), userId);
    final status = failedCount > 0
        ? PlanningSyncStatus.partialFailure
        : conflictCount > 0
        ? PlanningSyncStatus.conflict
        : PlanningSyncStatus.synced;
    return PlanningSyncResult(
      status: status,
      attemptedCount: pending.length,
      failedCount: failedCount,
      conflictCount: conflictCount,
    );
  }

  PlanningItem? findDuplicateFromSource(PlanningItem item, List<PlanningItem> existing) {
    if (!item.hasSourceContext) return null;
    for (final candidate in existing) {
      if (candidate.id == item.id) continue;
      if (candidate.status != PlanningStatus.upcoming) continue;
      if (candidate.sourceType == item.sourceType &&
          candidate.sourcePointId == item.sourcePointId &&
          candidate.sourceRecommendationId == item.sourceRecommendationId &&
          _sameDate(candidate.sourceWeekStart, item.sourceWeekStart)) {
        return candidate;
      }
    }
    return null;
  }

  bool _sameDate(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == b;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  Future<PlanningWriteResult> savePlanning(PlanningItem item) async {
    final userId = _remoteStore.authenticatedUserId;
    final existing = await _readLocalPlannings(userId);
    final existingIndex = existing.indexWhere(
      (planning) => planning.id == item.id,
    );

    if (userId != null) {
      try {
        final remote = await _remoteStore.fetchPlanning(item.id, userId);
        if (remote != null &&
            _updatedAt(remote).isAfter(item.updatedAt.toUtc())) {
          // Keep local pending copy for retry, but report conflict.
          await _storeLocalFallback(
            item,
            userId,
            existing,
            existingIndex,
            pendingOperation: 'upsert',
          );
          return PlanningWriteResult.conflict;
        }

        final Map<String, dynamic>? saved;
        if (remote != null || existingIndex >= 0) {
          saved = await _remoteStore.updatePlanning(item, userId);
          // If update missed but row does not exist remotely, create it.
          if (saved == null) {
            final created = await _remoteStore.insertPlanning(item, userId);
            final persistedItem = PlanningItem.fromJson(created);
            if (existingIndex >= 0) {
              existing[existingIndex] = persistedItem;
            } else {
              existing.add(persistedItem);
            }
            await _persistLocal(existing, userId);
            await _removePending(userId, item.id);
            await _syncReminderEffects(persistedItem, isNew: existingIndex < 0);
            return PlanningWriteResult.synced;
          }
        } else {
          saved = await _remoteStore.insertPlanning(item, userId);
        }

        final persistedItem = PlanningItem.fromJson(saved);
        if (existingIndex >= 0) {
          existing[existingIndex] = persistedItem;
        } else {
          existing.add(persistedItem);
        }
        await _persistLocal(existing, userId);
        await _removePending(userId, item.id);
        await _syncReminderEffects(persistedItem, isNew: existingIndex < 0);
        return PlanningWriteResult.synced;
      } catch (error) {
        debugPrint('Unable to save remote planning; saving locally: $error');
      }
    }

    await _storeLocalFallback(
      item,
      userId,
      existing,
      existingIndex,
      pendingOperation: userId == null ? null : 'upsert',
    );
    return PlanningWriteResult.localOnly;
  }

  Future<void> _syncReminderEffects(
    PlanningItem item, {
    required bool isNew,
  }) async {
    if (item.status == PlanningStatus.completed) {
      await _reminderScheduler.cancelReminder(item.id);
      return;
    }
    await _reminderScheduler.scheduleReminder(item);
    if (isNew) {
      final dateKey = item.scheduledAt.toIso8601String().substring(0, 10);
      await _notifications.recordEventNotificationIfNew(
        type: 'planning',
        title: 'Planning Reminder Scheduled',
        message: '${item.title} scheduled for $dateKey.',
        targetWeek: dateKey,
        targetRoute: '/planning',
      );
    }
  }

  Future<PlanningWriteResult> deletePlanning(String id) async {
    final userId = _remoteStore.authenticatedUserId;
    final plannings = await _readLocalPlannings(userId);
    final localItem = plannings.where((item) => item.id == id).firstOrNull;
    final deleteTimestamp = DateTime.now();
    var synced = false;

    if (userId != null) {
      try {
        final remote = await _remoteStore.fetchPlanning(id, userId);
        if (remote != null &&
            localItem != null &&
            _updatedAt(remote).isAfter(localItem.updatedAt.toUtc())) {
          return PlanningWriteResult.conflict;
        }
        await _remoteStore.deletePlanning(id, userId);
        synced = true;
        await _removePending(userId, id);
      } catch (error) {
        debugPrint(
          'Unable to delete remote planning; removing local copy: $error',
        );
      }
    }

    final updated = plannings.where((planning) => planning.id != id).toList();
    if (userId != null && !synced) {
      await _setPending(
        userId,
        id,
        'delete',
        updatedAt: deleteTimestamp,
      );
    }
    await _persistLocal(updated, userId);
    await _reminderScheduler.cancelReminder(id);
    return synced ? PlanningWriteResult.synced : PlanningWriteResult.localOnly;
  }

  Future<PlanningWriteResult> markCompleted(String id) async {
    final userId = _remoteStore.authenticatedUserId;
    final plannings = await _readLocalPlannings(userId);
    final index = plannings.indexWhere((planning) => planning.id == id);
    if (index < 0) return PlanningWriteResult.localOnly;

    await _reminderScheduler.cancelReminder(id);
    final updatedAt = DateTime.now();
    final localItem = plannings[index];

    if (userId != null) {
      try {
        final remote = await _remoteStore.fetchPlanning(id, userId);
        if (remote != null &&
            _updatedAt(remote).isAfter(localItem.updatedAt.toUtc())) {
          // Remote is newer; adopt remote and do not overwrite with stale local completion.
          final remoteItem = PlanningItem.fromJson(remote);
          plannings[index] = remoteItem;
          await _persistLocal(plannings, userId);
          await _removePending(userId, id);
          await _syncReminderEffects(remoteItem, isNew: false);
          return PlanningWriteResult.conflict;
        }

        final synced = await _remoteStore.markPlanningCompleted(id, userId, updatedAt);
        if (!synced) {
          // Missing remotely: keep local completion queued as upsert.
          final completed = localItem.copyWith(status: PlanningStatus.completed, updatedAt: updatedAt);
          plannings[index] = completed;
          await _setPending(userId, id, 'upsert', updatedAt: updatedAt);
          await _persistLocal(plannings, userId);
          return PlanningWriteResult.localOnly;
        }

        final completed = localItem.copyWith(status: PlanningStatus.completed, updatedAt: updatedAt);
        plannings[index] = completed;
        await _removePending(userId, id);
        await _persistLocal(plannings, userId);
        return PlanningWriteResult.synced;
      } catch (error) {
        debugPrint('Unable to complete remote planning; saving locally: $error');
        final completed = localItem.copyWith(status: PlanningStatus.completed, updatedAt: updatedAt);
        plannings[index] = completed;
        await _setPending(userId, id, 'upsert', updatedAt: updatedAt);
        await _persistLocal(plannings, userId);
        return PlanningWriteResult.localOnly;
      }
    }

    final completed = localItem.copyWith(status: PlanningStatus.completed, updatedAt: updatedAt);
    plannings[index] = completed;
    await _persistLocal(plannings, userId);
    return PlanningWriteResult.localOnly;
  }

  Future<void> _storeLocalFallback(
    PlanningItem item,
    String? userId,
    List<PlanningItem> existing,
    int existingIndex, {
    required String? pendingOperation,
  }) async {
    final localItem = userId == null ? item : item.copyWith(userId: userId);
    if (existingIndex >= 0) {
      existing[existingIndex] = localItem;
    } else {
      existing.add(localItem);
    }
    if (userId != null && pendingOperation != null) {
      await _setPending(
        userId,
        item.id,
        pendingOperation,
        updatedAt: item.updatedAt,
      );
    }
    await _persistLocal(existing, userId);
    await _syncReminderEffects(localItem, isNew: existingIndex < 0);
  }

  Future<void> _persistLocal(
    List<PlanningItem> plannings,
    String? userId,
  ) async {
    final storage = await _storage;
    final payload = jsonEncode(
      plannings.map((planning) => planning.toJson()).toList(),
    );
    await storage.setString(_storageKey(userId), payload);
  }

  Future<List<PlanningItem>> _readLocalPlannings(String? userId) async {
    final storage = await _storage;
    final encoded = storage.getString(_storageKey(userId));
    if (encoded == null || encoded.isEmpty) return [];

    try {
      final decoded = jsonDecode(encoded) as List;
      return decoded
          .map((json) => PlanningItem.fromJson(json as Map<String, dynamic>))
          .toList();
    } on FormatException catch (error) {
      debugPrint('Ignoring malformed local planning cache: $error');
      return [];
    } on TypeError catch (error) {
      debugPrint('Ignoring malformed local planning cache: $error');
      return [];
    }
  }

  Future<Map<String, _PendingPlanningOperation>> _readPending(
    String userId,
  ) async {
    final storage = await _storage;
    final encoded = storage.getString(_pendingKey(userId));
    if (encoded == null || encoded.isEmpty) return {};
    try {
      final decoded = jsonDecode(encoded) as Map<String, dynamic>;
      final pending = <String, _PendingPlanningOperation>{};
      for (final entry in decoded.entries) {
        try {
          pending[entry.key] =
              _PendingPlanningOperation.fromStored(entry.value);
        } on FormatException {
          debugPrint(
            'Ignoring malformed pending planning operation for ${entry.key}.',
          );
        }
      }
      return pending;
    } on FormatException catch (error) {
      debugPrint('Ignoring malformed planning sync state: $error');
      return {};
    } on TypeError catch (error) {
      debugPrint('Ignoring malformed planning sync state: $error');
      return {};
    }
  }

  Future<void> _setPending(
    String userId,
    String id,
    String operation, {
    required DateTime updatedAt,
  }) async {
    final pending = await _readPending(userId);
    pending[id] = _PendingPlanningOperation(
      operation: operation,
      updatedAt: updatedAt,
    );
    await _writePending(userId, pending);
  }

  Future<void> _removePending(String userId, String id) async {
    final pending = await _readPending(userId);
    pending.remove(id);
    await _writePending(userId, pending);
  }

  Future<void> _writePending(
    String userId,
    Map<String, _PendingPlanningOperation> pending,
  ) async {
    final storage = await _storage;
    if (pending.isEmpty) {
      await storage.remove(_pendingKey(userId));
    } else {
      await storage.setString(
        _pendingKey(userId),
        jsonEncode({
          for (final entry in pending.entries)
            entry.key: entry.value.toJson(),
        }),
      );
    }
  }

  DateTime _updatedAt(Map<String, dynamic> row) =>
      DateTime.tryParse(row['updated_at']?.toString() ?? '')?.toUtc() ??
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
}

final planningRepository = PlanningRepository();
