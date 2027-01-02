import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:studyecho_app/features/today/fsrs_sprint_panel.dart';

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
              const SizedBox(height: 16),

              // FSRS-5 Spaced Repetition & Exam Countdown Sprint Panel
              const FsrsSprintPanel(),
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

              // Section 3: Pending OCR Review (supports single & multi-select batch delete)
              _PendingReviewSection(
                items: pendingReview,
                onOpenProofing: onOpenProofing,
                onDeleteOne: (it) => notifier.deleteItem(it.id),
                onBatchDelete: (ids) => notifier.batchDeleteItems(ids),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PendingReviewSection extends StatefulWidget {
  final List<StudyItemModel> items;
  final ValueChanged<StudyItemModel> onOpenProofing;
  final Future<void> Function(StudyItemModel) onDeleteOne;
  final Future<void> Function(List<String>) onBatchDelete;

  const _PendingReviewSection({
    required this.items,
    required this.onOpenProofing,
    required this.onDeleteOne,
    required this.onBatchDelete,
  });

  @override
  State<_PendingReviewSection> createState() => _PendingReviewSectionState();
}

class _PendingReviewSectionState extends State<_PendingReviewSection> {
  bool _batchMode = false;
  final Set<String> _selectedIds = {};

  void _toggle(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _confirmBatchDelete() async {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('批量删除 $count 条待校对？'),
        content: Text('确定删除选中的 $count 条待校对素材吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          EchoPrimaryButton(
            label: '删除 ($count)',
            height: 34,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final ids = _selectedIds.toList();
    await widget.onBatchDelete(ids);
    if (!mounted) return;
    setState(() {
      _selectedIds.clear();
      _batchMode = false;
    });
    showEchoSnackBar(context, message: '已批量删除 $count 条待校对素材。');
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final items = widget.items;
    // Drop stale ids if list changed
    final validIds = items.map((e) => e.id).toSet();
    _selectedIds.removeWhere((id) => !validIds.contains(id));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: EchoSectionHeader(title: '待校对素材', count: items.length),
            ),
            if (items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: EchoSecondaryButton(
                  label: _batchMode ? '退出多选' : '多选删除',
                  icon: _batchMode
                      ? Icons.close_rounded
                      : Icons.checklist_rounded,
                  height: 30,
                  onPressed: () => setState(() {
                    _batchMode = !_batchMode;
                    _selectedIds.clear();
                  }),
                ),
              ),
          ],
        ),
        if (_batchMode && items.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: pal.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.border),
            ),
            child: Row(
              children: [
                Text(
                  '已选 ${_selectedIds.length} / ${items.length}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: pal.ink,
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => setState(() {
                    if (_selectedIds.length >= items.length) {
                      _selectedIds.clear();
                    } else {
                      _selectedIds.addAll(validIds);
                    }
                  }),
                  child: Text(
                    _selectedIds.length >= items.length ? '取消全选' : '全选',
                  ),
                ),
                const Spacer(),
                EchoPrimaryButton(
                  label: '删除已选 (${_selectedIds.length})',
                  icon: Icons.delete_outline_rounded,
                  height: 32,
                  onPressed: _selectedIds.isEmpty ? null : _confirmBatchDelete,
                ),
              ],
            ),
          ),
        ],
        if (items.isEmpty)
          const EchoEmptyState(
            icon: Icons.fact_check_outlined,
            title: '收件箱已全部校对',
            subtitle: '白天截图或分享给知响的新题会自动出现在这里。',
          )
        else
          for (final it in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GestureDetector(
                onLongPress: _batchMode
                    ? null
                    : () => setState(() {
                          _batchMode = true;
                          _selectedIds.add(it.id);
                        }),
                child: EchoSurface(
                  borderColor: _batchMode && _selectedIds.contains(it.id)
                      ? pal.ink
                      : null,
                  color: _batchMode && _selectedIds.contains(it.id)
                      ? pal.slateBg.withValues(alpha: 0.45)
                      : null,
                  onTap: _batchMode
                      ? () => _toggle(it.id)
                      : () => widget.onOpenProofing(it),
                  child: Row(
                    children: [
                      if (_batchMode) ...[
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: Checkbox(
                            value: _selectedIds.contains(it.id),
                            onChanged: (_) => _toggle(it.id),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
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
                                if (it.subject != null &&
                                    it.subject!.trim().isNotEmpty)
                                  EchoTag(
                                    label: it.subject!,
                                    tone: EchoTagTone.slate,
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
                      if (!_batchMode) ...[
                        const SizedBox(width: 12),
                        EchoSecondaryButton(
                          label: '校对',
                          height: 36,
                          onPressed: () => widget.onOpenProofing(it),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: '删除这条待校对',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 19,
                            color: pal.terracottaFg,
                          ),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('删除这条待校对？'),
                                content: Text(
                                  '确定删除「${it.title ?? '未命名素材'}」吗？',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(false),
                                    child: const Text('取消'),
                                  ),
                                  EchoPrimaryButton(
                                    label: '删除',
                                    height: 34,
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(true),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await widget.onDeleteOne(it);
                              if (context.mounted) {
                                showEchoSnackBar(
                                  context,
                                  message: '已删除该待校对条目。',
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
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
