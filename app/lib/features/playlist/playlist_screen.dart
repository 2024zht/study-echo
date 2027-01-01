import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/layout/adaptive_scaffold.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:studyecho_app/features/playlist/bedtime_audio_engine.dart';
import 'package:studyecho_app/features/voices/voice_studio_page.dart';

/// Calm Midnight-Card Bedtime Audio Player & Preflight Queue (F03 / A04 / A05 / A11).
class PlaylistScreen extends ConsumerWidget {
  const PlaylistScreen({super.key});

  String _formatTimer(int sec) {
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(studyStoreProvider);
    final notifier = ref.read(studyStoreProvider.notifier);
    final audioState = ref.watch(bedtimeAudioControllerProvider);
    final audioCtrl = ref.read(bedtimeAudioControllerProvider.notifier);
    final report = store.computePreflight();
    final sizeClass = resolveWindowSizeClass(MediaQuery.sizeOf(context).width);
    final pal = EchoPalette.of(context);

    final heroPlayer = Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: pal.playerCardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: pal.playerCardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      audioState.isPlaying
                          ? Icons.graphic_eq_rounded
                          : Icons.bedtime_outlined,
                      size: 13.5,
                      color: const Color(0xFFF2C97D),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      audioState.currentPhaseLabel,
                      style: const TextStyle(
                        color: Color(0xFFF2F0EA),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              EchoPressable(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const VoiceStudioPage(),
                  ),
                ),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.record_voice_over_outlined,
                        size: 13,
                        color: Color(0xFFF2C97D),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '音色：${store.activeVoiceName} ▾',
                        style: const TextStyle(
                          color: Color(0xFFF2F0EA),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                audioState.sleepTimerRemainingSec > 0
                    ? '定时 ${_formatTimer(audioState.sleepTimerRemainingSec)}'
                    : '预计 ${(report.totalDurationMs / 1000).ceil()}s',
                style: const TextStyle(
                  color: Color(0xFF9C9990),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            audioState.currentTitle ??
                (report.playable.isNotEmpty
                    ? (report.playable.first.item.title ??
                        report.playable.first.item.stem)
                    : '尚未选择可播条目'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFF7F6F2),
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '静音思考轨 ${store.pauseSeconds}s · 拔耳机自动暂停 · 听完不计作答',
            style: const TextStyle(
              color: Color(0xFF9C9990),
              fontSize: 12,
            ),
          ),
          if (audioState.statusNotice != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                audioState.statusNotice!,
                style: const TextStyle(color: Color(0xFFD6D3CB), fontSize: 12),
              ),
            ),
          ],
          const SizedBox(height: 20),
          // Calm tactile transport controls
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _DarkIconBtn(
                icon: Icons.skip_previous_rounded,
                tooltip: '上一条',
                onTap: audioCtrl.skipPrevious,
              ),
              const SizedBox(width: 20),
              EchoPressable(
                pressedScale: 0.93,
                onTap: report.playable.isEmpty
                    ? null
                    : () async {
                        if (audioState.isPlaying) {
                          await audioCtrl.togglePause();
                        } else {
                          await audioCtrl.playTracks(
                            playableItems:
                                report.playable.map((e) => e.item).toList(),
                            mode: store.playlistMode,
                            pauseSeconds: store.pauseSeconds,
                            sleepTimerMinutes: store.sleepTimerMinutes,
                          );
                        }
                      },
                child: AnimatedOpacity(
                  opacity: report.playable.isEmpty ? 0.4 : 1,
                  duration: const Duration(milliseconds: 140),
                  child: Container(
                    width: 60,
                    height: 60,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF7F6F2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      audioState.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 32,
                      color: const Color(0xFF191918),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 20),
              _DarkIconBtn(
                icon: Icons.skip_next_rounded,
                tooltip: '下一条',
                onTap: audioCtrl.skipNext,
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              EchoPressable(
                onTap: () {
                  const speeds = [0.75, 1.0, 1.25, 1.5];
                  final idx = speeds.indexOf(audioState.speed);
                  audioCtrl.setSpeed(speeds[(idx + 1) % speeds.length]);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '语速 ${audioState.speed}x',
                    style: const TextStyle(
                      color: Color(0xFFF2F0EA),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              EchoPressable(
                onTap: report.playable.isEmpty
                    ? null
                    : () => notifier
                        .toggleTomorrowPractice(report.playable.first.item.id),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.event_repeat_rounded,
                          size: 13.5, color: Color(0xFFF2F0EA)),
                      SizedBox(width: 5),
                      Text(
                        '明天再练',
                        style: TextStyle(
                          color: Color(0xFFF2F0EA),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              EchoPressable(
                onTap: audioState.isDownloading ||
                        !store.isOnlineSession ||
                        store.activePlaylistId == null ||
                        report.playable.isEmpty
                    ? null
                    : () async {
                        final storage = await notifier.ensureStorage();
                        await audioCtrl.downloadPlaylistAudio(
                          apiClient: notifier.apiClient,
                          storage: storage,
                          userId: store.userId ?? 'anon',
                          playlistId: store.activePlaylistId!,
                          playableItems:
                              report.playable.map((e) => e.item).toList(),
                          mode: store.playlistMode,
                          pauseSeconds: store.pauseSeconds,
                        );
                        for (final p in report.playable) {
                          notifier.markAudioRefreshed(
                            p.item.id,
                            p.item.contentVersion,
                          );
                        }
                      },
                child: Opacity(
                  opacity: store.isOnlineSession ? 1.0 : 0.45,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (audioState.isDownloading)
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: Color(0xFFF2F0EA),
                            ),
                          )
                        else
                          const Icon(Icons.download_rounded,
                              size: 14, color: Color(0xFFF2F0EA)),
                        const SizedBox(width: 4),
                        const Text(
                          '离线下载',
                          style: TextStyle(
                            color: Color(0xFFF2F0EA),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    final controlsCard = EchoSurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EchoSegmentedControl<PlaylistMode>(
            compact: true,
            items: const [
              (PlaylistMode.verbatim, '原文朗读'),
              (PlaylistMode.pauseQa, '停顿问答'),
              (PlaylistMode.questionOnly, '仅听问题'),
            ],
            selected: store.playlistMode,
            onChanged: notifier.setPlaylistMode,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SizedBox(
                width: 58,
                child: Text(
                  '思考停顿',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: pal.inkSecondary,
                  ),
                ),
              ),
              Expanded(
                child: EchoSegmentedControl<int>(
                  compact: true,
                  items: const [(3, '3秒'), (5, '5秒'), (8, '8秒'), (15, '15秒')],
                  selected: store.pauseSeconds,
                  onChanged: notifier.setPauseSeconds,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 58,
                child: Text(
                  '静默定时',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: pal.inkSecondary,
                  ),
                ),
              ),
              Expanded(
                child: EchoSegmentedControl<int>(
                  compact: true,
                  items: const [
                    (10, '10分'),
                    (15, '15分'),
                    (30, '30分'),
                    (0, '播完停'),
                  ],
                  selected: store.sleepTimerMinutes,
                  onChanged: (min) {
                    notifier.setSleepTimerMinutes(min);
                    if (audioState.isPlaying) audioCtrl.startSleepTimer(min);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );

    final queueWidgets = <Widget>[
      EchoSectionHeader(
        title: '播前体检与播放队列',
        count: report.playable.length,
        trailing: report.blocked.isNotEmpty
            ? EchoTag(
                label: '${report.blocked.length} 条暂不可播',
                tone: EchoTagTone.amber,
              )
            : null,
      ),
      for (final b in report.blocked)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: EchoSurface(
            color: pal.amberBg.withValues(alpha: 0.6),
            borderColor: pal.amberFg.withValues(alpha: 0.2),
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 18, color: pal.amberFg),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.item.title ?? b.item.stem,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: pal.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        b.reasonLabel,
                        style: TextStyle(fontSize: 12, color: pal.amberFg),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                EchoSecondaryButton(
                  label: b.suggestedAction,
                  height: 32,
                  onPressed: () {
                    if (b.reasonCode == 'missing_confirmed_answer') {
                      notifier.setPlaylistMode(PlaylistMode.questionOnly);
                    } else if (b.reasonCode == 'needs_visual') {
                      notifier.updateItem(
                        b.item.copyWith(
                          spokenScriptOverride: '这是一道图表选择题，请补充口述描述后再听。',
                          contentVersion: b.item.contentVersion + 1,
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      for (var i = 0; i < report.playable.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: EchoSurface(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: Text(
                    '${i + 1}'.padLeft(2, '0'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: pal.inkMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        report.playable[i].item.title ??
                            report.playable[i].item.stem,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: pal.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        report.playable[i].hasStaleAudio
                            ? '正文已修改，旧音频已过期'
                            : '约 ${(report.playable[i].estimatedDurationMs / 1000).ceil()} 秒'
                                '${audioState.cachedTracks.containsKey(report.playable[i].item.id) ? ' · 已离线缓存' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          color: report.playable[i].hasStaleAudio
                              ? pal.amberFg
                              : pal.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (report.playable[i].hasStaleAudio)
                  EchoSecondaryButton(
                    label: '更新音频',
                    height: 32,
                    onPressed: () => notifier.markAudioRefreshed(
                      report.playable[i].item.id,
                      report.playable[i].item.contentVersion,
                    ),
                  )
                else
                  IconButton(
                    tooltip: '移出听单（不删原题）',
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        notifier.togglePlaylistItem(report.playable[i].item.id),
                    icon: Icon(Icons.remove_circle_outline,
                        size: 18, color: pal.inkMuted),
                  ),
              ],
            ),
          ),
        ),
    ];

    if (sizeClass == WindowSizeClass.compact) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        children: [
          Text('睡前听单', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 14),
          heroPlayer,
          const SizedBox(height: 12),
          controlsCard,
          const SizedBox(height: 20),
          ...queueWidgets,
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 52,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('睡前听单', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 14),
                heroPlayer,
                const SizedBox(height: 12),
                controlsCard,
              ],
            ),
          ),
        ),
        VerticalDivider(width: 1, color: pal.border),
        Expanded(
          flex: 48,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: queueWidgets,
          ),
        ),
      ],
    );
  }
}

class _DarkIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _DarkIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: EchoPressable(
        pressedScale: 0.9,
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: const Color(0xFFF2F0EA), size: 22),
        ),
      ),
    );
  }
}
