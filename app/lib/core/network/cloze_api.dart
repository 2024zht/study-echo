import 'package:studyecho_app/core/network/api_client.dart';

/// REST extension on [ApiClient] for Text Cloze Deletion & Image Occlusion.
extension ClozeApi on ApiClient {
  Future<Map<String, dynamic>> getCloze(String itemId) async {
    final resp = await dio.get('/cloze/$itemId');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> autoGenerateCloze(String itemId) async {
    final resp = await dio.post('/cloze/$itemId/auto-generate');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> saveCloze(
    String itemId, {
    String? clozeText,
    List<Map<String, dynamic>>? occlusionRects,
  }) async {
    final data = <String, dynamic>{};
    if (clozeText != null) {
      data['cloze_text'] = clozeText;
    }
    if (occlusionRects != null) {
      data['occlusion_rects'] = occlusionRects;
    }
    final resp = await dio.put('/cloze/$itemId', data: data);
    return Map<String, dynamic>.from(resp.data as Map);
  }
}
