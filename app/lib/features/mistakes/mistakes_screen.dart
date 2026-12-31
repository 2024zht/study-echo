import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/layout/adaptive_scaffold.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';

/// Calm Exam-Paper Adaptive Mistake Book & Blind Redo View (F02 / F06 / A03 / A08).
/// Invariant preserved: even on Expanded wide screens, Key('explanation_locked_card')
/// stays locked until submission; Key('redo_draft_field') preserves draft across resizes.
class MistakesAdaptiveView extends ConsumerWidget {
  final String? initialItemId;

  const MistakesAdaptiveView({super.key, this.initialItemId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(studyStoreProvider);
    final session = ref.watch(practiceSessionProvider);
    final width = MediaQuery.sizeOf(context).width;
    final sizeClass = resolveWindowSizeClass(width);
    final pal = EchoPalette.of(context);

    final activeMistake = store.mistakes.where((m) {
      final target = initialItemId ?? session.activeItemId;
      return target != null && m.studyItemId == target;
    }).firstOrNull ??
        (store.mistakes.isNotEmpty ? store.mistakes.first : null);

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

    final redoPane = _RedoQuestionPane(mistake: activeMistake);
    final explanationPane = _ExplanationPane(
      mistake: activeMistake,
      unlocked: session.explanationUnlocked &&
          session.activeItemId == activeMistake.studyItemId,
      lastIsCorrect: session.lastIsCorrect,
    );

    // Compact (<600): Horizontal sleek question selector strip + full exam card
    if (sizeClass == WindowSizeClass.compact) {
      return Column(
        children: [
          if (store.mistakes.length > 1)
            SizedBox(
              height: 54,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                itemCount: store.mistakes.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  final m = store.mistakes[i];
                  final selected = m.studyItemId == activeMistake.studyItemId;
                  return EchoPressable(
                    onTap: () => ref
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
                      child: Text(
                        '${i + 1}. ${m.item.title ?? '错题'}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: selected ? pal.ctaFg : pal.ink,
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
    }

    final listPane = _MistakeSidebarList(
      mistakes: store.mistakes,
      selectedItemId: activeMistake.studyItemId,
      onSelect: (m) =>
          ref.read(practiceSessionProvider.notifier).selectItem(m.studyItemId),
    );

    if (sizeClass == WindowSizeClass.medium) {
      return Row(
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
    }

    // Expanded (>=840): 3-pane (List | Question Redo | Locked Explanation)
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 28, child: listPane),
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
          flex: 30,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: explanationPane,
          ),
        ),
      ],
    );
  }
}

class _MistakeSidebarList extends StatelessWidget {
  final List<MistakeEntryModel> mistakes;
  final String? selectedItemId;
  final ValueChanged<MistakeEntryModel> onSelect;

  const _MistakeSidebarList({
    required this.mistakes,
    required this.selectedItemId,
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
        final selected = m.studyItemId == selectedItemId;
        return EchoSurface(
          onTap: () => onSelect(m),
          color: selected ? pal.surface : pal.canvas,
          borderColor: selected ? pal.ink : pal.border,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  EchoTag(
                    label: '错 ${m.errorCount} 次',
                    tone: EchoTagTone.terracotta,
                  ),
                  const SizedBox(width: 6),
                  EchoTag(
                    label: MistakeEntryModel.statusLabel(m.masteryStatus),
                    tone: m.masteryStatus == MasteryStatus.mastered
                        ? EchoTagTone.sage
                        : EchoTagTone.amber,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                m.item.title ?? m.item.stem,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: pal.ink,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RedoQuestionPane extends ConsumerStatefulWidget {
  final MistakeEntryModel mistake;

  const _RedoQuestionPane({required this.mistake});

  @override
  ConsumerState<_RedoQuestionPane> createState() => _RedoQuestionPaneState();
}

class _RedoQuestionPaneState extends ConsumerState<_RedoQuestionPane> {
  late final TextEditingController _draftCtrl;

  @override
  void initState() {
    super.initState();
    _draftCtrl = TextEditingController(
      text: ref.read(practiceSessionProvider).draftText,
    );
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

    return EchoSurface(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (item.subject != null)
                EchoTag(label: item.subject!, tone: EchoTagTone.slate),
              EchoTag(
                label: '累计错 ${widget.mistake.errorCount} 次',
                tone: EchoTagTone.terracotta,
              ),
              EchoTag(
                label: MistakeEntryModel.statusLabel(widget.mistake.masteryStatus),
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
          const SizedBox(height: 16),
          Text(
            item.stem,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: pal.ink,
              height: 1.65,
            ),
          ),
          const SizedBox(height: 18),
          if (item.options.isNotEmpty)
            for (final opt in item.options) ...[
              _OptionTile(
                text: opt,
                selected: session.selectedOption == opt,
                disabled: session.submitted,
                onTap: () => sessionNotifier.chooseOption(opt),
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
                  onPressed: session.selectedOption == null || session.submitted
                      ? null
                      : () {
                          sessionNotifier.submitObjective(item);
                          final after = ref.read(practiceSessionProvider);
                          final today =
                              DateTime.now().toIso8601String().substring(0, 10);
                          storeNotifier.recordAttemptResult(
                            item: item,
                            isCorrect: after.lastIsCorrect ?? false,
                            dateStr: today,
                          );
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
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;

  const _OptionTile({
    required this.text,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final letter = text.isNotEmpty ? text[0] : '•';
    return EchoPressable(
      onTap: disabled ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: selected ? pal.surfaceMuted : pal.canvas,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? pal.ink : pal.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? pal.ctaBg : pal.surface,
                shape: BoxShape.circle,
                border: Border.all(color: selected ? pal.ctaBg : pal.border),
              ),
              child: Text(
                letter,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? pal.ctaFg : pal.inkSecondary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: pal.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExplanationPane extends ConsumerWidget {
  final MistakeEntryModel mistake;
  final bool unlocked;
  final bool? lastIsCorrect;

  const _ExplanationPane({
    required this.mistake,
    required this.unlocked,
    this.lastIsCorrect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(studyStoreProvider.notifier);
    final pal = EchoPalette.of(context);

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
              child: Icon(Icons.lock_outline_rounded, size: 20, color: pal.inkSecondary),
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
              '独立提交作答后立即解锁参考答案与解析，宽屏下同样严格防泄题。',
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

    final ok = lastIsCorrect == true;
    return EchoSurface(
      key: const Key('explanation_unlocked_card'),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: ok ? pal.sageBg : pal.terracottaBg,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                Icon(
                  ok ? Icons.check_circle_outline : Icons.highlight_off_rounded,
                  size: 18,
                  color: ok ? pal.sageFg : pal.terracottaFg,
                ),
                const SizedBox(width: 8),
                Text(
                  ok
                      ? '回答正确 · 参考答案：${mistake.item.confirmedAnswer ?? '待补'}'
                      : '再巩固一次 · 参考答案：${mistake.item.confirmedAnswer ?? '待补'}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: ok ? pal.sageFg : pal.terracottaFg,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '题目解析',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: pal.inkMuted,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            mistake.item.explanation ?? '暂无解析',
            style: TextStyle(fontSize: 14.5, color: pal.ink, height: 1.6),
          ),
          if (mistake.mistakeReasons.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              children: [
                for (final r in mistake.mistakeReasons)
                  EchoTag(label: '错因：$r', tone: EchoTagTone.neutral),
              ],
            ),
          ],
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
