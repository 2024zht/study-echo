import 'package:studyecho_app/core/network/api_client.dart';

/// FSRS-5 Spaced Repetition & Exam Countdown Sprint Mode endpoints on [ApiClient].
extension FsrsApi on ApiClient {
  /// Fetch FSRS dashboard (auto-enrolls active mistakes & ready knowledge cards).
  Future<Map<String, dynamic>> getFsrsDashboard() async {
    final resp = await dio.get('/fsrs/dashboard');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  /// Create or update the user's exam countdown target and sprint settings.
  Future<Map<String, dynamic>> updateFsrsGoal({
    String? examName,
    String? examTargetDate,
    bool clearTargetDate = false,
    int? dailyReviewCap,
    bool? sprintMode,
  }) async {
    final payload = <String, dynamic>{};
    if (examName != null) payload['exam_name'] = examName;
    if (clearTargetDate) {
      payload['exam_target_date'] = null;
    } else if (examTargetDate != null) {
      payload['exam_target_date'] = examTargetDate;
    }
    if (dailyReviewCap != null) payload['daily_review_cap'] = dailyReviewCap;
    if (sprintMode != null) payload['sprint_mode'] = sprintMode;

    final resp = await dio.put('/fsrs/goal', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  /// Submit an FSRS-5 review rating (1=Again, 2=Hard, 3=Good, 4=Easy).
  Future<Map<String, dynamic>> submitFsrsReview(
    String itemId,
    int rating,
  ) async {
    final resp = await dio.post(
      '/fsrs/review/$itemId',
      data: {'rating': rating},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }
}
