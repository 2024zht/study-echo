import 'package:flutter_test/flutter_test.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/features/playlist/bedtime_audio_engine.dart';

void main() {
  test('A05: buildConcatenatedSegmentPlan generates exact silence-gap sequences per mode',
      () {
    const pauseTrack = AudioTrackDescriptor(
      studyItemId: 'q1',
      title: '真理题',
      mode: PlaylistMode.pauseQa,
      pauseSeconds: 8,
      stemAudioPath: '/tmp/q1_stem.wav',
      answerAudioPath: '/tmp/q1_ans.wav',
      explanationAudioPath: '/tmp/q1_expl.wav',
    );
    final pausePlan = buildConcatenatedSegmentPlan([pauseTrack]);
    expect(
      pausePlan.map((s) => s.kind).toList(),
      [
        AudioSegmentKind.stem,
        AudioSegmentKind.silence,
        AudioSegmentKind.answer,
        AudioSegmentKind.explanation,
      ],
    );
    expect(pausePlan[1].isAsset, isTrue);
    expect(pausePlan[1].pathOrAsset, 'assets/audio/silence_8s.wav');

    const qOnlyTrack = AudioTrackDescriptor(
      studyItemId: 'q2',
      title: '自测题',
      mode: PlaylistMode.questionOnly,
      pauseSeconds: 5,
      stemAudioPath: '/tmp/q2_stem.wav',
      answerAudioPath: '/tmp/q2_ans.wav',
    );
    final qOnlyPlan = buildConcatenatedSegmentPlan([qOnlyTrack]);
    expect(
      qOnlyPlan.map((s) => s.kind).toList(),
      [AudioSegmentKind.stem, AudioSegmentKind.silence],
    );
    expect(qOnlyPlan[1].pathOrAsset, 'assets/audio/silence_5s.wav');

    const verbatimTrack = AudioTrackDescriptor(
      studyItemId: 'k1',
      title: '毛概重点',
      mode: PlaylistMode.verbatim,
      pauseSeconds: 8,
      stemAudioPath: '/tmp/k1_body.wav',
    );
    final verbatimPlan = buildConcatenatedSegmentPlan([verbatimTrack]);
    expect(verbatimPlan.length, 1);
    expect(verbatimPlan.first.kind, AudioSegmentKind.stem);
  });
}
