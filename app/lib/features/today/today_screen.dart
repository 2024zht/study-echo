import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';

class TodayScreen extends ConsumerWidget {
  final ValueChanged<String> onOpenItemForPractice;
  final VoidCallback onOpenPlaylist;
  final ValueChanged<StudyItemModel> onOpenProofing;

  const TodayScreen({
    super.key,
    required this.onOpenItemForPractice,
    required this.onOpenPlaylist,
    required this.onOpenProofing,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(studyStoreProvider);
    final notifier = ref.read(studyStoreProvider.notifier);
    final pal = EchoPalette.of(context);

    final itemById = {for (final it in state.items) it.id: it};
    final seen = <String>{};

    final dueTomorrow = <StudyItemModel>[];
    for (final id in state.tomorrowPracticeIds) {
      final it = itemById[id];
      if (it != null && seen.add(it.id)) dueTomorrow.add(it);
    }

    final toCorrect = <MistakeEntryModel>[];
    for (final m in state.mistakes) {
      if (m.masteryStatus == MasteryStatus.toCorrect &&
          seen.add(m.studyItemId)) {
        toCorrect.add(m);
      }
    }

    final pendingReview = <StudyItemModel>[];
    for (final it in state.items) {
      if (it.reviewState == 'needs_review' && seen.add(it.id)) {
        pendingReview.add(it);
      }
    }

    final now = DateTime.now();
    final dateStr = '${now.month}月${now.day}日';

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          sliver: SliverList.list(
            children: [
              // Editorial Date + Title Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$dateStr · 今日复习清单',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: pal.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '现在先练什么',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ],
                    ),
                  ),
                  if (state.conflicts.isNotEmpty)
                    EchoTag(
                      label: '${state.conflicts.length} 个同步冲突',
                      tone: EchoTagTone.amber,
                      icon: Icons.sync_problem_rounded,
                    )
                  else
                    EchoTag(
                      label: state.isOnlineSession ? '已同步' : '本地模式',
                      tone: state.isOnlineSession
                          ? EchoTagTone.sage
                          : EchoTagTone.neutral,
                      icon: state.isOnlineSession
                          ? Icons.cloud_done_outlined
                          : Icons.offline_pin_outlined,
                    ),
                ],
              ),
              const SizedBox(height: 18),

              // 3-tile Bento Metric Strip
              Row(
                children: [
                  Expanded(
                    child: _BentoMetricTile(
                      label: '到期重练',
                      value: dueTomorrow.length,
                      tone: EchoTagTone.slate,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _BentoMetricTile(
                      label: '待订正',
                      value: toCorrect.length,
                      tone: EchoTagTone.terracotta,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _BentoMetricTile(
                      label: '待校对',
                      value: pendingReview.length,
                      tone: EchoTagTone.amber,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Cross-device continuity prompt (subtle frosted slate card, never auto-plays)
              if (state.continuityHint != null) ...[
                EchoSurface(
                  color: pal.slateBg,
                  borderColor: pal.slateFg.withValues(alpha: 0.18),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: pal.surface.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.devices_rounded,
                          size: 18,
                          color: pal.slateFg,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              state.continuityHint!,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: pal.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '点击继续，不会在两台设备自动同播',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: pal.slateFg,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '忽略',
                        onPressed: notifier.dismissContinuity,
                        icon: Icon(Icons.close, size: 17, color: pal.inkSecondary),
                      ),
                      EchoPrimaryButton(
                        label: '继续',
                        height: 34,
                        onPressed: () {
                          notifier.dismissContinuity();
                          onOpenPlaylist();
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
              ],

              // Section 1: Due Tomorrow Practice
              EchoSectionHeader(title: '到期重练（已按题去重）', count: dueTomorrow.length),
              if (dueTomorrow.isEmpty)
                const EchoEmptyState(
                  icon: Icons.check_rounded,
                  title: '今日到期重练已清空',
                  subtitle: '晚上听单中遇到没记住的题，可随时标为「明天再练」。',
                )
              else
                for (final it in dueTomorrow)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: EchoSurface(
                      onTap: () => onOpenItemForPractice(it.id),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (it.subject != null) ...[
                                EchoTag(label: it.subject!, tone: EchoTagTone.slate),
                                const SizedBox(width: 6),
                              ],
                              const EchoTag(label: '明天再练到期', tone: EchoTagTone.neutral),
                              const Spacer(),
                              GestureDetector(
                                onTap: () => notifier.toggleTomorrowPractice(it.id),
                                child: Text(
                                  '推迟',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: pal.inkMuted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            it.title ?? it.stem,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              color: pal.ink,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            it.stem,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: pal.inkSecondary,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Text(
                                '独立盲答检验是否记住',
                                style: TextStyle(fontSize: 12, color: pal.inkMuted),
                              ),
                              const Spacer(),
                              EchoPrimaryButton(
                                label: '开始重做',
                                height: 34,
                                onPressed: () => onOpenItemForPractice(it.id),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

              const SizedBox(height: 20),

              // Section 2: Unresolved Mistakes
              EchoSectionHeader(title: '待订正错题', count: toCorrect.length),
              if (toCorrect.isEmpty)
                const EchoEmptyState(
                  icon: Icons.verified_outlined,
                  title: '暂无未订正错题',
                  subtitle: '所有待订正错题均已处理或归入上方今日重练队列。',
                )
              else
                for (final m in toCorrect)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: EchoSurface(
                      onTap: () => onOpenItemForPractice(m.studyItemId),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    EchoTag(
                                      label: '错 ${m.errorCount} 次',
                                      tone: EchoTagTone.terracotta,
                                    ),
                                    if (m.item.subject != null)
                                      EchoTag(label: m.item.subject!),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  m.item.title ?? m.item.stem,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: pal.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          EchoSecondaryButton(
                            label: '去订正',
                            height: 36,
                            onPressed: () => onOpenItemForPractice(m.studyItemId),
                          ),
                        ],
                      ),
                    ),
                  ),

              const SizedBox(height: 20),

              // Section 3: Pending OCR Review
              EchoSectionHeader(title: '待校对素材', count: pendingReview.length),
              if (pendingReview.isEmpty)
                const EchoEmptyState(
                  icon: Icons.fact_check_outlined,
                  title: '收件箱已全部校对',
                  subtitle: '白天截图或分享给知响的新题会自动出现在这里。',
                )
              else
                for (final it in pendingReview)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: EchoSurface(
                      onTap: () => onOpenProofing(it),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    const EchoTag(
                                      label: '待校对',
                                      tone: EchoTagTone.amber,
                                    ),
                                    if (it.uncertainSpans.isNotEmpty)
                                      EchoTag(
                                        label:
                                            '存疑：${it.uncertainSpans.first.text}',
                                        tone: EchoTagTone.terracotta,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  it.title ?? it.stem,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: pal.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          EchoSecondaryButton(
                            label: '校对',
                            height: 36,
                            onPressed: () => onOpenProofing(it),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BentoMetricTile extends StatelessWidget {
  final String label;
  final int value;
  final EchoTagTone tone;

  const _BentoMetricTile({
    required this.label,
    required this.value,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final Color dotColor = switch (tone) {
      EchoTagTone.slate => pal.slateFg,
      EchoTagTone.terracotta => pal.terracottaFg,
      EchoTagTone.amber => pal.amberFg,
      EchoTagTone.sage => pal.sageFg,
      EchoTagTone.neutral => pal.inkSecondary,
    };
    return EchoSurface(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: pal.inkSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '$value',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.8,
              color: pal.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
