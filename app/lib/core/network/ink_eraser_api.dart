import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:studyecho_app/core/network/api_client.dart';

/// Zero-token exam paper handwriting eraser endpoints on [ApiClient].
extension InkEraserApi on ApiClient {
  /// Downloads a handwriting-erased JPEG of [itemId]'s cropped question region
  /// (or the full source page when [full] is true).
  ///
  /// [mode] supports `'color_pen'` (default) and `'all_handwriting'`.
  Future<Uint8List> downloadCleanItemImage(
    String itemId, {
    bool full = false,
    String mode = 'color_pen',
  }) async {
    final resp = await dio.get<List<int>>(
      '/ink-eraser/items/$itemId/clean-image',
      queryParameters: {
        'full': full,
        'mode': mode,
      },
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(seconds: 45),
      ),
    );
    return Uint8List.fromList(resp.data ?? const []);
  }

  /// Uploads an image file and returns handwriting-erased JPEG bytes.
  Future<Uint8List> cleanUploadImage(
    String filePath, {
    String mode = 'color_pen',
  }) async {
    final form = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath),
      'mode': mode,
    });
    final resp = await dio.post<List<int>>(
      '/ink-eraser/clean-upload',
      data: form,
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(seconds: 45),
      ),
    );
    return Uint8List.fromList(resp.data ?? const []);
  }
}
