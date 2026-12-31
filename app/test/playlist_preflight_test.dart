import 'package:flutter_test/flutter_test.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/utils/playlist_preflight.dart';

void main() {
  test('A04 & A11: preflight reports blocked reasons and detects stale audio after edit', () {
    const normal = StudyItemModel(
      id: 'q-normal',
      itemType: 'question',
      stem: '实践是检验真理的唯一标准。',
      confirmedAnswer: '正确',
      reviewState: 'ready',
      contentVersion: 2,
    );
    const noAns = StudyItemModel(
      id: 'q-no-ans',
      itemType: 'question',
      stem: '没有确认答案的题',
      aiSuggestedAnswer: 'B',
      confirmedAnswer: null,
      reviewState: 'ready',
    );
    const visual = StudyItemModel(
      id: 'q-visual',
      itemType: 'question',
      stem: '看图题',
      confirmedAnswer: 'B',
      needsVisual: true,
      reviewState: 'ready',
    );
    const review = StudyItemModel(
      id: 'q-review',
      itemType: 'question',
      stem: '待校对文字',
      confirmedAnswer: 'A',
      reviewState: 'needs_review',
    );

    final report = PlaylistPreflightEngine.analyze(
      items: const [normal, noAns, visual, review],
      mode: PlaylistMode.pauseQa,
      pauseSeconds: 8,
      cachedAudioVersions: const {'q-normal': 1}, // older than contentVersion=2
    );

    expect(report.playable.length, 1);
    expect(report.blocked.length, 3);
    expect(report.hasStaleAudio, isTrue);
    expect(
      report.blocked.map((b) => b.reasonCode).toSet(),
      {'missing_confirmed_answer', 'needs_visual', 'needs_review'},
    );
  });
}
