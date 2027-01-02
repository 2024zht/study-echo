import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Complete REST & WebSocket API client for 知响 StudyEcho FastAPI backend.
class ApiClient {
  final Dio dio;
  String? _token;

  ApiClient({String baseUrl = 'http://127.0.0.1:8000/api/v1'})
      : dio = Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 30),
            headers: {'Content-Type': 'application/json'},
          ),
        ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (_token != null && _token!.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $_token';
          }
          handler.next(options);
        },
      ),
    );
  }

  void setToken(String? token) => _token = token;
  String? get token => _token;
  String get baseUrl => dio.options.baseUrl;

  void updateBaseUrl(String baseUrl) {
    final cleaned = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    dio.options.baseUrl = cleaned;
  }

  /// Convert http(s)://host:port/api/v1 -> ws(s)://host:port/api/v1/sync/ws
  String get wsBaseUrl {
    final uri = Uri.parse(baseUrl);
    final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
    return uri.replace(scheme: scheme, path: '${uri.path}/sync/ws').toString();
  }

  Future<bool> checkHealth() async {
    try {
      final root = baseUrl.replaceFirst(RegExp(r'/api/v1/?$'), '');
      final resp = await dio.get('$root/health');
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // ---- Auth ----

  Future<Map<String, dynamic>> register({
    required String email,
    required String password,
    required String displayName,
    String? deviceId,
    String deviceName = 'Flutter Device',
    String platform = 'android',
  }) async {
    final resp = await dio.post('/auth/register', data: {
      'email': email,
      'password': password,
      'display_name': displayName,
      'device_id': deviceId,
      'device_name': deviceName,
      'platform': platform,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
    String? deviceId,
    String deviceName = 'Flutter Device',
    String platform = 'android',
  }) async {
    final resp = await dio.post('/auth/login', data: {
      'email': email,
      'password': password,
      'device_id': deviceId,
      'device_name': deviceName,
      'platform': platform,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> devQuickLogin({
    String email = 'na@gmail.com',
    String? deviceId,
    String deviceName = 'Flutter Device',
    String platform = 'android',
  }) async {
    final resp = await dio.post('/auth/dev-quick-login', data: {
      'email': email,
      'device_id': deviceId,
      'device_name': deviceName,
      'platform': platform,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> getMe() async {
    final resp = await dio.get('/auth/me');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  // ---- Assets / Capture / OCR (F01) ----

  Future<Map<String, dynamic>> uploadImage(
    String filePath, {
    bool forceSave = false,
  }) async {
    final form = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath),
      'force_save': forceSave,
    });
    final resp = await dio.post('/assets/upload-image', data: form);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> captureLinkOrText({
    required String assetType,
    String? rawUrl,
    String? rawText,
    String? title,
    String? subject,
  }) async {
    final resp = await dio.post('/assets/capture', data: {
      'asset_type': assetType,
      'raw_url': rawUrl,
      'raw_text': rawText,
      'title': title,
      'subject': subject,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> retryOcr(
    String assetId, {
    String? customPrompt,
  }) async {
    final trimmed = customPrompt?.trim();
    final resp = await dio.post(
      '/assets/$assetId/ocr/retry',
      data: (trimmed != null && trimmed.isNotEmpty)
          ? {'custom_prompt': trimmed}
          : null,
      options: Options(receiveTimeout: const Duration(seconds: 120)),
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Uint8List> downloadAssetBytes(String assetId) async {
    final resp = await dio.get<List<int>>(
      '/assets/$assetId/file',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(resp.data ?? const []);
  }

  // ---- Study Items ----

  Future<Map<String, dynamic>> listItems({
    String? keyword,
    String? subject,
    String? reviewState,
  }) async {
    final resp = await dio.get('/items', queryParameters: {
      if (keyword != null && keyword.isNotEmpty) 'keyword': keyword,
      if (subject != null && subject.isNotEmpty) 'subject': subject,
      if (reviewState != null && reviewState.isNotEmpty)
        'review_state': reviewState,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> createItem(Map<String, dynamic> payload) async {
    final resp = await dio.post('/items', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> patchItem(
    String itemId,
    Map<String, dynamic> patch,
  ) async {
    final resp = await dio.patch('/items/$itemId', data: patch);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<void> deleteItem(String itemId) async {
    await dio.delete('/items/$itemId');
  }

  Future<void> batchDeleteItems(List<String> itemIds) async {
    if (itemIds.isEmpty) return;
    await dio.post('/items/batch-delete', data: {'item_ids': itemIds});
  }

  Future<Uint8List> downloadItemCropImage(
    String itemId, {
    bool full = false,
  }) async {
    final resp = await dio.get<List<int>>(
      '/items/$itemId/crop-image',
      queryParameters: {if (full) 'full': true},
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(resp.data ?? const []);
  }

  Future<Map<String, dynamic>> splitItem(
    String itemId,
    List<Map<String, dynamic>> parts,
  ) async {
    final resp = await dio.post('/items/$itemId/split', data: {'parts': parts});
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> aiEditFormula({
    required String itemId,
    required String instruction,
    String field = 'stem',
    int? optionIndex,
    String? currentText,
    String? targetFormula,
    bool useSourceImage = false,
    bool apply = false,
  }) async {
    final resp = await dio.post(
      '/items/$itemId/ai-edit-formula',
      data: {
        'field': field,
        'option_index': ?optionIndex,
        'current_text': ?currentText,
        if (targetFormula != null && targetFormula.isNotEmpty)
          'target_formula': targetFormula,
        'instruction': instruction,
        'use_source_image': useSourceImage,
        'apply': apply,
      },
      options: Options(receiveTimeout: const Duration(seconds: 60)),
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  // ---- Mistakes & Today (F02) ----

  Future<Map<String, dynamic>> fetchToday() async {
    final resp = await dio.get('/today');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> markTomorrowPractice(
    String studyItemId, {
    String? targetDate,
  }) async {
    final resp = await dio.post('/today/tomorrow-practice', data: {
      'study_item_id': studyItemId,
      'target_date': ?targetDate,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> postponeSchedule(
    String studyItemId, {
    int days = 1,
  }) async {
    final resp = await dio.post('/today/postpone', data: {
      'study_item_id': studyItemId,
      'days': days,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> listMistakes({
    bool includeMastered = false,
  }) async {
    final resp = await dio.get('/mistakes', queryParameters: {
      'include_mastered': includeMastered,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> patchMistake(
    String mistakeId,
    Map<String, dynamic> patch,
  ) async {
    final resp = await dio.patch('/mistakes/$mistakeId', data: patch);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> addManualMistake(
    String studyItemId, {
    List<String> mistakeReasons = const [],
  }) async {
    final resp = await dio.post('/mistakes/manual', data: {
      'study_item_id': studyItemId,
      'mistake_reasons': mistakeReasons,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<void> batchDeleteMistakes(
    List<String> mistakeIds, {
    bool deleteItems = false,
  }) async {
    if (mistakeIds.isEmpty) return;
    await dio.post('/mistakes/batch-delete', data: {
      'mistake_ids': mistakeIds,
      'delete_items': deleteItems,
    });
  }

  Future<Map<String, dynamic>> submitAttempt({
    required String studyItemId,
    String? userAnswer,
    bool isSkipped = false,
    String? selfRating,
    bool hintViewed = false,
    List<String> mistakeReasons = const [],
    String? deviceId,
  }) async {
    final resp = await dio.post('/mistakes/attempts', data: {
      'study_item_id': studyItemId,
      'user_answer': userAnswer,
      'is_skipped': isSkipped,
      'self_rating': selfRating,
      'hint_viewed': hintViewed,
      'mistake_reasons': mistakeReasons,
      'device_id': ?deviceId,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  // ---- Playlists & TTS (F03) ----

  Future<Map<String, dynamic>> listPlaylists() async {
    final resp = await dio.get('/playlists');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> createPlaylist({
    required String name,
    String defaultMode = 'pause_qa',
    int defaultPauseSec = 8,
    List<String> studyItemIds = const [],
  }) async {
    final resp = await dio.post('/playlists', data: {
      'name': name,
      'default_mode': defaultMode,
      'default_pause_sec': defaultPauseSec,
      'study_item_ids': studyItemIds,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> updatePlaylist(
    String playlistId,
    Map<String, dynamic> patch,
  ) async {
    final resp = await dio.patch('/playlists/$playlistId', data: patch);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> preflightPlaylist(
    String playlistId, {
    String? mode,
    int? pauseSec,
  }) async {
    final resp = await dio.post(
      '/playlists/$playlistId/preflight',
      queryParameters: {
        'mode': ?mode,
        'pause_sec': ?pauseSec,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> synthesizePlaylist(
    String playlistId, {
    double speed = 1.0,
    String? voiceId,
  }) async {
    final resp = await dio.post(
      '/playlists/$playlistId/synthesize',
      queryParameters: {
        'speed': speed,
        'voice_id': ?voiceId,
      },
      options: Options(receiveTimeout: const Duration(seconds: 90)),
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Uint8List> downloadAudioSegmentBytes(
    String studyItemId,
    String segmentType,
  ) async {
    final resp = await dio.get<List<int>>(
      '/playlists/audio/$studyItemId/$segmentType',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(resp.data ?? const []);
  }

  // ---- Textbooks / PDF Annotations / Question Gen (F04) ----

  Future<Map<String, dynamic>> listTextbooks() async {
    final resp = await dio.get('/textbooks');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> importTextbookPdf(
    String filePath, {
    String? title,
    String? subject,
  }) async {
    final form = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath),
      'title': ?title,
      'subject': ?subject,
    });
    final resp = await dio.post('/textbooks/import', data: form);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Uint8List> downloadTextbookPdfBytes(String textbookId) async {
    final resp = await dio.get<List<int>>(
      '/textbooks/$textbookId/file',
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(minutes: 5),
      ),
    );
    return Uint8List.fromList(resp.data ?? const []);
  }

  /// Stream large PDF textbooks directly to disk with download progress (PRD F05).
  Future<void> downloadTextbookPdfToFile(
    String textbookId,
    String savePath, {
    void Function(int received, int total)? onReceiveProgress,
  }) async {
    await dio.download(
      '/textbooks/$textbookId/file',
      savePath,
      onReceiveProgress: onReceiveProgress,
      options: Options(receiveTimeout: const Duration(minutes: 5)),
    );
  }

  Future<Map<String, dynamic>> hitTestTextbook(
    String textbookId, {
    required int pageIndex,
    List<double>? normRect,
    List<List<double>>? lassoPolygon,
    List<String>? excludedBlockIds,
  }) async {
    final resp = await dio.post('/textbooks/$textbookId/hit-test', data: {
      'page_index': pageIndex,
      'norm_rect': ?normRect,
      'lasso_polygon': ?lassoPolygon,
      'excluded_block_ids': ?excludedBlockIds,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> listAnnotations(String textbookId) async {
    final resp = await dio.get('/textbooks/$textbookId/annotations');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> listTextbookQuestions(
    String textbookId, {
    String? annotationId,
  }) async {
    final resp = await dio.get(
      '/textbooks/$textbookId/questions',
      queryParameters: {'annotation_id': ?annotationId},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> deleteAnnotation(String annotationId) async {
    final resp = await dio.delete('/textbooks/annotations/$annotationId');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> updateTextbookProgress(
    String textbookId, {
    required int lastPageIndex,
  }) async {
    final resp = await dio.patch(
      '/textbooks/$textbookId/progress',
      data: {'last_page_index': lastPageIndex},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> createAnnotation(
    String textbookId,
    Map<String, dynamic> payload,
  ) async {
    final resp =
        await dio.post('/textbooks/$textbookId/annotations', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> patchAnnotation(
    String annotationId,
    Map<String, dynamic> patch,
  ) async {
    final resp = await dio.patch('/textbooks/annotations/$annotationId', data: patch);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> generateQuestions(
    String textbookId, {
    required List<String> annotationIds,
    List<String> questionTypes = const ['single', 'multi', 'judge', 'short_answer'],
    int requestedCount = 5,
    String difficulty = 'medium',
    String sourceMode = 'ai',
    List<String>? bankIds,
  }) async {
    final resp = await dio.post(
      '/textbooks/$textbookId/generate-questions',
      data: {
        'annotation_ids': annotationIds,
        'question_types': questionTypes,
        'requested_count': requestedCount,
        'difficulty': difficulty,
        'source_mode': sourceMode,
        'bank_ids': ?bankIds,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  // ---- Question Banks (Zero-Token Upload & Matching) ----

  Future<Map<String, dynamic>> listQuestionBanks() async {
    final resp = await dio.get('/question-banks');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> importQuestionBank(
    String filePath, {
    String? name,
    String? subject,
    String parseMode = 'auto',
    int? pageStart,
    int? pageEnd,
  }) async {
    final form = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath),
      'name': ?name,
      'subject': ?subject,
      'parse_mode': parseMode,
      'page_start': ?pageStart,
      'page_end': ?pageEnd,
    });
    final resp = await dio.post(
      '/question-banks/import',
      data: form,
      options: Options(receiveTimeout: const Duration(minutes: 4)),
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> getBankQuestions(
    String bankId, {
    String? questionType,
    String? chapter,
    String? keyword,
    bool shuffle = false,
    int? limit,
  }) async {
    final resp = await dio.get(
      '/question-banks/$bankId/questions',
      queryParameters: {
        if (questionType != null && questionType != 'all')
          'question_type': questionType,
        if (chapter != null && chapter != 'all') 'chapter': chapter,
        if (keyword != null && keyword.trim().isNotEmpty)
          'keyword': keyword.trim(),
        if (shuffle) 'shuffle': true,
        'limit': ?limit,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> exportQuestionBank(
    String bankId, {
    String fmt = 'markdown',
  }) async {
    final resp = await dio.get(
      '/question-banks/$bankId/export',
      queryParameters: {'fmt': fmt},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> submitBankAnswer(
    String bankId,
    String questionId, {
    String? userAnswer,
    String? selfRating,
    bool addToMistakesIfWrong = true,
    bool forceAddToMistakes = false,
  }) async {
    final resp = await dio.post(
      '/question-banks/$bankId/questions/$questionId/submit',
      data: {
        'user_answer': ?userAnswer,
        'self_rating': ?selfRating,
        'add_to_mistakes_if_wrong': addToMistakesIfWrong,
        'force_add_to_mistakes': forceAddToMistakes,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> deleteQuestionBank(String bankId) async {
    final resp = await dio.delete('/question-banks/$bankId');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  // ---- Alibaba Cloud DashScope CosyVoice v2 & Voice Cloning ----

  Future<Map<String, dynamic>> listVoices() async {
    final resp = await dio.get('/voices');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> saveDashScopeKey(String apiKey) async {
    final resp = await dio.post(
      '/voices/config',
      data: {'dashscope_api_key': apiKey},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> clearDashScopeKey() async {
    final resp = await dio.delete('/voices/config');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> selectActiveVoice(String voiceId) async {
    final resp = await dio.post(
      '/voices/select',
      data: {'voice_id': voiceId},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> cloneVoice({
    required String name,
    required bool consentConfirmed,
    String? filePath,
    String? audioUrl,
    String? description,
  }) async {
    final map = <String, dynamic>{
      'name': name,
      'consent_confirmed': consentConfirmed.toString(),
      'audio_url': ?audioUrl,
      'description': ?description,
    };
    if (filePath != null && filePath.isNotEmpty) {
      map['file'] = await MultipartFile.fromFile(filePath);
    }
    final form = FormData.fromMap(map);
    final resp = await dio.post(
      '/voices/clone',
      data: form,
      options: Options(receiveTimeout: const Duration(minutes: 2)),
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Uint8List> fetchVoicePreviewBytes(String voiceId) async {
    final resp = await dio.post<List<int>>(
      '/voices/$voiceId/preview',
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(seconds: 45),
      ),
    );
    return Uint8List.fromList(resp.data ?? const <int>[]);
  }

  Future<Map<String, dynamic>> deleteClonedVoice(String profileId) async {
    final resp = await dio.delete('/voices/$profileId');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> getTextbookDeleteImpact(String textbookId) async {
    final resp = await dio.get('/textbooks/$textbookId/delete-impact');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> deleteTextbook(
    String textbookId, {
    bool keepDerived = true,
  }) async {
    final resp = await dio.delete(
      '/textbooks/$textbookId',
      queryParameters: {'keep_derived': keepDerived},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  // ---- Sync & Continuity (F05) ----

  Future<Map<String, dynamic>> syncPush({
    String? deviceId,
    required List<Map<String, dynamic>> mutations,
  }) async {
    final resp = await dio.post('/sync/push', data: {
      'device_id': deviceId,
      'mutations': mutations,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> syncPull({int sinceSeq = 0}) async {
    final resp =
        await dio.get('/sync/pull', queryParameters: {'since_seq': sinceSeq});
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> listConflicts() async {
    final resp = await dio.get('/sync/conflicts');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> resolveConflict(
    String conflictId, {
    required String choice, // keep_local | keep_server | merged
    Map<String, dynamic>? mergedPayload,
    String? deviceId,
  }) async {
    final resp = await dio.post('/sync/conflicts/$conflictId/resolve', data: {
      'choice': choice,
      'merged_payload': ?mergedPayload,
      'device_id': ?deviceId,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> updateContinuity({
    required String deviceId,
    required String deviceName,
    required String platform,
    required Map<String, dynamic> continuity,
  }) async {
    final resp = await dio.post('/sync/continuity', data: {
      'device_id': deviceId,
      'device_name': deviceName,
      'platform': platform,
      'continuity': continuity,
    });
    return Map<String, dynamic>.from(resp.data as Map);
  }

  // ---- Privacy ----

  Future<Map<String, dynamic>> updateCloudConsent(bool granted) async {
    final resp =
        await dio.post('/privacy/consent', data: {'cloud_ai_consent': granted});
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> exportData({String fmt = 'markdown'}) async {
    final resp =
        await dio.get('/privacy/export', queryParameters: {'fmt': fmt});
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> deleteAccountPreview() async {
    final resp = await dio.get('/privacy/delete-preview');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> deleteAccount() async {
    final resp = await dio.delete('/privacy/account');
    return Map<String, dynamic>.from(resp.data as Map);
  }
}
