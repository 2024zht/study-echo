import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/layout/adaptive_scaffold.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/network/ink_eraser_api.dart';
import 'package:studyecho_app/core/ui/echo_math_text.dart';
import 'package:studyecho_app/core/ui/echo_scratchpad.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:studyecho_app/features/capture/item_proofing_editor.dart';

/// Calm Exam-Paper Adaptive Mistake Book & Blind Redo View (F02 / F06 / A03 / A08).
/// Invariant preserved: even on Expanded wide screens, Key('explanation_locked_card')
/// stays locked until submission; Key('redo_draft_field') preserves draft across resizes.
class MistakesAdaptiveView extends ConsumerStatefulWidget {
  final String? initialItemId;
  final List<MistakeEntryModel>? filteredMistakes;
  final bool batchMode;
  final Set<String> selectedMistakeIds;
  final ValueChanged<String>? onToggleSelectMistake;
  final ValueChanged<MistakeEntryModel>? onLongPressMistake;

  const MistakesAdaptiveView({
    super.key,
    this.initialItemId,
    this.filteredMistakes,
    this.batchMode = false,
    this.selectedMistakeIds = const {},
    this.onToggleSelectMistake,
    this.onLongPressMistake,
  });

  @override
  ConsumerState<MistakesAdaptiveView> createState() =>
      _MistakesAdaptiveViewState();
}

class _MistakesAdaptiveViewState extends ConsumerState<MistakesAdaptiveView> {
  void _openScratchpad(
    BuildContext context,
    List<MistakeEntryModel> mistakes, {
    String? initialItemId,
  }) {
    openFullScreenScratchpad(
      context: context,
      availableQuestions: mistakes.map((m) => m.item).toList(),
      initialSelectedId: initialItemId,
    );
  }

  Future<void> _confirmDeleteSingleMistake(MistakeEntryModel m) async {
    bool alsoDeleteItem = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setDialogState) => AlertDialog(
          title: const Text('移出这条错题？'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('确定将「${m.item.title ?? '未命名错题'}」移出错题本吗？'),
              const SizedBox(height: 10),
              InkWell(
                onTap: () =>
                    setDialogState(() => alsoDeleteItem = !alsoDeleteItem),
                child: Row(
                  children: [
                    Checkbox(
                      value: alsoDeleteItem,
                      onChanged: (v) =>
                          setDialogState(() => alsoDeleteItem = v ?? false),
                    ),
                    const Expanded(
                      child: Text(
                        '同时从题库彻底删除原题',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(false),
              child: const Text('取消'),
            ),
            EchoPrimaryButton(
              label: alsoDeleteItem ? '彻底删除' : '移出错题本',
              height: 36,
              onPressed: () => Navigator.of(dCtx).pop(true),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await ref
        .read(studyStoreProvider.notifier)
        .batchDeleteMistakes([m.id], deleteItems: alsoDeleteItem);
    if (!mounted) return;
    showEchoSnackBar(
      context,
      message: alsoDeleteItem ? '已彻底删除该错题及原题。' : '已移出错题本（原题仍保留在题库）。',
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(studyStoreProvider);
    final session = ref.watch(practiceSessionProvider);
    final width = MediaQuery.sizeOf(context).width;
    final sizeClass = resolveWindowSizeClass(width);
    final pal = EchoPalette.of(context);
    final mistakes = widget.filteredMistakes ?? store.mistakes;

    final activeMistake = mistakes.where((m) {
          final target = widget.initialItemId ?? session.activeItemId;
          return target != null && m.studyItemId == target;
        }).firstOrNull ??
        (mistakes.isNotEmpty ? mistakes.first : null);

    if (activeMistake == null) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Align(
          alignment: Alignment.topCenter,
          child: EchoEmptyState(
            icon: Icons.verified_outlined,
            title: '错题本目前为空',
            subtitle: '做错的练习题或手动收录的错题会按题自动聚合在这里。',
          ),
        ),
      );
    }

    final redoPane = _RedoQuestionPane(
      mistake: activeMistake,
      onOpenScratchpad: () => openFullScreenScratchpad(
        context: context,
        availableQuestions: [activeMistake.item],
        initialSelectedId: activeMistake.studyItemId,
      ),
    );
    final explanationPane = _ExplanationPane(
      mistake: activeMistake,
      unlocked: session.explanationUnlocked &&
          session.activeItemId == activeMistake.studyItemId,
      session: session,
    );

    Widget content;
    if (sizeClass == WindowSizeClass.compact) {
      content = Column(
        children: [
          if (mistakes.length > 1 || widget.batchMode)
            SizedBox(
              height: 54,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                itemCount: mistakes.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  final m = mistakes[i];
                  final selected = widget.batchMode
                      ? widget.selectedMistakeIds.contains(m.id)
                      : m.studyItemId == activeMistake.studyItemId;
                  return GestureDetector(
                    onLongPress: widget.batchMode
                        ? null
                        : () => widget.onLongPressMistake?.call(m),
                    child: EchoPressable(
                      onTap: widget.batchMode
                          ? () => widget.onToggleSelectMistake?.call(m.id)
                          : () => ref
                              .read(practiceSessionProvider.notifier)
                              .selectItem(m.studyItemId),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected ? pal.ctaBg : pal.surface,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: selected ? pal.ctaBg : pal.border,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.batchMode) ...[
                              Icon(
                                selected
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded,
                                size: 16,
                                color: selected ? pal.ctaFg : pal.inkMuted,
                              ),
                              const SizedBox(width: 5),
                            ],
                            Text(
                              '${i + 1}. ${m.item.title ?? '错题'}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: selected ? pal.ctaFg : pal.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  redoPane,
                  const SizedBox(height: 16),
                  explanationPane,
                ],
              ),
            ),
          ),
        ],
      );
    } else {
      final listPane = _MistakeSidebarList(
        mistakes: mistakes,
        selectedItemId: activeMistake.studyItemId,
        batchMode: widget.batchMode,
        selectedMistakeIds: widget.selectedMistakeIds,
        onToggleSelect: widget.onToggleSelectMistake,
        onLongPress: widget.onLongPressMistake,
        onDeleteSingle: _confirmDeleteSingleMistake,
        onSelect: (m) => ref
            .read(practiceSessionProvider.notifier)
            .selectItem(m.studyItemId),
      );

      if (sizeClass == WindowSizeClass.medium) {
        content = Row(
          children: [
            Expanded(flex: 38, child: listPane),
            VerticalDivider(width: 1, color: pal.border),
            Expanded(
              flex: 62,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    redoPane,
                    const SizedBox(height: 16),
                    explanationPane,
                  ],
                ),
              ),
            ),
          ],
        );
      } else {
        content = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 26, child: listPane),
            VerticalDivider(width: 1, color: pal.border),
            Expanded(
              flex: 42,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: redoPane,
              ),
            ),
            VerticalDivider(width: 1, color: pal.border),
            Expanded(
              flex: 32,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: explanationPane,
              ),
            ),
          ],
        );
      }
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: pal.canvas,
            border: Border(bottom: BorderSide(color: pal.border)),
          ),
          child: Row(
            children: [
              Text(
                '共 ${mistakes.length} 道错题',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: pal.inkSecondary,
                ),
              ),
              const Spacer(),
              if (!widget.batchMode) ...[
                EchoSecondaryButton(
                  label: '移出本题',
                  icon: Icons.delete_outline_rounded,
                  height: 32,
                  onPressed: () => _confirmDeleteSingleMistake(activeMistake),
                ),
                const SizedBox(width: 8),
              ],
              EchoSecondaryButton(
                label: '全屏草稿纸',
                icon: Icons.draw_outlined,
                height: 32,
                onPressed: () => _openScratchpad(
                  context,
                  mistakes,
                  initialItemId: activeMistake.studyItemId,
                ),
              ),
            ],
          ),
        ),
        Expanded(child: content),
      ],
    );
  }
}

class _MistakeSidebarList extends StatelessWidget {
  final List<MistakeEntryModel> mistakes;
  final String selectedItemId;
  final bool batchMode;
  final Set<String> selectedMistakeIds;
  final ValueChanged<String>? onToggleSelect;
  final ValueChanged<MistakeEntryModel>? onLongPress;
  final ValueChanged<MistakeEntryModel>? onDeleteSingle;
  final ValueChanged<MistakeEntryModel> onSelect;

  const _MistakeSidebarList({
    required this.mistakes,
    required this.selectedItemId,
    required this.batchMode,
    required this.selectedMistakeIds,
    this.onToggleSelect,
    this.onLongPress,
    this.onDeleteSingle,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: mistakes.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (ctx, i) {
        final m = mistakes[i];
        final isBatchChecked = selectedMistakeIds.contains(m.id);
        final selected = batchMode
            ? isBatchChecked
            : m.studyItemId == selectedItemId;
        final tone = switch (m.masteryStatus) {
          MasteryStatus.toCorrect => EchoTagTone.terracotta,
          MasteryStatus.toConsolidate => EchoTagTone.amber,
          MasteryStatus.mastered => EchoTagTone.sage,
        };
        return GestureDetector(
          onLongPress: batchMode ? null : () => onLongPress?.call(m),
          child: EchoPressable(
            onTap: batchMode
                ? () => onToggleSelect?.call(m.id)
                : () => onSelect(m),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: batchMode && isBatchChecked
                    ? pal.slateBg.withValues(alpha: 0.45)
                    : (selected ? pal.surface : Colors.transparent),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: selected ? pal.ink : pal.border,
                  width: selected ? 1.3 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (batchMode) ...[
                        SizedBox(
                          width: 22,
                          height: 22,
                          child: Checkbox(
                            value: isBatchChecked,
                            onChanged: (_) => onToggleSelect?.call(m.id),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      EchoTag(
                        label: MistakeEntryModel.statusLabel(m.masteryStatus),
                        tone: tone,
                      ),
                      const Spacer(),
                      Text(
                        '错 ${m.errorCount} 次',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: pal.inkMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (!batchMode && onDeleteSingle != null) ...[
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => onDeleteSingle!(m),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(
                              Icons.delete_outline_rounded,
                              size: 15,
                              color: pal.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    m.item.title ?? m.item.stem,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: pal.ink,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RedoQuestionPane extends ConsumerStatefulWidget {
  final MistakeEntryModel mistake;
  final VoidCallback onOpenScratchpad;

  const _RedoQuestionPane({
    required this.mistake,
    required this.onOpenScratchpad,
  });

  @override
  ConsumerState<_RedoQuestionPane> createState() => _RedoQuestionPaneState();
}

class _RedoQuestionPaneState extends ConsumerState<_RedoQuestionPane> {
  late final TextEditingController _draftCtrl;
  bool _showCleanCrop = false;
  bool _loadingCleanCrop = false;
  Uint8List? _cleanCropBytes;
  String? _cleanCropError;

  @override
  void initState() {
    super.initState();
    _draftCtrl = TextEditingController(
      text: ref.read(practiceSessionProvider).draftText,
    );
  }

  @override
  void didUpdateWidget(covariant _RedoQuestionPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mistake.item.id != widget.mistake.item.id) {
      _showCleanCrop = false;
      _loadingCleanCrop = false;
      _cleanCropBytes = null;
      _cleanCropError = null;
    }
  }

  Future<void> _loadCleanCrop() async {
    final item = widget.mistake.item;
    final store = ref.read(studyStoreProvider);
    if (!store.isOnlineSession ||
        item.sourceAssetId == null ||
        item.sourceAssetId!.isEmpty ||
        item.id.startsWith('cap-') ||
        item.id.startsWith('split-')) {
      setState(() => _cleanCropError = '离线模式暂无法生成去手写原图，联网登录后可查看。');
      return;
    }

    setState(() {
      _loadingCleanCrop = true;
      _cleanCropError = null;
    });
    try {
      final api = ref.read(studyStoreProvider.notifier).apiClient;
      final bytes = await api.downloadCleanItemImage(item.id, full: false);
      if (!mounted || widget.mistake.item.id != item.id) return;
      setState(() => _cleanCropBytes = bytes);
    } catch (_) {
      if (!mounted || widget.mistake.item.id != item.id) return;
      setState(() => _cleanCropError = '去手写原题图加载失败，请稍后重试。');
    } finally {
      if (mounted) setState(() => _loadingCleanCrop = false);
    }
  }

  void _toggleCleanCrop() {
    final next = !_showCleanCrop;
    setState(() => _showCleanCrop = next);
    if (next && _cleanCropBytes == null && !_loadingCleanCrop) {
      _loadCleanCrop();
    }
  }

  @override
  void dispose() {
    _draftCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(practiceSessionProvider);
    final sessionNotifier = ref.read(practiceSessionProvider.notifier);
    final storeNotifier = ref.read(studyStoreProvider.notifier);
    final item = widget.mistake.item;
    final pal = EchoPalette.of(context);

    if (session.activeItemId != item.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        sessionNotifier.selectItem(item.id);
      });
    }

    final refAns = item.confirmedAnswer ?? item.aiSuggestedAnswer;
    final correctLetters = parseObjectiveAnswerLetters(refAns);
    final isMulti = item.questionType == 'multi' || correctLetters.length > 1;
    final isShort = item.options.isEmpty;

    return EchoSurface(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (item.subject != null)
                      EchoTag(label: item.subject!, tone: EchoTagTone.slate),
                    EchoTag(
                      label: isMulti
                          ? '多选题'
                          : (item.questionType == 'judge'
                              ? '判断题'
                              : (isShort ? '简答题' : '单选题')),
                      tone: EchoTagTone.neutral,
                    ),
                    EchoTag(
                      label: '累计错 ${widget.mistake.errorCount} 次',
                      tone: EchoTagTone.terracotta,
                    ),
                    EchoTag(
                      label: MistakeEntryModel.statusLabel(
                          widget.mistake.masteryStatus),
                      tone: widget.mistake.masteryStatus == MasteryStatus.mastered
                          ? EchoTagTone.sage
                          : EchoTagTone.amber,
                    ),
                    if (widget.mistake.suggestedMastered)
                      const EchoTag(
                        label: '连续两日独立答对 · 建议标为已掌握',
                        tone: EchoTagTone.sage,
                        icon: Icons.auto_awesome,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (item.sourceAssetId != null || item.localImagePath != null) ...[
                EchoSecondaryButton(
                  label: '原题图',
                  icon: Icons.crop_free_rounded,
                  height: 32,
                  onPressed: () => showSourceImageLightbox(context, ref, item),
                ),
                const SizedBox(width: 6),
              ],
              EchoSecondaryButton(
                label: '编辑',
                icon: Icons.edit_outlined,
                height: 32,
                onPressed: () => showItemProofingEditor(context, ref, item),
              ),
              const SizedBox(width: 6),
              EchoSecondaryButton(
                label: '草稿纸',
                icon: Icons.draw_outlined,
                height: 32,
                onPressed: widget.onOpenScratchpad,
              ),
            ],
          ),
          const SizedBox(height: 16),
          EchoMathText(
            item.stem,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: pal.ink,
              height: 1.65,
            ),
          ),
          if (isMulti) ...[
            const SizedBox(height: 6),
            Text(
              '本题为多项选择题，可勾选多个选项后提交。',
              style: TextStyle(fontSize: 12, color: pal.inkMuted),
            ),
          ],
          if (item.sourceAssetId != null && item.sourceAssetId!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: pal.surfaceMuted.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: pal.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EchoPressable(
                    onTap: _toggleCleanCrop,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_fix_high_rounded,
                            size: 15,
                            color: pal.sageFg,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              '查看去手写干净原题',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: pal.ink,
                              ),
                            ),
                          ),
                          Text(
                            _showCleanCrop ? '收起' : '防红笔剧透',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: pal.inkMuted,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            _showCleanCrop
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 18,
                            color: pal.inkSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showCleanCrop) ...[
                    Divider(height: 1, color: pal.border),
                    Container(
                      color: pal.canvas,
                      constraints: const BoxConstraints(
                        minHeight: 80,
                        maxHeight: 220,
                      ),
                      child: _loadingCleanCrop
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(18),
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              ),
                            )
                          : _cleanCropBytes != null
                              ? Stack(
                                  children: [
                                    InteractiveViewer(
                                      minScale: 1,
                                      maxScale: 4,
                                      child: Image.memory(
                                        _cleanCropBytes!,
                                        width: double.infinity,
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                    Positioned(
                                      top: 6,
                                      right: 6,
                                      child: EchoPressable(
                                        onTap: () => showSourceImageLightbox(
                                          context,
                                          ref,
                                          item,
                                          initialClean: true,
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black
                                                .withValues(alpha: 0.62),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.zoom_in_rounded,
                                                size: 13,
                                                color: Colors.white,
                                              ),
                                              SizedBox(width: 3),
                                              Text(
                                                '放大',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 16,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          _cleanCropError ?? '暂无去手写原题预览',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: pal.inkMuted,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      TextButton(
                                        onPressed: _loadCleanCrop,
                                        child: const Text(
                                          '重试',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (item.options.isNotEmpty)
            for (final opt in item.options) ...[
              _OptionTile(
                text: opt,
                isMulti: isMulti,
                selected: session.selectedOptions.contains(opt) ||
                    session.selectedOption == opt,
                submitted: session.submitted,
                isCorrectOption: session.submitted &&
                    correctLetters.containsAll(parseObjectiveAnswerLetters(opt)) &&
                    parseObjectiveAnswerLetters(opt).isNotEmpty,
                disabled: session.submitted,
                onTap: () =>
                    sessionNotifier.toggleOption(opt, isMulti: isMulti),
              ),
              const SizedBox(height: 10),
            ],
          const SizedBox(height: 6),
          TextField(
            key: const Key('redo_draft_field'),
            controller: _draftCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: '解题思路草稿',
              hintText: '写下你的判断依据（横竖屏旋转/分屏后自动保留）',
            ),
            onChanged: sessionNotifier.updateDraft,
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: EchoPrimaryButton(
                  label: session.submitted ? '已提交' : '提交作答',
                  fullWidth: true,
                  onPressed:
                      ((!isShort && !session.hasSelection) || session.submitted)
                          ? null
                          : () {
                              sessionNotifier.submitObjective(item);
                              final after = ref.read(practiceSessionProvider);
                              if (after.lastIsCorrect != null) {
                                final today = DateTime.now()
                                    .toIso8601String()
                                    .substring(0, 10);
                                storeNotifier.recordAttemptResult(
                                  item: item,
                                  isCorrect: after.lastIsCorrect!,
                                  dateStr: today,
                                  userAnswer: after.submittedLetters,
                                );
                              }
                            },
                ),
              ),
              const SizedBox(width: 10),
              EchoSecondaryButton(
                label: '跳过',
                height: 46,
                onPressed: () {
                  storeNotifier.recordAttemptResult(
                    item: item,
                    isCorrect: false,
                    dateStr: DateTime.now().toIso8601String().substring(0, 10),
                    isSkipped: true,
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已跳过（跳过不计入错误次数）')),
                  );
                },
              ),
            ],
          ),
          if (session.submitted) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: EchoPressable(
                onTap: () {
                  _draftCtrl.clear();
                  sessionNotifier.resetForRedo(item.id);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                  child: Text(
                    '再盲答一次 ↻',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: pal.inkSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  final String text;
  final bool isMulti;
  final bool selected;
  final bool submitted;
  final bool isCorrectOption;
  final bool disabled;
  final VoidCallback onTap;

  const _OptionTile({
    required this.text,
    required this.isMulti,
    required this.selected,
    required this.submitted,
    required this.isCorrectOption,
    required this.disabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final letter = text.isNotEmpty ? text[0] : '•';

    Color bg = selected ? pal.surfaceMuted : pal.canvas;
    Color border = selected ? pal.ink : pal.border;
    if (submitted) {
      if (isCorrectOption) {
        bg = pal.sageBg;
        border = pal.sageFg;
      } else if (selected && !isCorrectOption) {
        bg = pal.terracottaBg;
        border = pal.terracottaFg;
      }
    }

    return EchoPressable(
      onTap: disabled ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: border,
            width: (selected || (submitted && isCorrectOption)) ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: submitted && isCorrectOption
                    ? pal.sageFg
                    : (submitted && selected && !isCorrectOption
                        ? pal.terracottaFg
                        : (selected ? pal.ctaBg : pal.surface)),
                borderRadius: isMulti
                    ? BorderRadius.circular(7)
                    : BorderRadius.circular(13),
                border: Border.all(
                  color: selected || (submitted && isCorrectOption)
                      ? Colors.transparent
                      : pal.border,
                ),
              ),
              child: Text(
                letter,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: (selected || (submitted && isCorrectOption))
                      ? Colors.white
                      : pal.inkSecondary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: EchoMathText(
                text,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: pal.ink,
                ),
              ),
            ),
            if (submitted && isCorrectOption)
              Icon(Icons.check_circle_rounded, size: 18, color: pal.sageFg)
            else if (submitted && selected && !isCorrectOption)
              Icon(Icons.cancel_rounded, size: 18, color: pal.terracottaFg),
          ],
        ),
      ),
    );
  }
}

class _ExplanationPane extends ConsumerWidget {
  static const _presetReasons = [
    '概念混淆',
    '审题失误',
    '记忆偏差',
    '多选漏选',
    '粗心大意',
  ];

  final MistakeEntryModel mistake;
  final bool unlocked;
  final PracticeSessionState session;

  const _ExplanationPane({
    required this.mistake,
    required this.unlocked,
    required this.session,
  });

  Future<void> _addCustomReason(BuildContext context, WidgetRef ref) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const _CustomReasonDialog(),
    );
    if (text == null || text.isEmpty) return;
    ref.read(studyStoreProvider.notifier).updateMistakeReasons(
      mistake.id,
      [...mistake.mistakeReasons, text],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(studyStoreProvider.notifier);
    final pal = EchoPalette.of(context);
    final item = mistake.item;

    if (!unlocked) {
      return EchoSurface(
        key: const Key('explanation_locked_card'),
        color: pal.surfaceMuted.withValues(alpha: 0.65),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: pal.border),
              ),
              child: Icon(Icons.lock_outline_rounded,
                  size: 20, color: pal.inkSecondary),
            ),
            const SizedBox(height: 12),
            Text(
              '解析与历史答案已隐藏',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: pal.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '独立提交作答后立即解锁参考答案、错因对比与解析，宽屏下同样严格防泄题。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: pal.inkSecondary,
                height: 1.5,
              ),
            ),
          ],
        ),
      );
    }

    final ok = session.lastIsCorrect == true;
    final refAns = item.confirmedAnswer ?? item.aiSuggestedAnswer ?? '待补';
    final feedbackLine = session.gradingFeedback ??
        (ok ? '回答正确 · 参考答案：$refAns' : '回答有误 · 参考答案：$refAns');

    return EchoSurface(
      key: const Key('explanation_unlocked_card'),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: ok ? pal.sageBg : pal.terracottaBg,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  ok ? Icons.check_circle_outline : Icons.highlight_off_rounded,
                  size: 18,
                  color: ok ? pal.sageFg : pal.terracottaFg,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        feedbackLine,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: ok ? pal.sageFg : pal.terracottaFg,
                          height: 1.4,
                        ),
                      ),
                      if (session.usedAiReference &&
                          item.confirmedAnswer == null) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const EchoTag(
                              label: 'AI 参考答案',
                              tone: EchoTagTone.amber,
                            ),
                            const SizedBox(width: 8),
                            EchoPressable(
                              onTap: () {
                                final ans = item.aiSuggestedAnswer;
                                if (ans == null || ans.isEmpty) return;
                                notifier.updateItem(
                                  item.copyWith(
                                    confirmedAnswer: ans,
                                    version: item.version + 1,
                                  ),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('已确认为标准答案。'),
                                  ),
                                );
                              },
                              child: Text(
                                '确认为标准答案 ✓',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: pal.ink,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '错误原因与解析',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: pal.inkMuted,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 6),
          EchoMathText(
            (item.explanation != null && item.explanation!.trim().isNotEmpty)
                ? item.explanation!
                : '正确答案是 $refAns。建议对照教材原句重点辨析干扰项差异。',
            style: TextStyle(fontSize: 14.5, color: pal.ink, height: 1.65),
          ),
          const SizedBox(height: 14),
          Text(
            '标记本题错因（点击即可保存）',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: pal.inkMuted,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final reason in {
                ..._presetReasons,
                ...mistake.mistakeReasons,
              })
                EchoPressable(
                  onTap: () {
                    final next = [...mistake.mistakeReasons];
                    if (next.contains(reason)) {
                      next.remove(reason);
                    } else {
                      next.add(reason);
                    }
                    notifier.updateMistakeReasons(mistake.id, next);
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: mistake.mistakeReasons.contains(reason)
                          ? pal.terracottaBg
                          : pal.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: mistake.mistakeReasons.contains(reason)
                            ? pal.terracottaFg
                            : pal.border,
                      ),
                    ),
                    child: Text(
                      reason,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: mistake.mistakeReasons.contains(reason)
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: mistake.mistakeReasons.contains(reason)
                            ? pal.terracottaFg
                            : pal.inkSecondary,
                      ),
                    ),
                  ),
                ),
              EchoPressable(
                onTap: () => _addCustomReason(context, ref),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: pal.border),
                  ),
                  child: Text(
                    '+ 自定义错因',
                    style: TextStyle(fontSize: 12, color: pal.inkSecondary),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(color: pal.border),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              EchoPrimaryButton(
                label: '完成订正 → 待巩固',
                height: 38,
                onPressed: () => notifier.updateMistakeStatus(
                  mistake.id,
                  MasteryStatus.toConsolidate,
                ),
              ),
              EchoSecondaryButton(
                label: '标为已掌握',
                height: 38,
                onPressed: () => notifier.updateMistakeStatus(
                  mistake.id,
                  MasteryStatus.mastered,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CustomReasonDialog extends StatefulWidget {
  const _CustomReasonDialog();

  @override
  State<_CustomReasonDialog> createState() => _CustomReasonDialogState();
}

class _CustomReasonDialogState extends State<_CustomReasonDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加自定义错因'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: '错因关键词',
          hintText: '例如：时间节点记混、否定词看漏',
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        EchoPrimaryButton(
          label: '保存',
          height: 36,
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
        ),
      ],
    );
  }
}
