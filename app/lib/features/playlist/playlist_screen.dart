import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/layout/adaptive_scaffold.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/core/utils/playlist_preflight.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:studyecho_app/features/capture/item_proofing_editor.dart';
import 'package:studyecho_app/features/playlist/bedtime_audio_engine.dart';
import 'package:studyecho_app/features/voices/voice_studio_page.dart';

/// Calm Midnight-Card Bedtime Audio Player & Preflight Queue (F03 / A04 / A05 / A11).
class PlaylistScreen extends ConsumerStatefulWidget {
  const PlaylistScreen({super.key});

  @override
  ConsumerState<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends ConsumerState<PlaylistScreen> {
  bool _batchMode = false;
  final Set<String> _selectedIds = {};

  void _toggleSelect(String itemId) {
    setState(() {
      if (_selectedIds.contains(itemId)) {
        _selectedIds.remove(itemId);
      } else {
        _selectedIds.add(itemId);
      }
    });
  }

  String _formatTimer(int sec) {
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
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
                onTap: report.playable.isEmpty || audioState.isDownloading
                    ? null
                    : () async {
                        if (audioState.isPlaying) {
                          await audioCtrl.togglePause();
                        } else {
                          final playableItems =
                              report.playable.map((e) => e.item).toList();
                          final voiceSlug = store.activeVoiceId
                              .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
                          final needsSynth = store.isOnlineSession &&
                              store.activePlaylistId != null &&
                              playableItems.any((it) {
                                final c = audioState.cachedTracks[it.id];
                                return c == null ||
                                    !c.stemAudioPath.contains('_$voiceSlug.');
                              });
                          if (needsSynth) {
                            final storage = await notifier.ensureStorage();
                            await audioCtrl.downloadPlaylistAudio(
                              apiClient: notifier.apiClient,
                              storage: storage,
                              userId: store.userId ?? 'anon',
                              playlistId: store.activePlaylistId!,
                              playableItems: playableItems,
                              mode: store.playlistMode,
                              pauseSeconds: store.pauseSeconds,
                              voiceId: store.activeVoiceId,
                            );
                            for (final p in report.playable) {
                              notifier.markAudioRefreshed(
                                p.item.id,
                                p.item.contentVersion,
                              );
                            }
                          }
                          await audioCtrl.playTracks(
                            playableItems: playableItems,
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
                          voiceId: store.activeVoiceId,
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

    final allQueueIds = [
      for (final b in report.blocked) b.item.id,
      for (final p in report.playable) p.item.id,
    ];
    final validQueueSet = allQueueIds.toSet();
    _selectedIds.removeWhere((id) => !validQueueSet.contains(id));

    final queueWidgets = <Widget>[
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '播放队列',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: pal.ink,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: pal.surfaceMuted,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${report.playable.length}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: pal.inkSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (report.blocked.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  EchoTag(
                    label: '${report.blocked.length} 条暂不可播',
                    tone: EchoTagTone.amber,
                  ),
                ],
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (allQueueIds.isNotEmpty)
                  EchoSecondaryButton(
                    label: _batchMode ? '退出多选' : '多选移出',
                    icon: _batchMode
                        ? Icons.close_rounded
                        : Icons.checklist_rounded,
                    height: 30,
                    onPressed: () => setState(() {
                      _batchMode = !_batchMode;
                      _selectedIds.clear();
                    }),
                  ),
                EchoPrimaryButton(
                  label: '添加条目',
                  icon: Icons.add_rounded,
                  height: 30,
                  onPressed: () => _showAddToPlaylistDialog(context, ref),
                ),
              ],
            ),
          ],
        ),
      ),
      if (_batchMode && allQueueIds.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: pal.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.border),
            ),
            child: Row(
              children: [
                Text(
                  '已选 ${_selectedIds.length} / ${allQueueIds.length} 条',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: pal.ink,
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => setState(() {
                    if (_selectedIds.containsAll(validQueueSet) &&
                        validQueueSet.isNotEmpty) {
                      _selectedIds.clear();
                    } else {
                      _selectedIds.addAll(validQueueSet);
                    }
                  }),
                  child: Text(
                    _selectedIds.length >= allQueueIds.length ? '取消全选' : '全选',
                  ),
                ),
                const Spacer(),
                EchoPrimaryButton(
                  label: '移出听单 (${_selectedIds.length})',
                  icon: Icons.delete_outline_rounded,
                  height: 32,
                  onPressed: _selectedIds.isEmpty
                      ? null
                      : () {
                          final ids = _selectedIds.toList();
                          notifier.batchRemoveFromPlaylist(ids);
                          setState(() {
                            _selectedIds.clear();
                            _batchMode = false;
                          });
                          showEchoSnackBar(
                            context,
                            message: '已批量移出 ${ids.length} 条听单内容（原题保留）。',
                          );
                        },
                ),
              ],
            ),
          ),
        ),
      if (report.playable.isEmpty && report.blocked.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: EchoSurface(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const EchoEmptyState(
                  icon: Icons.headphones_outlined,
                  title: '睡前听单还是空的',
                  subtitle: '点下方按钮，一键导入错题本、教材溯源题或知识卡开始睡前听背。',
                ),
                const SizedBox(height: 14),
                EchoPrimaryButton(
                  label: '从错题本 / 资料库添加条目',
                  icon: Icons.playlist_add_rounded,
                  onPressed: () => _showAddToPlaylistDialog(context, ref),
                ),
              ],
            ),
          ),
        ),
      for (final b in report.blocked)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: EchoSurface(
            onTap: _batchMode ? () => _toggleSelect(b.item.id) : null,
            color: _batchMode && _selectedIds.contains(b.item.id)
                ? pal.slateBg.withValues(alpha: 0.45)
                : pal.amberBg.withValues(alpha: 0.6),
            borderColor: _batchMode && _selectedIds.contains(b.item.id)
                ? pal.ink
                : pal.amberFg.withValues(alpha: 0.2),
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                if (_batchMode) ...[
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: _selectedIds.contains(b.item.id),
                      onChanged: (_) => _toggleSelect(b.item.id),
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else ...[
                  Icon(Icons.info_outline_rounded, size: 18, color: pal.amberFg),
                  const SizedBox(width: 10),
                ],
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
                if (b.reasonCode == 'needs_review') ...[
                  EchoPrimaryButton(
                    label: '确认可播',
                    height: 32,
                    onPressed: () async {
                      final updated = b.item.copyWith(
                        reviewState: 'ready',
                        version: b.item.version + 1,
                      );
                      notifier.updateItem(updated);
                      if (store.isOnlineSession &&
                          !b.item.id.startsWith('cap-') &&
                          !b.item.id.startsWith('txt-') &&
                          !b.item.id.startsWith('split-')) {
                        try {
                          await notifier.apiClient.patchItem(
                            b.item.id,
                            {'review_state': 'ready'},
                          );
                        } catch (_) {}
                      }
                      if (context.mounted) {
                        showEchoSnackBar(
                          context,
                          message: '已确认校对，现在可以直接点击播放！',
                        );
                      }
                    },
                  ),
                  const SizedBox(width: 6),
                  EchoSecondaryButton(
                    label: '去校对',
                    height: 32,
                    onPressed: () =>
                        showItemProofingEditor(context, ref, b.item),
                  ),
                ] else if (b.reasonCode == 'needs_visual') ...[
                  EchoPrimaryButton(
                    label: '直接朗读正文',
                    height: 32,
                    onPressed: () async {
                      final updated = b.item.copyWith(
                        needsVisual: false,
                        version: b.item.version + 1,
                      );
                      notifier.updateItem(updated);
                      if (store.isOnlineSession &&
                          !b.item.id.startsWith('cap-') &&
                          !b.item.id.startsWith('txt-') &&
                          !b.item.id.startsWith('split-')) {
                        try {
                          await notifier.apiClient.patchItem(
                            b.item.id,
                            {'needs_visual': false},
                          );
                        } catch (_) {}
                      }
                      if (context.mounted) {
                        showEchoSnackBar(
                          context,
                          message: '已转为纯文字朗读，现在可以直接点击播放！',
                        );
                      }
                    },
                  ),
                  const SizedBox(width: 6),
                  EchoSecondaryButton(
                    label: '编辑',
                    height: 32,
                    onPressed: () =>
                        showItemProofingEditor(context, ref, b.item),
                  ),
                ] else
                  EchoSecondaryButton(
                    label: b.suggestedAction,
                    height: 32,
                    onPressed: () {
                      if (b.reasonCode == 'missing_confirmed_answer') {
                        notifier.setPlaylistMode(PlaylistMode.questionOnly);
                      } else {
                        showItemProofingEditor(context, ref, b.item);
                      }
                    },
                  ),
                const SizedBox(width: 2),
                IconButton(
                  tooltip: '移出听单',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => notifier.togglePlaylistItem(b.item.id),
                  icon: Icon(Icons.close_rounded, size: 17, color: pal.inkMuted),
                ),
              ],
            ),
          ),
        ),
      for (var i = 0; i < report.playable.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: EchoSurface(
            onTap: _batchMode
                ? () => _toggleSelect(report.playable[i].item.id)
                : null,
            borderColor: _batchMode &&
                    _selectedIds.contains(report.playable[i].item.id)
                ? pal.ink
                : null,
            color: _batchMode &&
                    _selectedIds.contains(report.playable[i].item.id)
                ? pal.slateBg.withValues(alpha: 0.45)
                : null,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                if (_batchMode) ...[
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: _selectedIds.contains(report.playable[i].item.id),
                      onChanged: (_) =>
                          _toggleSelect(report.playable[i].item.id),
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else ...[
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
                ],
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

Future<void> _showAddToPlaylistDialog(BuildContext context, WidgetRef ref) async {
  await showDialog<void>(
    context: context,
    builder: (_) => const _AddToPlaylistDialog(),
  );
}

class _AddToPlaylistDialog extends ConsumerStatefulWidget {
  const _AddToPlaylistDialog();

  @override
  ConsumerState<_AddToPlaylistDialog> createState() =>
      _AddToPlaylistDialogState();
}

class _AddToPlaylistDialogState extends ConsumerState<_AddToPlaylistDialog> {
  int _sourceTab = 0; // 0 = 背诵笔记/知识卡, 1 = 错题本, 2 = 教材/题库
  bool _memorySubjectsOnly = true;
  bool _autoConfirmReviewOnAdd = true;
  String? _subjectFilter;
  String _keyword = '';

  String _sourceBadge(StudyItemModel it, Set<String> mistakeIds) {
    if (it.itemType == 'knowledge_card') return '背诵笔记/知识卡';
    if (mistakeIds.contains(it.id)) return '错题本';
    final anchor = it.sourceAnchor;
    if (anchor != null && anchor['page_index'] != null) {
      final p = (anchor['page_index'] as num).toInt() + 1;
      return '教材 P.$p';
    }
    if (anchor != null && anchor['origin'] == 'bank') return '题库匹配';
    return '个人题库';
  }

  String _cleanTitle(StudyItemModel it) {
    final t = (it.title ?? '').trim();
    if (t.isNotEmpty) return t;
    return it.stem.replaceAll(RegExp(r'\s+'), ' ');
  }

  Future<void> _toggleAndMaybeConfirm(
    StudyItemModel it,
    bool currentlyInPlaylist,
  ) async {
    final notifier = ref.read(studyStoreProvider.notifier);
    final store = ref.read(studyStoreProvider);
    if (!currentlyInPlaylist &&
        _autoConfirmReviewOnAdd &&
        it.reviewState == 'needs_review') {
      final readyItem = it.copyWith(
        reviewState: 'ready',
        version: it.version + 1,
      );
      notifier.updateItem(readyItem);
      if (store.isOnlineSession &&
          !it.id.startsWith('cap-') &&
          !it.id.startsWith('txt-') &&
          !it.id.startsWith('split-')) {
        try {
          await notifier.apiClient.patchItem(it.id, {'review_state': 'ready'});
        } catch (_) {}
      }
    }
    notifier.togglePlaylistItem(it.id);
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(studyStoreProvider);
    final pal = EchoPalette.of(context);
    final inPlaylist = store.playlistItemIds.toSet();
    final mistakeIds = store.mistakes.map((m) => m.studyItemId).toSet();

    final suitableItems = store.items
        .where(PlaylistPreflightEngine.isSuitableForBedtimeListening)
        .toList();
    final hiddenMathCount = store.items.length - suitableItems.length;
    final basePool = _memorySubjectsOnly ? suitableItems : store.items;

    final notesList =
        basePool.where((it) => it.itemType == 'knowledge_card').toList();
    final mistakesList =
        basePool.where((it) => mistakeIds.contains(it.id)).toList();
    final bankList = basePool
        .where(
          (it) =>
              it.itemType != 'knowledge_card' && !mistakeIds.contains(it.id),
        )
        .toList();

    final tabPool = switch (_sourceTab) {
      0 => notesList,
      1 => mistakesList,
      _ => bankList,
    };

    final subjects = tabPool
        .map((e) => e.subject)
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (_subjectFilter != null && !subjects.contains(_subjectFilter)) {
      _subjectFilter = null;
    }

    final filtered = tabPool.where((it) {
      if (_subjectFilter != null && it.subject != _subjectFilter) return false;
      if (_keyword.trim().isNotEmpty) {
        final k = _keyword.trim().toLowerCase();
        final hay =
            '${it.title ?? ''} ${it.stem} ${it.subject ?? ''} ${it.tags.join(' ')}'
                .toLowerCase();
        if (!hay.contains(k)) return false;
      }
      return true;
    }).toList();

    return AlertDialog(
      title: Row(
        children: [
          const Expanded(
            child: Text(
              '添加到睡前听单',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          EchoPressable(
            onTap: () =>
                setState(() => _memorySubjectsOnly = !_memorySubjectsOnly),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _memorySubjectsOnly ? pal.sageBg : pal.surfaceMuted,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _memorySubjectsOnly
                      ? pal.sageFg.withValues(alpha: 0.35)
                      : pal.border,
                ),
              ),
              child: Text(
                _memorySubjectsOnly
                    ? '仅记忆类${hiddenMathCount > 0 ? '（已滤 $hiddenMathCount 题数学）' : ''}'
                    : '已显示全部（含数学）',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: _memorySubjectsOnly ? pal.sageFg : pal.inkSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '睡前听背适合思政、英语、408 及专业课背诵笔记；数学计算题默认自动隐藏。',
              style: TextStyle(fontSize: 12, color: pal.inkSecondary),
            ),
            const SizedBox(height: 10),
            EchoSegmentedControl<int>(
              compact: true,
              items: [
                (0, '背诵笔记 (${notesList.length})'),
                (1, '错题本 (${mistakesList.length})'),
                (2, '教材/题库 (${bankList.length})'),
              ],
              selected: _sourceTab,
              onChanged: (v) => setState(() {
                _sourceTab = v;
                _subjectFilter = null;
              }),
            ),
            const SizedBox(height: 10),
            TextField(
              decoration: InputDecoration(
                prefixIcon:
                    Icon(Icons.search_rounded, size: 18, color: pal.inkMuted),
                hintText: '搜索标题、考点标签或正文…',
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
              ),
              onChanged: (v) => setState(() => _keyword = v),
            ),
            if (subjects.isNotEmpty) ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _PickerSubjectChip(
                      label: '全部学科',
                      selected: _subjectFilter == null,
                      onTap: () => setState(() => _subjectFilter = null),
                    ),
                    for (final s in subjects)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: _PickerSubjectChip(
                          label: s,
                          selected: _subjectFilter == s,
                          onTap: () => setState(() => _subjectFilter = s),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => setState(
                    () => _autoConfirmReviewOnAdd = !_autoConfirmReviewOnAdd,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: Checkbox(
                          value: _autoConfirmReviewOnAdd,
                          onChanged: (v) => setState(
                            () => _autoConfirmReviewOnAdd = v ?? true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '加入时自动确认待校对条目为可播',
                        style: TextStyle(fontSize: 12, color: pal.inkSecondary),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (filtered.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      for (final it in filtered) {
                        if (!inPlaylist.contains(it.id)) {
                          await _toggleAndMaybeConfirm(it, false);
                        }
                      }
                    },
                    child: Text('全选当前 (${filtered.length})'),
                  ),
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: EchoEmptyState(
                        icon: Icons.headphones_outlined,
                        title: _sourceTab == 0
                            ? '暂无背诵笔记/知识卡'
                            : (_sourceTab == 1 ? '暂无记忆类错题' : '当前筛选下无条目'),
                        subtitle: _sourceTab == 0
                            ? '点「+ 快速添加」导入思政手写板书或录入背诵要点，最适合睡前听。'
                            : '可切换上方来源页签或放开学科筛选。',
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (ctx, i) {
                        final it = filtered[i];
                        final checked = inPlaylist.contains(it.id);
                        return EchoPressable(
                          onTap: () => _toggleAndMaybeConfirm(it, checked),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: checked
                                  ? pal.slateBg.withValues(alpha: 0.65)
                                  : pal.canvas,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: checked ? pal.slateFg : pal.border,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Checkbox(
                                  value: checked,
                                  visualDensity: VisualDensity.compact,
                                  onChanged: (_) =>
                                      _toggleAndMaybeConfirm(it, checked),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 5,
                                        runSpacing: 4,
                                        children: [
                                          if (it.subject != null &&
                                              it.subject!.trim().isNotEmpty)
                                            EchoTag(
                                              label: it.subject!,
                                              tone: EchoTagTone.slate,
                                            ),
                                          EchoTag(
                                            label: _sourceBadge(it, mistakeIds),
                                            tone: EchoTagTone.neutral,
                                          ),
                                          if (it.reviewState == 'needs_review')
                                            const EchoTag(
                                              label: '待校对',
                                              tone: EchoTagTone.amber,
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        _cleanTitle(it),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: pal.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        it.stem
                                            .replaceAll('**', '')
                                            .replaceAll(
                                              RegExp(r'(^|\n)[ \t]*[\*\-][ \t]+'),
                                              ' · ',
                                            )
                                            .replaceAll('\n', ' ')
                                            .trim(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: pal.inkSecondary,
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        EchoPrimaryButton(
          label: '完成（当前听单 ${store.playlistItemIds.length} 条）',
          height: 36,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class _PickerSubjectChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PickerSubjectChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return EchoPressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        decoration: BoxDecoration(
          color: selected ? pal.ctaBg : pal.surface,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: selected ? pal.ctaBg : pal.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: selected ? pal.ctaFg : pal.inkSecondary,
          ),
        ),
      ),
    );
  }
}
