import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/network/api_client.dart';
import 'package:studyecho_app/core/storage/user_scoped_storage.dart';

/// Descriptor for a single playable item whose TTS WAV segments are cached on disk.
class AudioTrackDescriptor {
  final String studyItemId;
  final String title;
  final PlaylistMode mode;
  final int pauseSeconds;
  final String stemAudioPath;
  final String? answerAudioPath;
  final String? explanationAudioPath;

  const AudioTrackDescriptor({
    required this.studyItemId,
    required this.title,
    required this.mode,
    required this.pauseSeconds,
    required this.stemAudioPath,
    this.answerAudioPath,
    this.explanationAudioPath,
  });
}

enum AudioSegmentKind { stem, silence, answer, explanation }

class PlannedAudioSegment {
  final String studyItemId;
  final String title;
  final AudioSegmentKind kind;
  final String pathOrAsset;
  final bool isAsset;
  final int? silenceSeconds;

  const PlannedAudioSegment({
    required this.studyItemId,
    required this.title,
    required this.kind,
    required this.pathOrAsset,
    required this.isAsset,
    this.silenceSeconds,
  });

  String get phaseLabel {
    switch (kind) {
      case AudioSegmentKind.stem:
        return '朗读题干';
      case AudioSegmentKind.silence:
        return '思考停顿 ${silenceSeconds ?? 8}s';
      case AudioSegmentKind.answer:
        return '播报答案';
      case AudioSegmentKind.explanation:
        return '播报解析';
    }
  }
}

/// Pure function mapping tracks into lock-screen-safe native audio segments (testable without hardware).
/// Uses bundled silence_{3,5,8,15}s.wav assets instead of Dart timers so OS lock-screen sleep
/// NEVER breaks thinking pause accuracy (PRD F03 / A05).
List<PlannedAudioSegment> buildConcatenatedSegmentPlan(
  List<AudioTrackDescriptor> tracks,
) {
  final supportedPauses = const {3, 5, 8, 15};
  final plan = <PlannedAudioSegment>[];

  for (final t in tracks) {
    final safePause = supportedPauses.contains(t.pauseSeconds)
        ? t.pauseSeconds
        : 8;
    plan.add(
      PlannedAudioSegment(
        studyItemId: t.studyItemId,
        title: t.title,
        kind: AudioSegmentKind.stem,
        pathOrAsset: t.stemAudioPath,
        isAsset: false,
      ),
    );
    if (t.mode == PlaylistMode.verbatim) continue;

    plan.add(
      PlannedAudioSegment(
        studyItemId: t.studyItemId,
        title: t.title,
        kind: AudioSegmentKind.silence,
        pathOrAsset: 'assets/audio/silence_${safePause}s.wav',
        isAsset: true,
        silenceSeconds: safePause,
      ),
    );

    if (t.mode == PlaylistMode.pauseQa) {
      if (t.answerAudioPath != null && t.answerAudioPath!.isNotEmpty) {
        plan.add(
          PlannedAudioSegment(
            studyItemId: t.studyItemId,
            title: t.title,
            kind: AudioSegmentKind.answer,
            pathOrAsset: t.answerAudioPath!,
            isAsset: false,
          ),
        );
      }
      if (t.explanationAudioPath != null &&
          t.explanationAudioPath!.isNotEmpty) {
        plan.add(
          PlannedAudioSegment(
            studyItemId: t.studyItemId,
            title: t.title,
            kind: AudioSegmentKind.explanation,
            pathOrAsset: t.explanationAudioPath!,
            isAsset: false,
          ),
        );
      }
    }
  }
  return plan;
}

class BedtimePlaybackState {
  final bool isPlaying;
  final bool isDownloading;
  final String? currentItemId;
  final String? currentTitle;
  final String currentPhaseLabel;
  final double speed;
  final int sleepTimerRemainingSec; // 0 = inactive or end-of-playlist
  final String? statusNotice; // e.g., headphone disconnect / interruption notice
  final Map<String, AudioTrackDescriptor> cachedTracks;

  const BedtimePlaybackState({
    this.isPlaying = false,
    this.isDownloading = false,
    this.currentItemId,
    this.currentTitle,
    this.currentPhaseLabel = '未开始',
    this.speed = 1.0,
    this.sleepTimerRemainingSec = 0,
    this.statusNotice,
    this.cachedTracks = const {},
  });

  BedtimePlaybackState copyWith({
    bool? isPlaying,
    bool? isDownloading,
    String? currentItemId,
    String? currentTitle,
    String? currentPhaseLabel,
    double? speed,
    int? sleepTimerRemainingSec,
    String? statusNotice,
    bool clearNotice = false,
    Map<String, AudioTrackDescriptor>? cachedTracks,
  }) =>
      BedtimePlaybackState(
        isPlaying: isPlaying ?? this.isPlaying,
        isDownloading: isDownloading ?? this.isDownloading,
        currentItemId: currentItemId ?? this.currentItemId,
        currentTitle: currentTitle ?? this.currentTitle,
        currentPhaseLabel: currentPhaseLabel ?? this.currentPhaseLabel,
        speed: speed ?? this.speed,
        sleepTimerRemainingSec:
            sleepTimerRemainingSec ?? this.sleepTimerRemainingSec,
        statusNotice: clearNotice ? null : (statusNotice ?? this.statusNotice),
        cachedTracks: cachedTracks ?? this.cachedTracks,
      );
}

/// Real audio_service handler integrating just_audio + audio_session (becomingNoisy / interruptions).
class BedtimeAudioHandler extends BaseAudioHandler {
  final AudioPlayer player = AudioPlayer();
  List<PlannedAudioSegment> _plan = const [];
  StreamSubscription<void>? _noisySub;
  StreamSubscription<AudioInterruptionEvent>? _interruptSub;
  StreamSubscription<int?>? _indexSub;
  StreamSubscription<PlayerState>? _playerStateSub;
  void Function(String? notice)? onNotice;
  void Function(PlannedAudioSegment? segment, bool isPlaying)? onSegmentChanged;

  BedtimeAudioHandler() {
    unawaited(_configureSession());
    _indexSub = player.currentIndexStream.listen((idx) {
      if (idx != null && idx >= 0 && idx < _plan.length) {
        final seg = _plan[idx];
        mediaItem.add(
          MediaItem(
            id: '${seg.studyItemId}_${seg.kind.name}',
            title: seg.title,
            artist: '知响 · ${seg.phaseLabel}',
          ),
        );
        onSegmentChanged?.call(seg, player.playing);
      }
    });
    _playerStateSub = player.playerStateStream.listen((st) {
      playbackState.add(
        playbackState.value.copyWith(
          controls: [
            MediaControl.skipToPrevious,
            st.playing ? MediaControl.pause : MediaControl.play,
            MediaControl.skipToNext,
            MediaControl.stop,
          ],
          playing: st.playing,
          processingState: _mapProcessing(st.processingState),
        ),
      );
      if (st.processingState == ProcessingState.completed) {
        onSegmentChanged?.call(null, false);
      } else {
        final idx = player.currentIndex;
        final seg =
            (idx != null && idx >= 0 && idx < _plan.length) ? _plan[idx] : null;
        onSegmentChanged?.call(seg, st.playing);
      }
    });
  }

  AudioProcessingState _mapProcessing(ProcessingState s) {
    switch (s) {
      case ProcessingState.idle:
        return AudioProcessingState.idle;
      case ProcessingState.loading:
        return AudioProcessingState.loading;
      case ProcessingState.buffering:
        return AudioProcessingState.buffering;
      case ProcessingState.ready:
        return AudioProcessingState.ready;
      case ProcessingState.completed:
        return AudioProcessingState.completed;
    }
  }

  Future<void> _configureSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
      // Headphone unplug / Bluetooth disconnect -> immediate pause (A05)
      _noisySub = session.becomingNoisyEventStream.listen((_) {
        unawaited(pause());
        onNotice?.call('耳机已断开，已自动暂停播放');
      });
      // Incoming phone call interruption -> pause and preserve exact breakpoint (A05)
      _interruptSub = session.interruptionEventStream.listen((event) {
        if (event.begin) {
          unawaited(pause());
          onNotice?.call('检测到通话/音频打断，已暂停并保留断点');
        }
      });
    } catch (_) {
      // Headless/desktop environment may not implement full AudioSession hooks
    }
  }

  Future<void> loadAndPlayPlan(List<PlannedAudioSegment> plan) async {
    _plan = plan;
    if (plan.isEmpty) return;
    final sources = plan
        .map(
          (seg) => seg.isAsset
              ? AudioSource.asset(seg.pathOrAsset)
              : AudioSource.file(seg.pathOrAsset),
        )
        .toList();
    // just_audio 0.10.x unified gapless playlist API
    await player.setAudioSources(sources);
    await player.play();
  }

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> stop() => player.stop();

  @override
  Future<void> skipToNext() => player.seekToNext();

  @override
  Future<void> skipToPrevious() => player.seekToPrevious();

  Future<void> setPlaybackSpeed(double speed) => player.setSpeed(speed);

  Future<void> disposeHandler() async {
    await _noisySub?.cancel();
    await _interruptSub?.cancel();
    await _indexSub?.cancel();
    await _playerStateSub?.cancel();
    await player.dispose();
  }
}

/// Controller exposing synthesis/offline caching, playback controls, and silent sleep timer.
/// Strictly NEVER records attempt results or alters mastery status (PRD F03).
class BedtimeAudioController extends Notifier<BedtimePlaybackState> {
  BedtimeAudioHandler? _handler;
  Timer? _sleepTimer;

  @override
  BedtimePlaybackState build() {
    ref.onDispose(() {
      _sleepTimer?.cancel();
      unawaited(_handler?.disposeHandler());
    });
    return const BedtimePlaybackState();
  }

  Future<BedtimeAudioHandler> _ensureHandler() async {
    if (_handler != null) return _handler!;
    try {
      final h = await AudioService.init(
        builder: BedtimeAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.studyecho.audio',
          androidNotificationChannelName: '知响睡前听单',
          androidNotificationOngoing: true,
        ),
      );
      h.onNotice = (notice) {
        state = state.copyWith(statusNotice: notice, isPlaying: false);
      };
      h.onSegmentChanged = (seg, playing) {
        state = state.copyWith(
          isPlaying: playing,
          currentItemId: seg?.studyItemId ?? state.currentItemId,
          currentTitle: seg?.title ?? state.currentTitle,
          currentPhaseLabel: seg?.phaseLabel ?? (playing ? '播放中' : '已暂停'),
        );
      };
      _handler = h;
      return h;
    } catch (_) {
      // Fallback handler without OS foreground notification service (e.g. Windows desktop)
      final h = BedtimeAudioHandler();
      h.onNotice = (notice) {
        state = state.copyWith(statusNotice: notice, isPlaying: false);
      };
      h.onSegmentChanged = (seg, playing) {
        state = state.copyWith(
          isPlaying: playing,
          currentItemId: seg?.studyItemId ?? state.currentItemId,
          currentTitle: seg?.title ?? state.currentTitle,
          currentPhaseLabel: seg?.phaseLabel ?? (playing ? '播放中' : '已暂停'),
        );
      };
      _handler = h;
      return h;
    }
  }

  String _extForAudioBytes(List<int> bytes) {
    final isWav = bytes.length >= 4 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46;
    return isWav ? 'wav' : 'mp3';
  }

  /// Synthesize on backend and download audio WAV/MP3 segments into account-isolated cache dir (A12).
  Future<int> downloadPlaylistAudio({
    required ApiClient apiClient,
    required UserScopedStorage storage,
    required String userId,
    required String playlistId,
    required List<StudyItemModel> playableItems,
    required PlaylistMode mode,
    required int pauseSeconds,
    String voiceId = 'default',
  }) async {
    state = state.copyWith(
      isDownloading: true,
      statusNotice: '正在调用阿里云 CosyVoice 合成语音并缓存…',
    );
    int downloadedCount = 0;
    final voiceSlug = voiceId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    try {
      // Ensure backend playlist has exact current item IDs before synthesizing
      try {
        await apiClient.updatePlaylist(playlistId, {
          'ordered_item_ids': playableItems.map((e) => e.id).toList(),
        });
      } catch (_) {}

      await apiClient.synthesizePlaylist(
        playlistId,
        speed: state.speed,
        voiceId: voiceId,
      );
      final updatedMap = Map<String, AudioTrackDescriptor>.from(state.cachedTracks);

      for (final item in playableItems) {
        final effectiveMode = item.itemType == 'knowledge_card'
            ? PlaylistMode.verbatim
            : mode;
        final stemType = effectiveMode == PlaylistMode.verbatim
            ? 'title_body'
            : 'question_stem';
        final stemBytes =
            await apiClient.downloadAudioSegmentBytes(item.id, stemType);
        final stemExt = _extForAudioBytes(stemBytes);
        final stemFile = await storage.saveLocalBytes(
          userId: userId,
          category: 'audio',
          filename:
              '${item.id}_${stemType}_v${item.contentVersion}_${voiceSlug}_hd48k.$stemExt',
          bytes: stemBytes,
          isCache: true,
        );

        String? ansPath;
        String? explPath;
        if (effectiveMode == PlaylistMode.pauseQa &&
            item.confirmedAnswer != null) {
          try {
            final ansBytes =
                await apiClient.downloadAudioSegmentBytes(item.id, 'answer');
            final ansExt = _extForAudioBytes(ansBytes);
            final f = await storage.saveLocalBytes(
              userId: userId,
              category: 'audio',
              filename:
                  '${item.id}_answer_v${item.contentVersion}_${voiceSlug}_hd48k.$ansExt',
              bytes: ansBytes,
              isCache: true,
            );
            ansPath = f.path;
          } catch (_) {}
          if (item.explanation != null && item.explanation!.isNotEmpty) {
            try {
              final explBytes = await apiClient.downloadAudioSegmentBytes(
                  item.id, 'explanation');
              final explExt = _extForAudioBytes(explBytes);
              final f = await storage.saveLocalBytes(
                userId: userId,
                category: 'audio',
                filename:
                    '${item.id}_explanation_v${item.contentVersion}_${voiceSlug}_hd48k.$explExt',
                bytes: explBytes,
                isCache: true,
              );
              explPath = f.path;
            } catch (_) {}
          }
        }

        updatedMap[item.id] = AudioTrackDescriptor(
          studyItemId: item.id,
          title: item.title ?? item.stem,
          mode: effectiveMode,
          pauseSeconds: pauseSeconds,
          stemAudioPath: stemFile.path,
          answerAudioPath: ansPath,
          explanationAudioPath: explPath,
        );
        downloadedCount++;
      }

      state = state.copyWith(
        isDownloading: false,
        cachedTracks: updatedMap,
        statusNotice: '已合成并离线缓存 $downloadedCount 条语音，断网可播',
      );
      return downloadedCount;
    } catch (e) {
      state = state.copyWith(
        isDownloading: false,
        statusNotice: '音频合成/下载失败：$e（已缓存条目仍可离线播放）',
      );
      return downloadedCount;
    }
  }

  /// Play offline-cached tracks (or silence-gap preview if online TTS not yet downloaded).
  Future<void> playTracks({
    required List<StudyItemModel> playableItems,
    required PlaylistMode mode,
    required int pauseSeconds,
    required int sleepTimerMinutes,
  }) async {
    final tracks = <AudioTrackDescriptor>[];
    for (final it in playableItems) {
      final cached = state.cachedTracks[it.id];
      if (cached != null && File(cached.stemAudioPath).existsSync()) {
        final effectiveMode = it.itemType == 'knowledge_card'
            ? PlaylistMode.verbatim
            : mode;
        tracks.add(
          AudioTrackDescriptor(
            studyItemId: it.id,
            title: it.title ?? it.stem,
            mode: effectiveMode,
            pauseSeconds: pauseSeconds,
            stemAudioPath: cached.stemAudioPath,
            answerAudioPath: cached.answerAudioPath,
            explanationAudioPath: cached.explanationAudioPath,
          ),
        );
      }
    }

    final h = await _ensureHandler();
    startSleepTimer(sleepTimerMinutes);

    if (tracks.isEmpty) {
      // Offline silent-gap preview when no downloaded WAV exists yet
      final safePause = const {3, 5, 8, 15}.contains(pauseSeconds)
          ? pauseSeconds
          : 8;
      final previewPlan = [
        for (final it in playableItems)
          PlannedAudioSegment(
            studyItemId: it.id,
            title: it.title ?? it.stem,
            kind: AudioSegmentKind.silence,
            pathOrAsset: 'assets/audio/silence_${safePause}s.wav',
            isAsset: true,
            silenceSeconds: safePause,
          ),
      ];
      state = state.copyWith(
        statusNotice: '提示：尚未下载 TTS 语音，正在播放静音思考停顿轨道（先点「离线下载本单」获取真人语音）',
        isPlaying: true,
        currentPhaseLabel: '思考停顿 ${safePause}s',
      );
      await h.loadAndPlayPlan(previewPlan);
      return;
    }

    final plan = buildConcatenatedSegmentPlan(tracks);
    state = state.copyWith(isPlaying: true, clearNotice: true);
    await h.loadAndPlayPlan(plan);
  }

  Future<void> togglePause() async {
    final h = _handler;
    if (h == null) return;
    if (state.isPlaying) {
      await h.pause();
    } else {
      await h.play();
    }
  }

  Future<void> skipNext() async => await _handler?.skipToNext();
  Future<void> skipPrevious() async => await _handler?.skipToPrevious();

  Future<void> setSpeed(double speed) async {
    state = state.copyWith(speed: speed);
    await _handler?.setPlaybackSpeed(speed);
  }

  /// Silent sleep timer: calls stop() with NO chime and NO auto-recommended next playlist (A05).
  void startSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    if (minutes <= 0) {
      state = state.copyWith(sleepTimerRemainingSec: 0);
      return;
    }
    state = state.copyWith(sleepTimerRemainingSec: minutes * 60);
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final left = state.sleepTimerRemainingSec - 1;
      if (left <= 0) {
        timer.cancel();
        unawaited(_handler?.stop());
        state = state.copyWith(
          isPlaying: false,
          sleepTimerRemainingSec: 0,
          currentPhaseLabel: '定时已静默停止',
        );
      } else {
        state = state.copyWith(sleepTimerRemainingSec: left);
      }
    });
  }

  void clearCacheInMemory() {
    state = state.copyWith(cachedTracks: const {});
  }
}

final bedtimeAudioControllerProvider =
    NotifierProvider<BedtimeAudioController, BedtimePlaybackState>(
  BedtimeAudioController.new,
);
