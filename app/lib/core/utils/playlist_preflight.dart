import 'package:studyecho_app/core/models/study_models.dart';

class BlockedPlaylistItem {
  final StudyItemModel item;
  final String reasonCode; // needs_review | needs_visual | missing_confirmed_answer
  final String reasonLabel;
  final String suggestedAction;

  const BlockedPlaylistItem({
    required this.item,
    required this.reasonCode,
    required this.reasonLabel,
    required this.suggestedAction,
  });
}

class PlayablePlaylistItem {
  final StudyItemModel item;
  final PlaylistMode effectiveMode;
  final int estimatedDurationMs;
  final bool hasStaleAudio;

  const PlayablePlaylistItem({
    required this.item,
    required this.effectiveMode,
    required this.estimatedDurationMs,
    required this.hasStaleAudio,
  });
}

class PlaylistPreflightReport {
  final List<PlayablePlaylistItem> playable;
  final List<BlockedPlaylistItem> blocked;
  final int totalDurationMs;

  const PlaylistPreflightReport({
    required this.playable,
    required this.blocked,
    required this.totalDurationMs,
  });

  bool get hasStaleAudio => playable.any((p) => p.hasStaleAudio);
}

/// Offline-capable playlist preflight checker & stale-audio detector (A04 & A11).
class PlaylistPreflightEngine {
  const PlaylistPreflightEngine._();

  static const _calculationSubjectKeywords = [
    '高等数学',
    '高数',
    '线性代数',
    '线代',
    '概率论',
    '数理统计',
    '数学',
    '数一',
    '数二',
    '数三',
    '微积分',
    '物理',
    '电路',
  ];

  static final _heavyMathFormulaRegex = RegExp(
    r'\\(int|oint|sum|lim|frac|dfrac|sqrt|begin\{|prod|partial|nabla|infty)',
  );

  /// Returns true when an item is suited for eyes-closed bedtime listening
  /// (e.g. politics/思政, English, 408, memorization notes/cards) rather than
  /// pen-and-paper math/formula calculation problems.
  static bool isSuitableForBedtimeListening(StudyItemModel item) {
    final subj = (item.subject ?? '').trim();
    for (final kw in _calculationSubjectKeywords) {
      if (subj.contains(kw)) return false;
    }
    if (_heavyMathFormulaRegex.hasMatch(item.stem)) return false;
    if (item.options.any((o) => _heavyMathFormulaRegex.hasMatch(o))) {
      return false;
    }
    return true;
  }

  static PlaylistPreflightReport analyze({
    required List<StudyItemModel> items,
    required PlaylistMode mode,
    required int pauseSeconds,
    Map<String, int> cachedAudioVersions = const {},
    bool includeExplanation = true,
  }) {
    final playable = <PlayablePlaylistItem>[];
    final blocked = <BlockedPlaylistItem>[];
    int totalMs = 0;

    for (final item in items) {
      if (item.reviewState == 'needs_review') {
        blocked.add(
          BlockedPlaylistItem(
            item: item,
            reasonCode: 'needs_review',
            reasonLabel: '待校对文字默认跳过',
            suggestedAction: '去校对',
          ),
        );
        continue;
      }
      final isTextKnowledgeCard =
          item.itemType == 'knowledge_card' && item.stem.trim().length >= 15;
      if (item.needsVisual &&
          !isTextKnowledgeCard &&
          (item.spokenScriptOverride == null ||
              item.spokenScriptOverride!.trim().isEmpty)) {
        blocked.add(
          BlockedPlaylistItem(
            item: item,
            reasonCode: 'needs_visual',
            reasonLabel: '需要看图（依赖图片/图表/复杂公式）',
            suggestedAction: '补充口述版',
          ),
        );
        continue;
      }
      // Pure knowledge cards (handwritten notes / recitation outlines) do not have
      // an objective answer key — play them naturally as verbatim recitation even in pauseQa mode!
      final effectiveMode = item.itemType == 'knowledge_card'
          ? PlaylistMode.verbatim
          : mode;

      if (effectiveMode == PlaylistMode.pauseQa &&
          (item.confirmedAnswer == null ||
              item.confirmedAnswer!.trim().isEmpty)) {
        blocked.add(
          BlockedPlaylistItem(
            item: item,
            reasonCode: 'missing_confirmed_answer',
            reasonLabel: '没有已确认答案，仅允许「仅听问题」或「原文朗读」模式',
            suggestedAction: '切为仅听问题',
          ),
        );
        continue;
      }

      final spoken = item.spokenScriptOverride ?? item.stem;
      int chars = spoken.length + item.options.join(' ').length;
      if (effectiveMode == PlaylistMode.pauseQa) {
        chars += (item.confirmedAnswer ?? '').length;
        if (includeExplanation) {
          chars += (item.explanation ?? '').length;
        }
      }
      final speechMs = ((chars / 4.5) * 1000).round().clamp(1500, 120000);
      final gapMs =
          effectiveMode == PlaylistMode.verbatim ? 0 : pauseSeconds * 1000;
      final itemTotal = speechMs + gapMs;
      totalMs += itemTotal;

      final cachedVer = cachedAudioVersions[item.id];
      final stale = cachedVer != null && cachedVer < item.contentVersion;

      playable.add(
        PlayablePlaylistItem(
          item: item,
          effectiveMode: effectiveMode,
          estimatedDurationMs: itemTotal,
          hasStaleAudio: stale,
        ),
      );
    }

    return PlaylistPreflightReport(
      playable: playable,
      blocked: blocked,
      totalDurationMs: totalMs,
    );
  }
}
