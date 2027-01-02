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

/// Shared helper to normalize objective answers (`"A"`, `"A. 正确"`, `"ABDE"`, `"正确"`, etc.)
/// into a canonical sorted set of uppercase option letters.
Set<String> parseObjectiveAnswerLetters(String? raw) {
  if (raw == null) return const {};
  final s = raw.trim().toUpperCase();
  if (s.isEmpty) return const {};
  if (s == 'TRUE' || s == 'T' || s == '对' || s == '正确' || s == '√') {
    return {'A'};
  }
  if (s == 'FALSE' || s == 'F' || s == '错' || s == '错误' || s == '×') {
    return {'B'};
  }
  // Option label form e.g. "A. 坚持与时俱进" or "B、错误"
  final singleOpt = RegExp(r'^([A-J])[\.\、\s]');
  final m = singleOpt.firstMatch(s);
  if (m != null) return {m.group(1)!};
  // Pure letter string or comma-separated letters e.g. "ABDE" / "A, B, D"
  final compact = s.replaceAll(RegExp(r'[\s,，、；;]+'), '');
  if (compact.isNotEmpty && RegExp(r'^[A-J]+$').hasMatch(compact)) {
    return compact.split('').toSet();
  }
  // Fallback: extract leading letter if present
  if (RegExp(r'^[A-J]$').hasMatch(s[0])) return {s[0]};
  return {s};
}

String formatLetterSet(Set<String> letters) {
  final sorted = letters.toList()..sort();
  return sorted.join();
}

/// Centralized Practice Session state kept OUTSIDE the widget tree so
/// rotating, split-screening, or resizing NEVER loses unsaved choices,
/// draft text, or reveals the explanation pane early (A08!).
class PracticeSessionState {
  final String? activeItemId;
  final String? selectedOption;
  final Set<String> selectedOptions;
  final String draftText;
  final bool submitted;
  final bool? lastIsCorrect;
  final bool explanationUnlocked;
  final bool usedAiReference;
  final String? submittedLetters;
  final String? correctLetters;
  final String? gradingFeedback;

  const PracticeSessionState({
    this.activeItemId,
    this.selectedOption,
    this.selectedOptions = const {},
    this.draftText = '',
    this.submitted = false,
    this.lastIsCorrect,
    this.explanationUnlocked = false,
    this.usedAiReference = false,
    this.submittedLetters,
    this.correctLetters,
    this.gradingFeedback,
  });

  bool get hasSelection =>
      selectedOptions.isNotEmpty ||
      (selectedOption != null && selectedOption!.isNotEmpty);

  PracticeSessionState copyWith({
    String? activeItemId,
    String? selectedOption,
    Set<String>? selectedOptions,
    String? draftText,
    bool? submitted,
    bool? lastIsCorrect,
    bool? explanationUnlocked,
    bool? usedAiReference,
    String? submittedLetters,
    String? correctLetters,
    String? gradingFeedback,
  }) =>
      PracticeSessionState(
        activeItemId: activeItemId ?? this.activeItemId,
        selectedOption: selectedOption ?? this.selectedOption,
        selectedOptions: selectedOptions ?? this.selectedOptions,
        draftText: draftText ?? this.draftText,
        submitted: submitted ?? this.submitted,
        lastIsCorrect: lastIsCorrect ?? this.lastIsCorrect,
        explanationUnlocked: explanationUnlocked ?? this.explanationUnlocked,
        usedAiReference: usedAiReference ?? this.usedAiReference,
        submittedLetters: submittedLetters ?? this.submittedLetters,
        correctLetters: correctLetters ?? this.correctLetters,
        gradingFeedback: gradingFeedback ?? this.gradingFeedback,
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
    state = state.copyWith(
      selectedOption: option,
      selectedOptions: {option},
    );
  }

  void toggleOption(String option, {required bool isMulti}) {
    if (state.submitted) return;
    if (!isMulti) {
      chooseOption(option);
      return;
    }
    final next = {...state.selectedOptions};
    if (next.contains(option)) {
      next.remove(option);
    } else {
      next.add(option);
    }
    state = state.copyWith(
      selectedOptions: next,
      selectedOption: next.isEmpty ? '' : next.first,
    );
  }

  void updateDraft(String text) {
    state = state.copyWith(draftText: text);
  }

  void submitObjective(StudyItemModel item) {
    final hasConfirmed =
        item.confirmedAnswer != null && item.confirmedAnswer!.trim().isNotEmpty;
    final refRaw = hasConfirmed
        ? item.confirmedAnswer!.trim()
        : (item.aiSuggestedAnswer?.trim() ?? '');

    final chosenList = state.selectedOptions.isNotEmpty
        ? state.selectedOptions
        : (state.selectedOption != null && state.selectedOption!.isNotEmpty
            ? {state.selectedOption!}
            : <String>{});
    final pickedLetters = <String>{};
    for (final opt in chosenList) {
      pickedLetters.addAll(parseObjectiveAnswerLetters(opt));
    }
    final pickedStr = formatLetterSet(pickedLetters);

    if (refRaw.isEmpty) {
      state = state.copyWith(
        submitted: true,
        lastIsCorrect: null,
        explanationUnlocked: true,
        usedAiReference: false,
        submittedLetters: pickedStr,
        correctLetters: '',
        gradingFeedback: '本题暂无参考答案，已解锁解析供自行核对。',
      );
      return;
    }

    final correctSet = parseObjectiveAnswerLetters(refRaw);
    final correctStr = formatLetterSet(correctSet);
    final ok = pickedLetters.isNotEmpty &&
        pickedLetters.length == correctSet.length &&
        pickedLetters.containsAll(correctSet);

    String feedback;
    if (ok) {
      feedback = '回答正确（$pickedStr）';
    } else {
      final missed = (correctSet.difference(pickedLetters).toList()..sort()).join();
      final extra = (pickedLetters.difference(correctSet).toList()..sort()).join();
      if (correctSet.length > 1) {
        final parts = <String>[];
        if (missed.isNotEmpty) parts.add('漏选 $missed');
        if (extra.isNotEmpty) parts.add('错选 $extra');
        feedback =
            '你选了 ${pickedStr.isEmpty ? '（未选）' : pickedStr}，正确答案是 $correctStr${parts.isNotEmpty ? '（${parts.join('，')}）' : ''}';
      } else {
        feedback =
            '你选了 ${pickedStr.isEmpty ? '（未选）' : pickedStr}，正确答案是 $correctStr';
      }
    }

    state = state.copyWith(
      submitted: true,
      lastIsCorrect: ok,
      explanationUnlocked: true,
      usedAiReference: !hasConfirmed,
      submittedLetters: pickedStr,
      correctLetters: correctStr,
      gradingFeedback: feedback,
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
  final List<Map<String, dynamic>> questionBanks;
  final int questionBankTotalCount;
  final String activeVoiceId;
  final String activeVoiceName;
  final bool dashscopeConfigured;
  final List<SyncConflictModel> conflicts;
  final String? continuityHint;
  final String? activeOcrStatus;

  const StudyState({
    this.isAuthenticated = false,
    this.isOfflineDemoMode = false,
    this.userId,
    this.currentAccountEmail = 'xiaolin@example.com',
    this.displayName = '小林',
    this.serverBaseUrl = 'http://127.0.0.1:8008/api/v1',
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
    this.questionBanks = const [],
    this.questionBankTotalCount = 0,
    this.activeVoiceId = 'longxiaochun_v2',
    this.activeVoiceName = '龙小淳',
    this.dashscopeConfigured = false,
    this.conflicts = const [],
    this.continuityHint,
    this.activeOcrStatus,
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
    List<Map<String, dynamic>>? questionBanks,
    int? questionBankTotalCount,
    String? activeVoiceId,
    String? activeVoiceName,
    bool? dashscopeConfigured,
    List<SyncConflictModel>? conflicts,
    String? continuityHint,
    bool clearContinuity = false,
    String? activeOcrStatus,
    bool clearOcrStatus = false,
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
        questionBanks: questionBanks ?? this.questionBanks,
        questionBankTotalCount:
            questionBankTotalCount ?? this.questionBankTotalCount,
        activeVoiceId: activeVoiceId ?? this.activeVoiceId,
        activeVoiceName: activeVoiceName ?? this.activeVoiceName,
        dashscopeConfigured: dashscopeConfigured ?? this.dashscopeConfigured,
        conflicts: conflicts ?? this.conflicts,
        continuityHint:
            clearContinuity ? null : (continuityHint ?? this.continuityHint),
        activeOcrStatus:
            clearOcrStatus ? null : (activeOcrStatus ?? this.activeOcrStatus),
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
      final prevById = {for (final it in state.items) it.id: it};
      final merged = [
        for (final it in payload.items)
          it.copyWith(
            sourceAssetId: it.sourceAssetId ?? prevById[it.id]?.sourceAssetId,
            localImagePath:
                it.localImagePath ?? prevById[it.id]?.localImagePath,
            sourceAnchor: it.sourceAnchor ?? prevById[it.id]?.sourceAnchor,
            tags: it.tags.isNotEmpty
                ? it.tags
                : (prevById[it.id]?.tags ?? const []),
          ),
      ];
      state = state.copyWith(
        items: payload.items.isNotEmpty ? merged : state.items,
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

  Future<void> devQuickLoginOnline({
    required String serverBaseUrl,
    String email = 'na@gmail.com',
  }) async {
    apiClient.updateBaseUrl(serverBaseUrl);
    final devId = await _ensureDeviceId();
    final res = await apiClient.devQuickLogin(
      email: email,
      deviceId: devId,
      deviceName: defaultTargetPlatform.name,
      platform: defaultTargetPlatform.name,
    );
    await _finishOnlineAuth(res, serverBaseUrl: serverBaseUrl, deviceId: devId);
  }

  /// Restores the last persisted online session; in debug builds, if the user
  /// has not explicitly logged out, automatically signs into the local `test`
  /// (`na@gmail.com`) account to avoid repetitive emulator typing.
  Future<bool> restoreOrAutoLogin({required String defaultServerBaseUrl}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedToken = prefs.getString('studyecho_session_token');
      final savedServer =
          prefs.getString('studyecho_session_server') ?? defaultServerBaseUrl;
      final explicitLogout =
          prefs.getBool('studyecho_explicit_logout') ?? false;

      if (savedToken != null && savedToken.isNotEmpty) {
        apiClient.updateBaseUrl(savedServer);
        apiClient.setToken(savedToken);
        try {
          final meRes = await apiClient.getMe();
          final user = Map<String, dynamic>.from(meRes['user'] as Map);
          final devId = await _ensureDeviceId();
          await _finishOnlineAuth(
            {'access_token': savedToken, 'user': user},
            serverBaseUrl: savedServer,
            deviceId: devId,
          );
          return true;
        } catch (_) {
          apiClient.setToken(null);
        }
      }

      if (kDebugMode && !explicitLogout) {
        try {
          await devQuickLoginOnline(
            serverBaseUrl: defaultServerBaseUrl,
            email: 'na@gmail.com',
          );
          return true;
        } catch (_) {
          return false;
        }
      }
    } catch (_) {}
    return false;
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

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('studyecho_session_token', token);
      await prefs.setString('studyecho_session_server', serverBaseUrl);
      await prefs.setBool('studyecho_explicit_logout', false);
    } catch (_) {}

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
      await syncCoordinator.replaceRemoteItems(remoteItems);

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

      List<Map<String, dynamic>> remoteBanks = state.questionBanks;
      int bankTotal = state.questionBankTotalCount;
      try {
        final bRes = await apiClient.listQuestionBanks();
        remoteBanks = (bRes['banks'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        bankTotal = (bRes['total_questions'] as num?)?.toInt() ?? 0;
      } catch (_) {}

      String voiceId = state.activeVoiceId;
      String voiceName = state.activeVoiceName;
      bool dsConfigured = state.dashscopeConfigured;
      try {
        final vRes = await apiClient.listVoices();
        voiceId = vRes['active_voice_id']?.toString() ?? voiceId;
        voiceName = vRes['active_voice_name']?.toString() ?? voiceName;
        dsConfigured = vRes['dashscope_configured'] == true;
      } catch (_) {}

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
        questionBanks: remoteBanks,
        questionBankTotalCount: bankTotal,
        activeVoiceId: voiceId,
        activeVoiceName: voiceName,
        dashscopeConfigured: dsConfigured,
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
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('studyecho_session_token');
      await prefs.setBool('studyecho_explicit_logout', true);
    } catch (_) {}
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

  void setActiveOcrStatus(String? message) {
    if (message == null || message.trim().isEmpty) {
      state = state.copyWith(clearOcrStatus: true);
    } else {
      state = state.copyWith(activeOcrStatus: message);
    }
  }

  void addItem(StudyItemModel item) {
    state = state.copyWith(items: [item, ...state.items]);
    if (state.isOnlineSession) {
      unawaited(syncCoordinator.enqueueAndSyncStudyItem(item));
    }
  }

  /// Adds an item that was ALREADY created on the server (e.g. via OCR)
  /// without re-pushing a redundant outbox mutation that could trigger conflicts.
  void addServerItem(StudyItemModel item) {
    final exists = state.items.any((i) => i.id == item.id);
    final nextItems = exists
        ? [for (final it in state.items) it.id == item.id ? item : it]
        : [item, ...state.items];
    state = state.copyWith(items: nextItems);
    unawaited(syncCoordinator.cacheRemoteItems([item]));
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

  Future<void> deleteItem(String itemId) async {
    await batchDeleteItems([itemId]);
  }

  Future<void> batchDeleteItems(List<String> itemIds) async {
    final idSet = itemIds.where((e) => e.trim().isNotEmpty).toSet();
    if (idSet.isEmpty) return;
    state = state.copyWith(
      items: state.items.where((i) => !idSet.contains(i.id)).toList(),
      mistakes:
          state.mistakes.where((m) => !idSet.contains(m.studyItemId)).toList(),
      playlistItemIds:
          state.playlistItemIds.where((id) => !idSet.contains(id)).toList(),
      tomorrowPracticeIds:
          state.tomorrowPracticeIds.where((id) => !idSet.contains(id)).toSet(),
    );
    await syncCoordinator.deleteLocalItems(idSet.toList());
    if (state.isOnlineSession) {
      final remoteIds = idSet
          .where(
            (id) =>
                !id.startsWith('cap-') &&
                !id.startsWith('txt-') &&
                !id.startsWith('split-'),
          )
          .toList();
      if (remoteIds.isNotEmpty) {
        try {
          if (remoteIds.length == 1) {
            await apiClient.deleteItem(remoteIds.first);
          } else {
            await apiClient.batchDeleteItems(remoteIds);
          }
        } catch (_) {}
      }
    }
  }

  Future<void> batchDeleteMistakes(
    List<String> mistakeIds, {
    bool deleteItems = false,
  }) async {
    final mSet = mistakeIds.where((e) => e.trim().isNotEmpty).toSet();
    if (mSet.isEmpty) return;
    final affectedItemIds = state.mistakes
        .where((m) => mSet.contains(m.id))
        .map((m) => m.studyItemId)
        .toSet();
    state = state.copyWith(
      mistakes: state.mistakes.where((m) => !mSet.contains(m.id)).toList(),
      items: deleteItems
          ? state.items.where((i) => !affectedItemIds.contains(i.id)).toList()
          : state.items,
      playlistItemIds: deleteItems
          ? state.playlistItemIds
              .where((id) => !affectedItemIds.contains(id))
              .toList()
          : state.playlistItemIds,
      tomorrowPracticeIds: deleteItems
          ? state.tomorrowPracticeIds
              .where((id) => !affectedItemIds.contains(id))
              .toSet()
          : state.tomorrowPracticeIds,
    );
    if (deleteItems && affectedItemIds.isNotEmpty) {
      await syncCoordinator.deleteLocalItems(affectedItemIds.toList());
    }
    if (state.isOnlineSession) {
      final remoteMistakeIds =
          mSet.where((id) => !id.startsWith('mistake-')).toList();
      if (remoteMistakeIds.isNotEmpty) {
        try {
          await apiClient.batchDeleteMistakes(
            remoteMistakeIds,
            deleteItems: deleteItems,
          );
        } catch (_) {}
      } else if (deleteItems && affectedItemIds.isNotEmpty) {
        final remoteItemIds = affectedItemIds
            .where(
              (id) =>
                  !id.startsWith('cap-') &&
                  !id.startsWith('txt-') &&
                  !id.startsWith('split-'),
            )
            .toList();
        if (remoteItemIds.isNotEmpty) {
          try {
            await apiClient.batchDeleteItems(remoteItemIds);
          } catch (_) {}
        }
      }
    }
  }

  void batchRemoveFromPlaylist(List<String> itemIds) {
    final idSet = itemIds.where((e) => e.trim().isNotEmpty).toSet();
    if (idSet.isEmpty) return;
    final next =
        state.playlistItemIds.where((id) => !idSet.contains(id)).toList();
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

  void recordAttemptResult({
    required StudyItemModel item,
    required bool isCorrect,
    required String dateStr,
    bool isSkipped = false,
    String? userAnswer,
  }) {
    if (state.isOnlineSession) {
      unawaited(
        apiClient
            .submitAttempt(
              studyItemId: item.id,
              userAnswer: userAnswer ??
                  (isCorrect
                      ? (item.confirmedAnswer ?? item.aiSuggestedAnswer)
                      : 'WRONG'),
              isSkipped: isSkipped,
              selfRating: item.options.isEmpty
                  ? (isCorrect ? 'mastered' : 'wrong')
                  : null,
              deviceId: state.deviceId,
            )
            .catchError((_) async {
              // If backend blocks auto-grading (e.g. unconfirmed AI answer) and user got it wrong,
              // still ensure it is persisted into the Mistake Book immediately!
              if (!isSkipped && !isCorrect) {
                try {
                  await apiClient.addManualMistake(item.id);
                } catch (_) {}
              }
              return <String, dynamic>{};
            })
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

  Future<void> addItemToMistakeBook(StudyItemModel item) async {
    final exists = state.mistakes.any((m) => m.studyItemId == item.id);
    if (!exists) {
      final list = [
        MistakeEntryModel(
          id: 'mistake-${item.id}',
          studyItemId: item.id,
          masteryStatus: MasteryStatus.toCorrect,
          errorCount: 1,
          item: item,
        ),
        ...state.mistakes,
      ];
      state = state.copyWith(mistakes: list);
    }
    if (state.isOnlineSession &&
        !item.id.startsWith('cap-') &&
        !item.id.startsWith('txt-') &&
        !item.id.startsWith('split-')) {
      try {
        await apiClient.addManualMistake(item.id);
        await refreshAllFromBackend();
      } catch (_) {}
    }
  }

  void updateMistakeReasons(String mistakeId, List<String> reasons) {
    final cleaned = reasons
        .map((r) => r.trim())
        .where((r) => r.isNotEmpty)
        .toSet()
        .toList();
    state = state.copyWith(
      mistakes: [
        for (final m in state.mistakes)
          m.id == mistakeId ? m.copyWith(mistakeReasons: cleaned) : m,
      ],
    );
    if (state.isOnlineSession && !mistakeId.startsWith('mistake-')) {
      unawaited(
        apiClient
            .patchMistake(mistakeId, {'mistake_reasons': cleaned})
            .catchError((_) => <String, dynamic>{}),
      );
    }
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

  void selectTextbook(String textbookId) {
    state = state.copyWith(activeTextbookId: textbookId);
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
