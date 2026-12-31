import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/network/api_client.dart';
import 'package:studyecho_app/core/storage/user_scoped_storage.dart';
import 'package:studyecho_app/core/utils/playlist_preflight.dart';
import 'package:studyecho_app/data/sync/sync_coordinator.dart';
import 'package:uuid/uuid.dart';

/// Sample seed data demonstrating full end-to-end flow (马原 / 毛概 / 408)
/// in Offline Demo Mode or before connecting to a live backend.
List<StudyItemModel> buildSeedStudyItems() => [
      const StudyItemModel(
        id: 'item-mayuan-1',
        itemType: 'question',
        sourceStatus: 'linked',
        title: '真理的检验标准',
        stem: '判断正误：只要某种认识得到了多数人的赞同，就能证明它是真理。',
        options: ['A. 正确', 'B. 错误'],
        questionType: 'judge',
        confirmedAnswer: 'B',
        aiSuggestedAnswer: 'B',
        explanation: '判断认识是否具有真理性，依据是实践。多数人赞同这一事实本身不能证明该认识正确。',
        personalNote: '注意“只要……就……”绝对化表述。',
        uncertainSpans: [
          UncertainSpanModel(field: 'stem', text: '只要…就…', reason: 'negation_word'),
        ],
        subject: '马原',
        chapter: '认识论',
        tags: ['高频考点', '判断题'],
        reviewState: 'ready',
      ),
      const StudyItemModel(
        id: 'item-mayuan-2',
        itemType: 'question',
        sourceStatus: 'linked',
        title: '实践与真理标准（待校对）',
        stem: '马克思主义认识论认为，实践不是检验真理的唯一标准。',
        options: ['A. 正确', 'B. 错误'],
        questionType: 'judge',
        confirmedAnswer: null,
        aiSuggestedAnswer: 'B',
        explanation: '实践是检验真理的唯一标准。题干出现否定词“不是”，请人工确认答案后再用于自动判分。',
        uncertainSpans: [
          UncertainSpanModel(field: 'stem', text: '不是', reason: 'negation_word'),
        ],
        subject: '马原',
        chapter: '认识论',
        tags: ['待校对'],
        reviewState: 'needs_review',
      ),
      const StudyItemModel(
        id: 'item-maogai-1',
        itemType: 'knowledge_card',
        sourceStatus: 'linked',
        sourceAnchor: {
          'book_title': '毛概教材（双栏样张）',
          'page_index': 0,
          'evidence_quote': '实事求是是马克思主义中国化时代化理论成果的精髓。',
        },
        title: '实事求是的思想路线',
        stem: '一切从实际出发，理论联系实际，实事求是，在实践中检验真理和发展真理。',
        explanation: '常与“党的思想路线”结合出单选或简答题。',
        subject: '毛概',
        chapter: '第一章',
        tags: ['教材摘录'],
        reviewState: 'ready',
      ),
      const StudyItemModel(
        id: 'item-408-1',
        itemType: 'question',
        sourceStatus: 'linked',
        title: '408 二叉树遍历图题',
        stem: '如图所示二叉树的中序遍历结果不可能是下列哪一项？',
        options: ['A. DBEAC', 'B. DEBAC', 'C. ABCDE', 'D. EDCBA'],
        questionType: 'single',
        confirmedAnswer: 'B',
        explanation: '本题依赖原图左右子树拓扑关系，睡前听单中需补充口述版才可播放。',
        needsVisual: true,
        subject: '408',
        chapter: '树与二叉树',
        tags: ['图表题'],
        reviewState: 'ready',
      ),
    ];

/// Centralized Practice Session state kept OUTSIDE the widget tree so
/// rotating, split-screening, or resizing NEVER loses unsaved choices,
/// draft text, or reveals the explanation pane early (A08!).
class PracticeSessionState {
  final String? activeItemId;
  final String? selectedOption;
  final String draftText;
  final bool submitted;
  final bool? lastIsCorrect;
  final bool explanationUnlocked;

  const PracticeSessionState({
    this.activeItemId,
    this.selectedOption,
    this.draftText = '',
    this.submitted = false,
    this.lastIsCorrect,
    this.explanationUnlocked = false,
  });

  PracticeSessionState copyWith({
    String? activeItemId,
    String? selectedOption,
    String? draftText,
    bool? submitted,
    bool? lastIsCorrect,
    bool? explanationUnlocked,
  }) =>
      PracticeSessionState(
        activeItemId: activeItemId ?? this.activeItemId,
        selectedOption: selectedOption ?? this.selectedOption,
        draftText: draftText ?? this.draftText,
        submitted: submitted ?? this.submitted,
        lastIsCorrect: lastIsCorrect ?? this.lastIsCorrect,
        explanationUnlocked: explanationUnlocked ?? this.explanationUnlocked,
      );
}

class PracticeSessionNotifier extends Notifier<PracticeSessionState> {
  @override
  PracticeSessionState build() => const PracticeSessionState();

  void selectItem(String itemId) {
    if (state.activeItemId == itemId) return;
    state = PracticeSessionState(activeItemId: itemId);
  }

  void chooseOption(String option) {
    if (state.submitted) return;
    state = state.copyWith(selectedOption: option);
  }

  void updateDraft(String text) {
    state = state.copyWith(draftText: text);
  }

  void submitObjective(StudyItemModel item) {
    if (item.confirmedAnswer == null || item.confirmedAnswer!.isEmpty) return;
    final picked = (state.selectedOption ?? '').trim();
    final normPicked = picked.isNotEmpty ? picked[0].toUpperCase() : '';
    final normAns = item.confirmedAnswer!.trim().toUpperCase();
    final ok = normPicked == normAns || picked == item.confirmedAnswer;
    state = state.copyWith(
      submitted: true,
      lastIsCorrect: ok,
      explanationUnlocked: true,
    );
  }

  void resetForRedo(String itemId) {
    state = PracticeSessionState(activeItemId: itemId);
  }
}

final practiceSessionProvider =
    NotifierProvider<PracticeSessionNotifier, PracticeSessionState>(
  PracticeSessionNotifier.new,
);

/// Global study state store (auth + offline demo + Drift sync + textbooks + playlists).
class StudyState {
  final bool isAuthenticated;
  final bool isOfflineDemoMode;
  final String? userId;
  final String? currentAccountEmail;
  final String? displayName;
  final String serverBaseUrl;
  final String deviceId;
  final SyncConnectionState syncState;
  final int pendingOutboxCount;
  final bool isDarkMode;
  final bool cloudConsentGranted;
  final List<StudyItemModel> items;
  final List<MistakeEntryModel> mistakes;
  final Set<String> tomorrowPracticeIds;
  final List<String> playlistItemIds;
  final String? activePlaylistId;
  final PlaylistMode playlistMode;
  final int pauseSeconds;
  final int sleepTimerMinutes;
  final Map<String, int> cachedAudioVersions;
  final List<TextbookModel> textbooks;
  final String? activeTextbookId;
  final List<PdfAnnotationModel> annotations;
  final List<SyncConflictModel> conflicts;
  final String? continuityHint;

  const StudyState({
    this.isAuthenticated = false,
    this.isOfflineDemoMode = false,
    this.userId,
    this.currentAccountEmail = 'xiaolin@example.com',
    this.displayName = '小林',
    this.serverBaseUrl = 'http://127.0.0.1:8000/api/v1',
    this.deviceId = 'local-device',
    this.syncState = SyncConnectionState.offline,
    this.pendingOutboxCount = 0,
    this.isDarkMode = false,
    this.cloudConsentGranted = false,
    this.items = const [],
    this.mistakes = const [],
    this.tomorrowPracticeIds = const {},
    this.playlistItemIds = const [],
    this.activePlaylistId,
    this.playlistMode = PlaylistMode.pauseQa,
    this.pauseSeconds = 8,
    this.sleepTimerMinutes = 15,
    this.cachedAudioVersions = const {},
    this.textbooks = const [],
    this.activeTextbookId,
    this.annotations = const [],
    this.conflicts = const [],
    this.continuityHint,
  });

  bool get isOnlineSession => isAuthenticated && !isOfflineDemoMode;

  StudyState copyWith({
    bool? isAuthenticated,
    bool? isOfflineDemoMode,
    String? userId,
    bool clearUserId = false,
    String? currentAccountEmail,
    String? displayName,
    String? serverBaseUrl,
    String? deviceId,
    SyncConnectionState? syncState,
    int? pendingOutboxCount,
    bool? isDarkMode,
    bool? cloudConsentGranted,
    List<StudyItemModel>? items,
    List<MistakeEntryModel>? mistakes,
    Set<String>? tomorrowPracticeIds,
    List<String>? playlistItemIds,
    String? activePlaylistId,
    PlaylistMode? playlistMode,
    int? pauseSeconds,
    int? sleepTimerMinutes,
    Map<String, int>? cachedAudioVersions,
    List<TextbookModel>? textbooks,
    String? activeTextbookId,
    List<PdfAnnotationModel>? annotations,
    List<SyncConflictModel>? conflicts,
    String? continuityHint,
    bool clearContinuity = false,
  }) =>
      StudyState(
        isAuthenticated: isAuthenticated ?? this.isAuthenticated,
        isOfflineDemoMode: isOfflineDemoMode ?? this.isOfflineDemoMode,
        userId: clearUserId ? null : (userId ?? this.userId),
        currentAccountEmail: currentAccountEmail ?? this.currentAccountEmail,
        displayName: displayName ?? this.displayName,
        serverBaseUrl: serverBaseUrl ?? this.serverBaseUrl,
        deviceId: deviceId ?? this.deviceId,
        syncState: syncState ?? this.syncState,
        pendingOutboxCount: pendingOutboxCount ?? this.pendingOutboxCount,
        isDarkMode: isDarkMode ?? this.isDarkMode,
        cloudConsentGranted: cloudConsentGranted ?? this.cloudConsentGranted,
        items: items ?? this.items,
        mistakes: mistakes ?? this.mistakes,
        tomorrowPracticeIds: tomorrowPracticeIds ?? this.tomorrowPracticeIds,
        playlistItemIds: playlistItemIds ?? this.playlistItemIds,
        activePlaylistId: activePlaylistId ?? this.activePlaylistId,
        playlistMode: playlistMode ?? this.playlistMode,
        pauseSeconds: pauseSeconds ?? this.pauseSeconds,
        sleepTimerMinutes: sleepTimerMinutes ?? this.sleepTimerMinutes,
        cachedAudioVersions: cachedAudioVersions ?? this.cachedAudioVersions,
        textbooks: textbooks ?? this.textbooks,
        activeTextbookId: activeTextbookId ?? this.activeTextbookId,
        annotations: annotations ?? this.annotations,
        conflicts: conflicts ?? this.conflicts,
        continuityHint:
            clearContinuity ? null : (continuityHint ?? this.continuityHint),
      );

  PlaylistPreflightReport computePreflight() {
    final map = {for (final it in items) it.id: it};
    final selected = playlistItemIds
        .map((id) => map[id])
        .whereType<StudyItemModel>()
        .toList();
    return PlaylistPreflightEngine.analyze(
      items: selected,
      mode: playlistMode,
      pauseSeconds: pauseSeconds,
      cachedAudioVersions: cachedAudioVersions,
    );
  }
}

class StudyStoreNotifier extends Notifier<StudyState> {
  final ApiClient apiClient = ApiClient();
  late final SyncCoordinator syncCoordinator =
      SyncCoordinator(apiClient: apiClient);
  UserScopedStorage? _storage;
  final Uuid _uuid = const Uuid();

  UserScopedStorage? get storage => _storage;

  @override
  StudyState build() {
    syncCoordinator.onStateUpdated = (payload) {
      state = state.copyWith(
        items: payload.items.isNotEmpty ? payload.items : state.items,
        conflicts: payload.conflicts,
        pendingOutboxCount: payload.pendingOutboxCount,
        syncState: payload.connectionState,
      );
    };
    ref.onDispose(() {
      unawaited(syncCoordinator.closeSession());
    });
    return _buildDemoState(authenticated: false, offlineDemo: false);
  }

  StudyState _buildDemoState({
    required bool authenticated,
    required bool offlineDemo,
  }) {
    final seed = buildSeedStudyItems();
    return StudyState(
      isAuthenticated: authenticated,
      isOfflineDemoMode: offlineDemo,
      userId: offlineDemo ? 'demo-local-user' : null,
      items: seed,
      mistakes: [
        MistakeEntryModel(
          id: 'mistake-1',
          studyItemId: seed[0].id,
          masteryStatus: MasteryStatus.toCorrect,
          errorCount: 2,
          mistakeReasons: const ['概念混淆', '审题失误'],
          item: seed[0],
        ),
      ],
      tomorrowPracticeIds: {seed[0].id},
      playlistItemIds: [seed[0].id, seed[1].id, seed[3].id],
      cachedAudioVersions: {seed[0].id: 1},
      conflicts: const [
        SyncConflictModel(
          id: 'conflict-demo-1',
          entityId: 'item-maogai-1',
          title: '实事求是的思想路线（双端笔记冲突）',
          localText: '平板离线笔记：重点背诵“实事求是”四个基本环节，常考简答。',
          serverText: '手机在线笔记：真题 2022/2024 均考察“思想路线精髓”。',
          serverVersion: 2,
        ),
      ],
      continuityHint: '继续手机上的进度：睡前马原听单 · 第 1 题（00:12）',
    );
  }

  Future<String> _ensureDeviceId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = prefs.getString('studyecho_device_id');
      if (existing != null && existing.isNotEmpty) return existing;
      final generated = 'dev-${_uuid.v4().substring(0, 8)}';
      await prefs.setString('studyecho_device_id', generated);
      return generated;
    } catch (_) {
      return 'dev-${_uuid.v4().substring(0, 8)}';
    }
  }

  Future<UserScopedStorage> ensureStorage() async {
    _storage ??= await UserScopedStorage.createDefault();
    return _storage!;
  }

  void enterOfflineDemoMode() {
    state = _buildDemoState(authenticated: true, offlineDemo: true);
  }

  Future<void> registerOnline({
    required String serverBaseUrl,
    required String email,
    required String password,
    required String displayName,
  }) async {
    apiClient.updateBaseUrl(serverBaseUrl);
    final devId = await _ensureDeviceId();
    final res = await apiClient.register(
      email: email,
      password: password,
      displayName: displayName,
      deviceId: devId,
      deviceName: defaultTargetPlatform.name,
      platform: defaultTargetPlatform.name,
    );
    await _finishOnlineAuth(res, serverBaseUrl: serverBaseUrl, deviceId: devId);
  }

  Future<void> loginOnline({
    required String serverBaseUrl,
    required String email,
    required String password,
  }) async {
    apiClient.updateBaseUrl(serverBaseUrl);
    final devId = await _ensureDeviceId();
    final res = await apiClient.login(
      email: email,
      password: password,
      deviceId: devId,
      deviceName: defaultTargetPlatform.name,
      platform: defaultTargetPlatform.name,
    );
    await _finishOnlineAuth(res, serverBaseUrl: serverBaseUrl, deviceId: devId);
  }

  Future<void> _finishOnlineAuth(
    Map<String, dynamic> authRes, {
    required String serverBaseUrl,
    required String deviceId,
  }) async {
    final token = authRes['access_token']?.toString() ?? '';
    final user = Map<String, dynamic>.from(authRes['user'] as Map);
    final uid = user['id'].toString();
    apiClient.setToken(token);

    final storage = await ensureStorage();
    await syncCoordinator.openForUser(
      userId: uid,
      deviceId: deviceId,
      storage: storage,
    );

    final localItems = await syncCoordinator.loadLocalItems();
    state = StudyState(
      isAuthenticated: true,
      isOfflineDemoMode: false,
      userId: uid,
      currentAccountEmail: user['email']?.toString(),
      displayName: user['display_name']?.toString(),
      serverBaseUrl: serverBaseUrl,
      deviceId: deviceId,
      cloudConsentGranted: user['cloud_ai_consent'] == true,
      items: localItems,
      syncState: SyncConnectionState.syncing,
    );

    await refreshAllFromBackend();
    syncCoordinator.connectWebSocket(token: token, deviceId: deviceId);
  }

  Future<void> refreshAllFromBackend() async {
    if (!state.isOnlineSession) return;
    try {
      await syncCoordinator.flushOutbox();
      final itemsRes = await apiClient.listItems();
      final remoteItems = (itemsRes['items'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => StudyItemModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      await syncCoordinator.cacheRemoteItems(remoteItems);

      final mRes = await apiClient.listMistakes();
      final remoteMistakes = (mRes['mistakes'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => MistakeEntryModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();

      final tRes = await apiClient.fetchToday();
      final dueIds = (tRes['due_tomorrow'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => e['study_item_id'].toString())
          .toSet();

      final plRes = await apiClient.listPlaylists();
      final pls = (plRes['playlists'] as List<dynamic>? ?? []).whereType<Map>();
      String? activePlId = state.activePlaylistId;
      List<String> plItemIds = state.playlistItemIds;
      if (pls.isNotEmpty) {
        final first = Map<String, dynamic>.from(pls.first);
        activePlId = first['id'].toString();
        plItemIds = (first['items'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => e['study_item_id'].toString())
            .toList();
      } else {
        final created = await apiClient.createPlaylist(name: '默认睡前听单');
        activePlId = created['id'].toString();
      }

      final tbRes = await apiClient.listTextbooks();
      final remoteTbs = (tbRes['textbooks'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => TextbookModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();

      final cRes = await apiClient.listConflicts();
      final remoteConflicts = (cRes['conflicts'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => SyncConflictModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();

      state = state.copyWith(
        items: remoteItems,
        mistakes: remoteMistakes,
        tomorrowPracticeIds: dueIds,
        activePlaylistId: activePlId,
        playlistItemIds: plItemIds,
        textbooks: remoteTbs,
        activeTextbookId:
            state.activeTextbookId ?? (remoteTbs.isNotEmpty ? remoteTbs.first.id : null),
        conflicts: remoteConflicts,
        pendingOutboxCount: await syncCoordinator.pendingOutboxCount(),
        syncState: syncCoordinator.connectionState,
      );
    } catch (_) {
      state = state.copyWith(syncState: SyncConnectionState.offline);
    }
  }

  Future<void> logoutAndSwitchAccount({bool wipeCache = false}) async {
    apiClient.setToken(null);
    await syncCoordinator.closeSession(wipeUserData: wipeCache);
    state = _buildDemoState(authenticated: false, offlineDemo: false);
  }

  void toggleDarkMode() =>
      state = state.copyWith(isDarkMode: !state.isDarkMode);

  Future<void> setCloudConsent(bool granted) async {
    state = state.copyWith(cloudConsentGranted: granted);
    if (state.isOnlineSession) {
      try {
        await apiClient.updateCloudConsent(granted);
      } catch (_) {}
    }
  }

  void dismissContinuity() => state = state.copyWith(clearContinuity: true);

  void addItem(StudyItemModel item) {
    state = state.copyWith(items: [item, ...state.items]);
    if (state.isOnlineSession) {
      unawaited(syncCoordinator.enqueueAndSyncStudyItem(item));
    }
  }

  void updateItem(StudyItemModel updated) {
    final prev = state.items.where((i) => i.id == updated.id).firstOrNull;
    final nextItems = [
      for (final it in state.items) it.id == updated.id ? updated : it,
    ];
    final nextMistakes = [
      for (final m in state.mistakes)
        m.studyItemId == updated.id ? m.copyWith(item: updated) : m,
    ];
    state = state.copyWith(items: nextItems, mistakes: nextMistakes);
    if (state.isOnlineSession) {
      unawaited(
        syncCoordinator.enqueueAndSyncStudyItem(
          updated,
          baseVersion: prev?.version ?? updated.version,
        ),
      );
    }
  }

  void recordAttemptResult({
    required StudyItemModel item,
    required bool isCorrect,
    required String dateStr,
    bool isSkipped = false,
  }) {
    if (state.isOnlineSession) {
      unawaited(
        apiClient
            .submitAttempt(
              studyItemId: item.id,
              userAnswer: isCorrect ? item.confirmedAnswer : 'WRONG',
              isSkipped: isSkipped,
              deviceId: state.deviceId,
            )
            .then((_) => refreshAllFromBackend())
            .catchError((_) {}),
      );
    }
    if (isSkipped) return;
    final existingIdx =
        state.mistakes.indexWhere((m) => m.studyItemId == item.id);
    final list = [...state.mistakes];
    if (!isCorrect) {
      if (existingIdx >= 0) {
        final cur = list[existingIdx];
        list[existingIdx] = cur.copyWith(
          errorCount: cur.errorCount + 1,
          masteryStatus: MasteryStatus.toCorrect,
          suggestedMastered: false,
          independentCorrectDates: const [],
        );
      } else {
        list.insert(
          0,
          MistakeEntryModel(
            id: 'mistake-${item.id}',
            studyItemId: item.id,
            masteryStatus: MasteryStatus.toCorrect,
            errorCount: 1,
            item: item,
          ),
        );
      }
    } else if (existingIdx >= 0) {
      final cur = list[existingIdx];
      final dates = {...cur.independentCorrectDates, dateStr}.toList()..sort();
      list[existingIdx] = cur.copyWith(
        independentCorrectDates: dates,
        suggestedMastered:
            dates.length >= 2 && cur.masteryStatus != MasteryStatus.mastered,
      );
    }
    state = state.copyWith(mistakes: list);
  }

  void updateMistakeStatus(String mistakeId, MasteryStatus next) {
    state = state.copyWith(
      mistakes: [
        for (final m in state.mistakes)
          m.id == mistakeId
              ? m.copyWith(
                  masteryStatus: next,
                  suggestedMastered: next == MasteryStatus.mastered
                      ? false
                      : m.suggestedMastered,
                )
              : m,
      ],
    );
    if (state.isOnlineSession) {
      unawaited(
        apiClient
            .patchMistake(mistakeId, {
              'mastery_status': masteryStatusToApi(next),
            })
            .catchError((_) => <String, dynamic>{}),
      );
    }
  }

  void toggleTomorrowPractice(String itemId) {
    final next = {...state.tomorrowPracticeIds};
    final added = !next.contains(itemId);
    if (added) {
      next.add(itemId);
    } else {
      next.remove(itemId);
    }
    state = state.copyWith(tomorrowPracticeIds: next);
    if (state.isOnlineSession) {
      unawaited(
        (added
                ? apiClient.markTomorrowPractice(itemId)
                : apiClient.postponeSchedule(itemId))
            .catchError((_) => <String, dynamic>{}),
      );
    }
  }

  void togglePlaylistItem(String itemId) {
    final next = [...state.playlistItemIds];
    if (next.contains(itemId)) {
      next.remove(itemId);
    } else {
      next.add(itemId);
    }
    state = state.copyWith(playlistItemIds: next);
    if (state.isOnlineSession && state.activePlaylistId != null) {
      unawaited(
        apiClient
            .updatePlaylist(
              state.activePlaylistId!,
              {'ordered_item_ids': next},
            )
            .catchError((_) => <String, dynamic>{}),
      );
    }
  }

  void setPlaylistMode(PlaylistMode mode) {
    state = state.copyWith(playlistMode: mode);
    if (state.isOnlineSession && state.activePlaylistId != null) {
      unawaited(
        apiClient
            .updatePlaylist(
              state.activePlaylistId!,
              {'default_mode': playlistModeToApi(mode)},
            )
            .catchError((_) => <String, dynamic>{}),
      );
    }
  }

  void setPauseSeconds(int seconds) {
    state = state.copyWith(pauseSeconds: seconds);
    if (state.isOnlineSession && state.activePlaylistId != null) {
      unawaited(
        apiClient
            .updatePlaylist(
              state.activePlaylistId!,
              {'default_pause_sec': seconds},
            )
            .catchError((_) => <String, dynamic>{}),
      );
    }
  }

  void setSleepTimerMinutes(int minutes) =>
      state = state.copyWith(sleepTimerMinutes: minutes);

  void markAudioRefreshed(String itemId, int contentVersion) {
    state = state.copyWith(
      cachedAudioVersions: {
        ...state.cachedAudioVersions,
        itemId: contentVersion,
      },
    );
  }

  void registerTextbook(TextbookModel tb) {
    final next = [tb, ...state.textbooks.where((t) => t.id != tb.id)];
    state = state.copyWith(textbooks: next, activeTextbookId: tb.id);
  }

  void removeTextbookLocal(String textbookId) {
    final next = state.textbooks.where((t) => t.id != textbookId).toList();
    state = state.copyWith(
      textbooks: next,
      activeTextbookId: next.isNotEmpty ? next.first.id : null,
    );
  }

  void setAnnotations(List<PdfAnnotationModel> list) =>
      state = state.copyWith(annotations: list);

  void addAnnotation(PdfAnnotationModel ann) =>
      state = state.copyWith(annotations: [...state.annotations, ann]);

  void resolveConflict(String conflictId, {required bool keepLocal}) {
    final conflict =
        state.conflicts.where((c) => c.id == conflictId).firstOrNull;
    if (conflict == null) return;
    final chosenNote = keepLocal ? conflict.localText : conflict.serverText;
    final nextItems = [
      for (final it in state.items)
        it.id == conflict.entityId
            ? it.copyWith(personalNote: chosenNote, version: it.version + 1)
            : it,
    ];
    state = state.copyWith(
      items: nextItems,
      conflicts: state.conflicts.where((c) => c.id != conflictId).toList(),
    );
    if (state.isOnlineSession) {
      unawaited(
        syncCoordinator
            .resolveConflictOnServerAndLocal(conflictId, keepLocal: keepLocal)
            .catchError((_) {}),
      );
    }
  }
}

final studyStoreProvider =
    NotifierProvider<StudyStoreNotifier, StudyState>(StudyStoreNotifier.new);
