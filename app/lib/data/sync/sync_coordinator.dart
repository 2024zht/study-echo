import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/network/api_client.dart';
import 'package:studyecho_app/core/storage/user_scoped_storage.dart';
import 'package:studyecho_app/data/local/app_database.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

enum SyncConnectionState { offline, connecting, onlineWs, syncing, error }

class SyncPullCallbackPayload {
  final List<StudyItemModel> items;
  final List<SyncConflictModel> conflicts;
  final int pendingOutboxCount;
  final SyncConnectionState connectionState;

  const SyncPullCallbackPayload({
    required this.items,
    required this.conflicts,
    required this.pendingOutboxCount,
    required this.connectionState,
  });
}

/// Offline-first SyncCoordinator connecting Drift local DB, REST Outbox Push/Pull,
/// and WebSocket <5s real-time sync hints (PRD F05 / A06 / A07 / A12).
class SyncCoordinator {
  final ApiClient apiClient;
  final Uuid _uuid = const Uuid();

  AppDatabase? _db;
  UserScopedStorage? _storage;
  String? _userId;
  String? _deviceId;
  WebSocketChannel? _wsChannel;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _disposed = false;
  SyncConnectionState connectionState = SyncConnectionState.offline;

  /// Preserves extended metadata (sourceAssetId, sourceAnchor/crop_rect, tags,
  /// localImagePath, uncertainSpans) that lives alongside the v1 Drift table.
  final Map<String, Map<String, dynamic>> _itemMetaCache = {};

  void Function(SyncPullCallbackPayload payload)? onStateUpdated;

  SyncCoordinator({required this.apiClient});

  AppDatabase? get database => _db;
  String? get activeUserId => _userId;

  Future<void> openForUser({
    required String userId,
    required String deviceId,
    required UserScopedStorage storage,
    AppDatabase? customDatabase,
  }) async {
    await closeSession();
    _disposed = false;
    _userId = userId;
    _deviceId = deviceId;
    _storage = storage;
    _itemMetaCache.clear();
    _db = customDatabase ??
        AppDatabase.openAtPath(storage.databasePathForUser(userId));
  }

  String get _seqKey {
    final hash = UserScopedStorage.accountHash(_userId ?? 'anon');
    return 'sync_seq_$hash';
  }

  Future<int> _getLastSeq() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(_seqKey) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _setLastSeq(int seq) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_seqKey, seq);
    } catch (_) {
      // Ignore in headless tests without platform prefs
    }
  }

  Future<int> pendingOutboxCount() async {
    final db = _db;
    if (db == null) return 0;
    return (await db.getPendingMutations()).length;
  }

  Future<List<StudyItemModel>> loadLocalItems() async {
    final db = _db;
    if (db == null) return const [];
    final rows = await db.getAllItems();
    return rows.map(_fromLocalRow).toList();
  }

  Future<List<SyncConflictModel>> loadLocalConflicts() async {
    final db = _db;
    if (db == null) return const [];
    final rows = await db.getPendingConflicts();
    return rows
        .map(
          (r) => SyncConflictModel.fromJson({
            'id': r.id,
            'entity_id': r.entityId,
            'local_payload': jsonDecode(r.localPayloadJson),
            'server_payload': jsonDecode(r.serverPayloadJson),
            'server_version': r.serverVersion,
          }),
        )
        .toList();
  }

  StudyItemModel _fromLocalRow(LocalStudyItem r) {
    final opts = (jsonDecode(r.optionsJson) as List<dynamic>)
        .map((e) => e.toString())
        .toList();
    final meta = _itemMetaCache[r.id];
    final anchorRaw = meta?['source_anchor'];
    final anchor = anchorRaw is Map
        ? Map<String, dynamic>.from(anchorRaw)
        : null;
    final tags = (meta?['tags'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    final spans = (meta?['uncertain_spans'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => UncertainSpanModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return StudyItemModel(
      id: r.id,
      itemType: r.itemType,
      sourceAssetId: meta?['source_asset_id']?.toString(),
      localImagePath: meta?['local_image_path']?.toString(),
      sourceAnchor: anchor,
      title: r.title,
      stem: r.stem,
      options: opts,
      questionType: r.questionType,
      confirmedAnswer: r.confirmedAnswer,
      aiSuggestedAnswer: r.aiSuggestedAnswer,
      explanation: r.explanation,
      personalNote: r.personalNote,
      uncertainSpans: spans,
      needsVisual: r.needsVisual,
      spokenScriptOverride: r.spokenScriptOverride,
      isDisputed: r.isDisputed,
      subject: r.subject,
      tags: tags,
      reviewState: r.reviewState,
      sourceStatus: r.sourceStatus,
      contentVersion: r.contentVersion,
      version: r.version,
    );
  }

  void _rememberItemMeta(StudyItemModel it) {
    final prev = _itemMetaCache[it.id] ?? const <String, dynamic>{};
    _itemMetaCache[it.id] = {
      'source_asset_id': it.sourceAssetId ?? prev['source_asset_id'],
      'local_image_path': it.localImagePath ?? prev['local_image_path'],
      'source_anchor': it.sourceAnchor ?? prev['source_anchor'],
      'tags': it.tags.isNotEmpty ? it.tags : (prev['tags'] ?? const <String>[]),
      'uncertain_spans': it.uncertainSpans.isNotEmpty
          ? it.uncertainSpans
              .map(
                (s) => {
                  'field': s.field,
                  'text': s.text,
                  'reason': s.reason,
                },
              )
              .toList()
          : (prev['uncertain_spans'] ?? const <Map<String, dynamic>>[]),
    };
  }

  Future<void> cacheRemoteItems(List<StudyItemModel> items) async {
    final db = _db;
    if (db == null) return;
    for (final it in items) {
      _rememberItemMeta(it);
      await db.upsertItem(
        LocalStudyItemsCompanion.insert(
          id: it.id,
          itemType: Value(it.itemType),
          title: Value(it.title),
          stem: it.stem,
          optionsJson: Value(jsonEncode(it.options)),
          questionType: Value(it.questionType),
          confirmedAnswer: Value(it.confirmedAnswer),
          aiSuggestedAnswer: Value(it.aiSuggestedAnswer),
          explanation: Value(it.explanation),
          personalNote: Value(it.personalNote),
          needsVisual: Value(it.needsVisual),
          spokenScriptOverride: Value(it.spokenScriptOverride),
          isDisputed: Value(it.isDisputed),
          subject: Value(it.subject),
          reviewState: Value(it.reviewState),
          sourceStatus: Value(it.sourceStatus),
          contentVersion: Value(it.contentVersion),
          version: Value(it.version),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
  }

  /// Replaces cached server items while pruning rows deleted on the server
  /// (keeping any unsynced local-outbox items intact).
  Future<void> replaceRemoteItems(List<StudyItemModel> items) async {
    final db = _db;
    if (db == null) return;
    await cacheRemoteItems(items);
    final pendingIds = (await db.getPendingMutations())
        .where((m) => m.entityType == 'study_item')
        .map((m) => m.entityId)
        .toSet();
    final keepIds = {...items.map((e) => e.id), ...pendingIds};
    await db.deleteItemsNotIn(keepIds);
    _itemMetaCache.removeWhere((id, _) => !keepIds.contains(id));
  }

  Future<void> deleteLocalItems(List<String> ids) async {
    final db = _db;
    if (db == null || ids.isEmpty) return;
    await db.deleteItemsByIds(ids);
    for (final id in ids) {
      _itemMetaCache.remove(id);
    }
  }

  /// Immediately persist to local Drift DB + Outbox, then attempt push when online.
  Future<void> enqueueAndSyncStudyItem(
    StudyItemModel item, {
    String operation = 'upsert',
    int? baseVersion,
    bool pushImmediately = true,
  }) async {
    final db = _db;
    if (db == null) return;
    await cacheRemoteItems([item]);
    await db.enqueueMutation(
      PendingMutationsCompanion.insert(
        mutationId: _uuid.v4(),
        entityType: 'study_item',
        entityId: item.id,
        operation: Value(operation),
        baseVersion: Value(baseVersion ?? item.version),
        payloadJson: jsonEncode(item.toSyncPayload()),
      ),
    );
    if (pushImmediately) {
      await flushOutbox();
    } else {
      await _emitCurrentState();
    }
  }

  Future<void> flushOutbox() async {
    final db = _db;
    if (db == null || apiClient.token == null) return;
    final pending = await db.getPendingMutations();
    if (pending.isEmpty) {
      await _emitCurrentState();
      return;
    }

    connectionState = SyncConnectionState.syncing;
    try {
      final mutations = pending
          .map(
            (m) => <String, dynamic>{
              'client_mutation_id': m.mutationId,
              'entity_type': m.entityType,
              'entity_id': m.entityId,
              'operation': m.operation,
              'base_version': m.baseVersion,
              'payload': jsonDecode(m.payloadJson),
            },
          )
          .toList();
      final res = await apiClient.syncPush(
        deviceId: _deviceId,
        mutations: mutations,
      );

      final acks = (res['acks'] as List<dynamic>? ?? []).whereType<Map>();
      for (final ack in acks) {
        final mid = ack['client_mutation_id']?.toString();
        if (mid != null) await db.removeMutation(mid);
      }

      final conflicts =
          (res['conflicts'] as List<dynamic>? ?? []).whereType<Map>();
      for (final c in conflicts) {
        final cm = Map<String, dynamic>.from(c);
        final mid = cm['client_mutation_id']?.toString();
        if (mid != null) await db.removeMutation(mid);
        await db.upsertConflict(
          LocalSyncConflictsCompanion.insert(
            id: (cm['conflict_id'] ?? _uuid.v4()).toString(),
            entityType: cm['entity_type']?.toString() ?? 'study_item',
            entityId: cm['entity_id']?.toString() ?? '',
            localPayloadJson: jsonEncode(cm['local_payload'] ?? {}),
            serverPayloadJson: jsonEncode(cm['server_payload'] ?? {}),
            serverVersion: (cm['server_version'] as num?)?.toInt() ?? 1,
            status: const Value('pending'),
          ),
        );
      }
      connectionState = _wsChannel != null
          ? SyncConnectionState.onlineWs
          : SyncConnectionState.offline;
      await pullIncremental();
    } catch (_) {
      connectionState = SyncConnectionState.offline;
      await _emitCurrentState();
    }
  }

  Future<void> pullIncremental() async {
    final db = _db;
    if (db == null || apiClient.token == null) return;
    try {
      final since = await _getLastSeq();
      final res = await apiClient.syncPull(sinceSeq: since);
      final changes =
          (res['changes'] as List<dynamic>? ?? []).whereType<Map>();
      for (final ch in changes) {
        final type = ch['entity_type']?.toString();
        final payload = ch['payload'] is Map
            ? Map<String, dynamic>.from(ch['payload'] as Map)
            : null;
        if (type == 'study_item' && payload != null) {
          if (payload['deleted_at'] != null) {
            final delId = payload['id']?.toString();
            if (delId != null && delId.isNotEmpty) {
              await deleteLocalItems([delId]);
            }
          } else {
            final item = StudyItemModel.fromJson(payload);
            await cacheRemoteItems([item]);
          }
        }
      }
      final latestSeq = (res['latest_seq'] as num?)?.toInt() ?? since;
      await _setLastSeq(latestSeq);

      // Refresh server-side pending conflicts too
      final confRes = await apiClient.listConflicts();
      for (final raw in (confRes['conflicts'] as List<dynamic>? ?? [])) {
        if (raw is Map) {
          final cm = Map<String, dynamic>.from(raw);
          await db.upsertConflict(
            LocalSyncConflictsCompanion.insert(
              id: cm['id'].toString(),
              entityType: cm['entity_type']?.toString() ?? 'study_item',
              entityId: cm['entity_id'].toString(),
              localPayloadJson: jsonEncode(cm['local_payload'] ?? {}),
              serverPayloadJson: jsonEncode(cm['server_payload'] ?? {}),
              serverVersion: (cm['server_version'] as num?)?.toInt() ?? 1,
              status: const Value('pending'),
            ),
          );
        }
      }
      await _emitCurrentState();
    } catch (_) {
      connectionState = SyncConnectionState.offline;
      await _emitCurrentState();
    }
  }

  Future<void> resolveConflictOnServerAndLocal(
    String conflictId, {
    required bool keepLocal,
  }) async {
    final db = _db;
    if (db == null) return;
    final choice = keepLocal ? 'keep_local' : 'keep_server';
    if (apiClient.token != null) {
      await apiClient.resolveConflict(
        conflictId,
        choice: choice,
        deviceId: _deviceId,
      );
    }
    await db.markConflictResolved(conflictId);
    await pullIncremental();
  }

  void connectWebSocket({required String token, required String deviceId}) {
    _disconnectWsOnly();
    if (_disposed) return;
    final wsUrl =
        '${apiClient.wsBaseUrl}?token=${Uri.encodeComponent(token)}&device_id=${Uri.encodeComponent(deviceId)}';
    connectionState = SyncConnectionState.connecting;
    try {
      final channel = WebSocketChannel.connect(Uri.parse(wsUrl));
      _wsChannel = channel;
      _wsSub = channel.stream.listen(
        (event) {
          _reconnectAttempt = 0;
          connectionState = SyncConnectionState.onlineWs;
          if (event is String) {
            try {
              final data = jsonDecode(event);
              if (data is Map && data['type'] == 'sync_hint') {
                unawaited(pullIncremental());
              }
            } catch (_) {}
          }
        },
        onError: (_) => _scheduleReconnect(token: token, deviceId: deviceId),
        onDone: () => _scheduleReconnect(token: token, deviceId: deviceId),
        cancelOnError: true,
      );
      connectionState = SyncConnectionState.onlineWs;
      unawaited(_emitCurrentState());
    } catch (_) {
      _scheduleReconnect(token: token, deviceId: deviceId);
    }
  }

  void _scheduleReconnect({required String token, required String deviceId}) {
    _disconnectWsOnly();
    if (_disposed || apiClient.token == null) return;
    connectionState = SyncConnectionState.offline;
    const delays = [2, 5, 15];
    final sec = delays[_reconnectAttempt.clamp(0, delays.length - 1)];
    _reconnectAttempt++;
    _reconnectTimer = Timer(Duration(seconds: sec), () {
      if (!_disposed && apiClient.token != null) {
        connectWebSocket(token: token, deviceId: deviceId);
      }
    });
  }

  void _disconnectWsOnly() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _wsSub?.cancel();
    _wsSub = null;
    _wsChannel?.sink.close();
    _wsChannel = null;
  }

  Future<void> _emitCurrentState() async {
    final cb = onStateUpdated;
    if (cb == null) return;
    final items = await loadLocalItems();
    final conflicts = await loadLocalConflicts();
    final outbox = await pendingOutboxCount();
    cb(
      SyncPullCallbackPayload(
        items: items,
        conflicts: conflicts,
        pendingOutboxCount: outbox,
        connectionState: connectionState,
      ),
    );
  }

  Future<void> closeSession({bool wipeUserData = false}) async {
    _disposed = true;
    _disconnectWsOnly();
    final db = _db;
    _db = null;
    if (db != null) {
      await db.close();
    }
    if (wipeUserData && _userId != null && _storage != null) {
      await _storage!.wipeAccountStorage(_userId!);
    }
    connectionState = SyncConnectionState.offline;
  }
}
