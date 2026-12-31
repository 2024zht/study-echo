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
      if (item.needsVisual &&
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
      if (mode == PlaylistMode.pauseQa &&
          (item.confirmedAnswer == null ||
              item.confirmedAnswer!.trim().isEmpty)) {
        blocked.add(
          BlockedPlaylistItem(
            item: item,
            reasonCode: 'missing_confirmed_answer',
            reasonLabel: '没有已确认答案，仅允许「仅听问题」模式',
            suggestedAction: '切为仅听问题',
          ),
        );
        continue;
      }

      final spoken = item.spokenScriptOverride ?? item.stem;
      int chars = spoken.length + item.options.join(' ').length;
      if (mode == PlaylistMode.pauseQa) {
        chars += (item.confirmedAnswer ?? '').length;
        if (includeExplanation) {
          chars += (item.explanation ?? '').length;
        }
      }
      final speechMs = ((chars / 4.5) * 1000).round().clamp(1500, 120000);
      final gapMs = mode == PlaylistMode.verbatim ? 0 : pauseSeconds * 1000;
      final itemTotal = speechMs + gapMs;
      totalMs += itemTotal;

      final cachedVer = cachedAudioVersions[item.id];
      final stale = cachedVer != null && cachedVer < item.contentVersion;

      playable.add(
        PlayablePlaylistItem(
          item: item,
          effectiveMode: mode,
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
