import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:studyecho_app/core/network/api_client.dart';

/// A single recognized and graded handwritten calculation step.
class ScratchpadGradeStep {
  final int stepNo;
  final String expression;
  final String status; // ok | error | hint
  final String comment;

  const ScratchpadGradeStep({
    required this.stepNo,
    required this.expression,
    required this.status,
    required this.comment,
  });

  factory ScratchpadGradeStep.fromJson(Map<String, dynamic> json) =>
      ScratchpadGradeStep(
        stepNo: (json['step_no'] as num?)?.toInt() ?? 1,
        expression: json['expression']?.toString() ?? '',
        status: json['status']?.toString() ?? 'ok',
        comment: json['comment']?.toString() ?? '',
      );
}

/// Structured AI step-by-step grading report for a handwritten scratchpad image.
class ScratchpadGradeResult {
  final bool isCorrect;
  final String verdict; // correct | partial | wrong
  final int scorePercent;
  final int? firstErrorStep;
  final String? firstErrorSummary;
  final List<ScratchpadGradeStep> steps;
  final String? mistakeReasonTag;
  final String summary;
  final String? correctedSolution;
  final bool recordedToMistake;

  const ScratchpadGradeResult({
    required this.isCorrect,
    required this.verdict,
    required this.scorePercent,
    this.firstErrorStep,
    this.firstErrorSummary,
    this.steps = const [],
    this.mistakeReasonTag,
    required this.summary,
    this.correctedSolution,
    this.recordedToMistake = false,
  });

  factory ScratchpadGradeResult.fromJson(Map<String, dynamic> json) {
    final rawSteps = (json['steps'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map(
          (e) => ScratchpadGradeStep.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList();
    return ScratchpadGradeResult(
      isCorrect: json['is_correct'] == true,
      verdict: json['verdict']?.toString() ?? 'wrong',
      scorePercent: (json['score_percent'] as num?)?.toInt() ?? 0,
      firstErrorStep: (json['first_error_step'] as num?)?.toInt(),
      firstErrorSummary: json['first_error_summary']?.toString(),
      steps: rawSteps,
      mistakeReasonTag: json['mistake_reason_tag']?.toString(),
      summary: json['summary']?.toString() ?? '',
      correctedSolution: json['corrected_solution']?.toString(),
      recordedToMistake: json['recorded_to_mistake'] == true,
    );
  }
}

/// Scratchpad handwriting step-by-step AI grading endpoints on [ApiClient].
extension ScratchpadApi on ApiClient {
  Future<ScratchpadGradeResult> gradeScratchpadImage({
    required Uint8List imageBytes,
    String filename = 'scratchpad.png',
    String? studyItemId,
    String? stem,
    String? confirmedAnswer,
    String? explanation,
    bool autoRecordReason = true,
  }) async {
    final map = <String, dynamic>{
      'image': MultipartFile.fromBytes(
        imageBytes,
        filename: filename,
        contentType: DioMediaType('image', 'png'),
      ),
      'auto_record_reason': autoRecordReason.toString(),
    };
    if (studyItemId != null && studyItemId.trim().isNotEmpty) {
      map['study_item_id'] = studyItemId.trim();
    }
    if (stem != null && stem.trim().isNotEmpty) {
      map['stem'] = stem.trim();
    }
    if (confirmedAnswer != null && confirmedAnswer.trim().isNotEmpty) {
      map['confirmed_answer'] = confirmedAnswer.trim();
    }
    if (explanation != null && explanation.trim().isNotEmpty) {
      map['explanation'] = explanation.trim();
    }

    final form = FormData.fromMap(map);
    final resp = await dio.post(
      '/scratchpad/grade',
      data: form,
      options: Options(receiveTimeout: const Duration(seconds: 90)),
    );
    return ScratchpadGradeResult.fromJson(
      Map<String, dynamic>.from(resp.data as Map),
    );
  }
}
