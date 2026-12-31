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

  Future<Map<String, dynamic>> retryOcr(String assetId) async {
    final resp = await dio.post('/assets/$assetId/ocr/retry');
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

  Future<Map<String, dynamic>> splitItem(
    String itemId,
    List<Map<String, dynamic>> parts,
  ) async {
    final resp = await dio.post('/items/$itemId/split', data: {'parts': parts});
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
  }) async {
    final resp = await dio.post(
      '/playlists/$playlistId/synthesize',
      queryParameters: {'speed': speed},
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
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(resp.data ?? const []);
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
    List<String> questionTypes = const ['single', 'judge', 'short_answer'],
    int requestedCount = 5,
    String difficulty = 'medium',
  }) async {
    final resp = await dio.post(
      '/textbooks/$textbookId/generate-questions',
      data: {
        'annotation_ids': annotationIds,
        'question_types': questionTypes,
        'requested_count': requestedCount,
        'difficulty': difficulty,
      },
    );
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
