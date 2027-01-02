import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/ui/echo_math_text.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:studyecho_app/features/capture/quick_add_sheet.dart';
import 'package:studyecho_app/features/library/bank_quiz_screen.dart';
import 'package:studyecho_app/features/library/cloze_study_sheet.dart';
import 'package:studyecho_app/features/mistakes/mistakes_screen.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  int _tabIndex = 0; // 0: 错题本, 1: 题库(已保存), 2: 收件箱(待校对), 3: 知识卡
  String _keyword = '';
  String? _subjectFilter;
  String? _tagFilter;
  bool _batchMode = false;
  final Set<String> _selectedIds = {};

  void _toggleSelectId(String id) {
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
    if (_tabIndex == 0) {
      bool alsoDeleteItems = false;
      final ok = await showDialog<bool>(
        context: context,
        builder: (dCtx) => StatefulBuilder(
          builder: (dCtx, setDialogState) => AlertDialog(
            title: Text('批量移出 $count 道错题？'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('确定将选中的 $count 道错题移出错题本吗？'),
                const SizedBox(height: 10),
                InkWell(
                  onTap: () => setDialogState(
                    () => alsoDeleteItems = !alsoDeleteItems,
                  ),
                  child: Row(
                    children: [
                      Checkbox(
                        value: alsoDeleteItems,
                        onChanged: (v) =>
                            setDialogState(() => alsoDeleteItems = v ?? false),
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
                label: alsoDeleteItems ? '彻底删除 ($count)' : '移出错题本 ($count)',
                height: 36,
                onPressed: () => Navigator.of(dCtx).pop(true),
              ),
            ],
          ),
        ),
      );
      if (ok != true) return;
      final ids = _selectedIds.toList();
      await ref
          .read(studyStoreProvider.notifier)
          .batchDeleteMistakes(ids, deleteItems: alsoDeleteItems);
      if (!mounted) return;
      setState(() {
        _selectedIds.clear();
        _batchMode = false;
      });
      showEchoSnackBar(
        context,
        message: alsoDeleteItems
            ? '已彻底删除 $count 道错题及原题。'
            : '已批量移出 $count 道错题（原题仍保留在题库）。',
      );
      return;
    }

    final tabNoun = switch (_tabIndex) {
      1 => '道题目',
      2 => '条待校对素材',
      3 => '张知识卡片',
      _ => '条内容',
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text('批量删除 $count $tabNoun？'),
        content: Text('确定删除已选中的 $count $tabNoun吗？删除后将从资料库中移除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: const Text('取消'),
          ),
          EchoPrimaryButton(
            label: '确认删除 ($count)',
            height: 36,
            onPressed: () => Navigator.of(dCtx).pop(true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final ids = _selectedIds.toList();
    await ref.read(studyStoreProvider.notifier).batchDeleteItems(ids);
    if (!mounted) return;
    setState(() {
      _selectedIds.clear();
      _batchMode = false;
    });
    showEchoSnackBar(context, message: '已批量删除 $count $tabNoun。');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(studyStoreProvider);
    final pal = EchoPalette.of(context);
    final subjects = state.items
        .map((e) => e.subject)
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    // Collect available tags within the currently selected subject (or all items)
    final tagPool = <String>{};
    for (final it in state.items) {
      if (_subjectFilter != null && it.subject != _subjectFilter) continue;
      for (final t in it.tags) {
        if (t.trim().isNotEmpty) tagPool.add(t.trim());
      }
    }
    final availableTags = tagPool.toList()..sort();
    if (_tagFilter != null && !tagPool.contains(_tagFilter)) {
      _tagFilter = null;
    }

    List<StudyItemModel> filter(List<StudyItemModel> src) {
      return src.where((it) {
        if (_subjectFilter != null && it.subject != _subjectFilter) return false;
        if (_tagFilter != null && !it.tags.contains(_tagFilter)) return false;
        if (_keyword.trim().isNotEmpty) {
          final k = _keyword.trim().toLowerCase();
          final hay =
              '${it.title ?? ''} ${it.stem} ${it.personalNote ?? ''} ${it.subject ?? ''} ${it.tags.join(' ')}'
                  .toLowerCase();
          if (!hay.contains(k)) return false;
        }
        return true;
      }).toList();
    }

    final filteredMistakes = state.mistakes.where((m) {
      final it = m.item;
      if (_subjectFilter != null && it.subject != _subjectFilter) return false;
      if (_tagFilter != null && !it.tags.contains(_tagFilter)) return false;
      if (_keyword.trim().isNotEmpty) {
        final k = _keyword.trim().toLowerCase();
        final hay =
            '${it.title ?? ''} ${it.stem} ${it.personalNote ?? ''} ${it.subject ?? ''} ${it.tags.join(' ')}'
                .toLowerCase();
        if (!hay.contains(k)) return false;
      }
      return true;
    }).toList();

    final savedQuestions = filter(
      state.items
          .where(
            (it) =>
                it.itemType == 'question' && it.reviewState != 'needs_review',
          )
          .toList(),
    );
    final inbox = filter(
      state.items.where((it) => it.reviewState == 'needs_review').toList(),
    );
    final cards = filter(
      state.items.where((it) => it.itemType == 'knowledge_card').toList(),
    );

    final currentTabIds = switch (_tabIndex) {
      0 => filteredMistakes.map((m) => m.id).toList(),
      1 => savedQuestions.map((e) => e.id).toList(),
      2 => inbox.map((e) => e.id).toList(),
      3 => cards.map((e) => e.id).toList(),
      _ => const <String>[],
    };
    final validTabIdSet = currentTabIds.toSet();
    _selectedIds.removeWhere((id) => !validTabIdSet.contains(id));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('资料库', style: Theme.of(context).textTheme.headlineMedium),
                  const Spacer(),
                  if (currentTabIds.isNotEmpty)
                    EchoSecondaryButton(
                      label: _batchMode ? '退出多选' : '多选删除',
                      icon: _batchMode
                          ? Icons.close_rounded
                          : Icons.checklist_rounded,
                      height: 34,
                      onPressed: () => setState(() {
                        _batchMode = !_batchMode;
                        _selectedIds.clear();
                      }),
                    ),
                ],
              ),
              if (_batchMode && currentTabIds.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: pal.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: pal.border),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '已选 ${_selectedIds.length} / ${currentTabIds.length} 条',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: pal.ink,
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            if (_selectedIds.containsAll(validTabIdSet) &&
                                validTabIdSet.isNotEmpty) {
                              _selectedIds.removeAll(validTabIdSet);
                            } else {
                              _selectedIds.addAll(validTabIdSet);
                            }
                          });
                        },
                        child: Text(
                          _selectedIds.length >= currentTabIds.length &&
                                  currentTabIds.isNotEmpty
                              ? '取消全选'
                              : '全选当前',
                        ),
                      ),
                      const Spacer(),
                      EchoPrimaryButton(
                        label: '删除已选 (${_selectedIds.length})',
                        icon: Icons.delete_outline_rounded,
                        height: 34,
                        onPressed: _selectedIds.isEmpty
                            ? null
                            : _confirmBatchDelete,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              // Minimal search bar
              TextField(
                decoration: InputDecoration(
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: pal.inkMuted,
                  ),
                  hintText: '搜索题干、学科、知识点标签或笔记…',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 11,
                    horizontal: 14,
                  ),
                ),
                onChanged: (v) => setState(() => _keyword = v),
              ),
              const SizedBox(height: 12),
              EchoSegmentedControl<int>(
                items: [
                  (0, '错题本 (${filteredMistakes.length})'),
                  (1, '题库 (${savedQuestions.length})'),
                  (2, '收件箱 (${inbox.length})'),
                  (3, '知识卡 (${cards.length})'),
                ],
                selected: _tabIndex,
                onChanged: (i) => setState(() {
                  _tabIndex = i;
                  _batchMode = false;
                  _selectedIds.clear();
                }),
              ),
              if (subjects.isNotEmpty) ...[
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterPill(
                        label: '全部学科',
                        selected: _subjectFilter == null,
                        onTap: () => setState(() {
                          _subjectFilter = null;
                          _tagFilter = null;
                        }),
                      ),
                      for (final s in subjects)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: _FilterPill(
                            label: s,
                            selected: _subjectFilter == s,
                            onTap: () => setState(() {
                              _subjectFilter = s;
                              _tagFilter = null;
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (availableTags.isNotEmpty && _tabIndex != 0) ...[
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterPill(
                        label: '全部标签',
                        selected: _tagFilter == null,
                        subtle: true,
                        onTap: () => setState(() => _tagFilter = null),
                      ),
                      for (final t in availableTags)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: _FilterPill(
                            label: '#$t',
                            selected: _tagFilter == t,
                            subtle: true,
                            onTap: () => setState(
                              () => _tagFilter = _tagFilter == t ? null : t,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Divider(height: 1, color: pal.border),
        Expanded(
          child: IndexedStack(
            index: _tabIndex,
            children: [
              MistakesAdaptiveView(
                filteredMistakes: filteredMistakes,
                batchMode: _batchMode,
                selectedMistakeIds: _selectedIds,
                onToggleSelectMistake: _toggleSelectId,
                onLongPressMistake: (m) => setState(() {
                  _batchMode = true;
                  _selectedIds.add(m.id);
                }),
              ),
              _ItemListView(
                header: _UploadedQuestionBanksSection(
                  banks: state.questionBanks,
                  onImportBank: () => showImportQuestionBankDialog(context, ref),
                  onOpenQuiz: (b) => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => BankQuizScreen(
                        bankId: b['id'].toString(),
                        bankName: b['name']?.toString() ?? '导入题库',
                        subject: b['subject']?.toString(),
                      ),
                    ),
                  ),
                  onOpenExport: (b) => showBankExportDialog(
                    context,
                    ref,
                    bankId: b['id'].toString(),
                    bankName: b['name']?.toString() ?? '导入题库',
                  ),
                  onDeleteBank: (b) async {
                    final name = b['name']?.toString() ?? '题库';
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (dCtx) => AlertDialog(
                        title: Text('删除题库「$name」？'),
                        content: const Text('删除后该题库内题目将移除，已收录进错题本的题目不受影响。'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(dCtx).pop(false),
                            child: const Text('取消'),
                          ),
                          EchoPrimaryButton(
                            label: '删除',
                            height: 34,
                            onPressed: () => Navigator.of(dCtx).pop(true),
                          ),
                        ],
                      ),
                    );
                    if (ok != true) return;
                    final notifier = ref.read(studyStoreProvider.notifier);
                    await notifier.apiClient.deleteQuestionBank(
                      b['id'].toString(),
                    );
                    await notifier.refreshAllFromBackend();
                    if (context.mounted) {
                      showEchoSnackBar(context, message: '已删除题库「$name」。');
                    }
                  },
                ),
                items: savedQuestions,
                emptyTitle: '已保存单题为空',
                emptySubtitle: '在收件箱点击「保存校对」后的单题会归档到这里；整套 PDF/JSON 题库可直接点上方「在线刷题」。',
                batchMode: _batchMode,
                selectedIds: _selectedIds,
                onToggleSelect: _toggleSelectId,
                onLongPressItem: (it) => setState(() {
                  _batchMode = true;
                  _selectedIds.add(it.id);
                }),
                onTap: (it) => showProofingDialog(context, ref, it),
                onTapTag: (t) => setState(() => _tagFilter = t),
              ),
              _ItemListView(
                items: inbox,
                emptyTitle: '收件箱已清空',
                emptySubtitle: '新拍照/导入的待校对题目会先出现在这里，校对保存后自动归档到「题库」。',
                batchMode: _batchMode,
                selectedIds: _selectedIds,
                onToggleSelect: _toggleSelectId,
                onLongPressItem: (it) => setState(() {
                  _batchMode = true;
                  _selectedIds.add(it.id);
                }),
                onTap: (it) => showProofingDialog(context, ref, it),
                onTapTag: (t) => setState(() => _tagFilter = t),
              ),
              _ItemListView(
                items: cards,
                emptyTitle: '暂无知识卡',
                emptySubtitle: '点击「+ 快速添加」随手记录或导入手写板书生成。',
                batchMode: _batchMode,
                selectedIds: _selectedIds,
                onToggleSelect: _toggleSelectId,
                onLongPressItem: (it) => setState(() {
                  _batchMode = true;
                  _selectedIds.add(it.id);
                }),
                onTap: (it) => showProofingDialog(context, ref, it),
                onTapTag: (t) => setState(() => _tagFilter = t),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final bool subtle;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtle = false,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final bg = selected
        ? (subtle ? pal.slateFg : pal.ctaBg)
        : (subtle ? pal.surfaceMuted : pal.surface);
    final fg = selected
        ? Colors.white
        : (subtle ? pal.slateFg : pal.inkSecondary);
    return EchoPressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: EdgeInsets.symmetric(
          horizontal: subtle ? 9 : 11,
          vertical: subtle ? 4.5 : 6,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? bg
                : (subtle ? Colors.transparent : pal.border),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: subtle ? 11.5 : 12,
            fontWeight: FontWeight.w600,
            color: fg,
          ),
        ),
      ),
    );
  }
}

class _ItemListView extends ConsumerWidget {
  final Widget? header;
  final List<StudyItemModel> items;
  final String emptyTitle;
  final String emptySubtitle;
  final bool batchMode;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggleSelect;
  final ValueChanged<StudyItemModel> onLongPressItem;
  final ValueChanged<StudyItemModel> onTap;
  final ValueChanged<String>? onTapTag;

  const _ItemListView({
    this.header,
    required this.items,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.batchMode,
    required this.selectedIds,
    required this.onToggleSelect,
    required this.onLongPressItem,
    required this.onTap,
    this.onTapTag,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(studyStoreProvider);
    final playlistIds = store.playlistItemIds.toSet();
    final mistakeItemIds = store.mistakes.map((m) => m.studyItemId).toSet();
    final notifier = ref.read(studyStoreProvider.notifier);
    final pal = EchoPalette.of(context);

    if (items.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (header != null) ...[
              header!,
              const SizedBox(height: 16),
            ],
            EchoEmptyState(
              icon: Icons.inbox_outlined,
              title: emptyTitle,
              subtitle: emptySubtitle,
            ),
          ],
        ),
      );
    }

    final offset = header != null ? 1 : 0;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      itemCount: items.length + offset,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (ctx, rawIndex) {
        if (header != null && rawIndex == 0) {
          return header!;
        }
        final it = items[rawIndex - offset];
        final inPlaylist = playlistIds.contains(it.id);
        final inMistakes = mistakeItemIds.contains(it.id);
        final isSelected = selectedIds.contains(it.id);
        return GestureDetector(
          onLongPress: batchMode ? null : () => onLongPressItem(it),
          child: EchoSurface(
            borderColor: batchMode && isSelected ? pal.ink : null,
            color: batchMode && isSelected
                ? pal.slateBg.withValues(alpha: 0.45)
                : null,
            onTap: batchMode ? () => onToggleSelect(it.id) : () => onTap(it),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (batchMode) ...[
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: Checkbox(
                          value: isSelected,
                          onChanged: (_) => onToggleSelect(it.id),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (it.subject != null && it.subject!.trim().isNotEmpty) ...[
                    EchoTag(label: it.subject!, tone: EchoTagTone.slate),
                    const SizedBox(width: 6),
                  ],
                  if (it.reviewState == 'needs_review')
                    const EchoTag(label: '待校对', tone: EchoTagTone.amber)
                  else if (it.needsVisual)
                    const EchoTag(label: '含图表', tone: EchoTagTone.amber)
                  else
                    const EchoTag(label: '已归档', tone: EchoTagTone.sage),
                  const Spacer(),
                  EchoPressable(
                    onTap: () => showClozeStudySheet(ctx, ref, it),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: pal.amberBg,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_fix_high_rounded,
                            size: 13.5,
                            color: pal.amberFg,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '挖空背诵',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: pal.amberFg,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  EchoPressable(
                    onTap: () => onTap(it),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: pal.surfaceMuted,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.edit_outlined,
                            size: 13.5,
                            color: pal.inkSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '编辑',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: pal.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (it.itemType == 'question') ...[
                    const SizedBox(width: 6),
                    EchoPressable(
                      onTap: inMistakes
                          ? null
                          : () async {
                              await notifier.addItemToMistakeBook(it);
                              if (ctx.mounted) {
                                showEchoSnackBar(ctx, message: '已加入错题本。');
                              }
                            },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: inMistakes
                              ? pal.terracottaBg
                              : pal.surfaceMuted,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              inMistakes
                                  ? Icons.bookmark_added_rounded
                                  : Icons.bookmark_add_outlined,
                              size: 13.5,
                              color: inMistakes
                                  ? pal.terracottaFg
                                  : pal.inkSecondary,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              inMistakes ? '在错题本' : '加错题本',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: inMistakes
                                    ? pal.terracottaFg
                                    : pal.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 6),
                  EchoPressable(
                    onTap: () => notifier.togglePlaylistItem(it.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: inPlaylist ? pal.slateBg : pal.surfaceMuted,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            inPlaylist
                                ? Icons.headphones_rounded
                                : Icons.playlist_add_rounded,
                            size: 14,
                            color: inPlaylist ? pal.slateFg : pal.inkSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            inPlaylist ? '已在听单' : '加入听单',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color:
                                  inPlaylist ? pal.slateFg : pal.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  EchoPressable(
                    onTap: () async {
                      final ok = await showDialog<bool>(
                        context: ctx,
                        builder: (dCtx) => AlertDialog(
                          title: const Text('删除这条内容？'),
                          content: Text('确定删除「${it.title ?? '未命名条目'}」吗？'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(dCtx).pop(false),
                              child: const Text('取消'),
                            ),
                            EchoPrimaryButton(
                              label: '删除',
                              height: 34,
                              onPressed: () => Navigator.of(dCtx).pop(true),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) {
                        await notifier.deleteItem(it.id);
                        if (ctx.mounted) {
                          showEchoSnackBar(ctx, message: '已删除。');
                        }
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: pal.terracottaBg,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Icon(
                        Icons.delete_outline_rounded,
                        size: 14,
                        color: pal.terracottaFg,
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
                ),
              ),
              const SizedBox(height: 4),
              EchoMathText(
                it.stem,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  color: pal.inkSecondary,
                  height: 1.55,
                ),
              ),
              if (it.tags.isNotEmpty) ...[
                const SizedBox(height: 9),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    for (final tag in it.tags)
                      EchoPressable(
                        onTap: onTapTag == null ? null : () => onTapTag!(tag),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: pal.surfaceMuted,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '#$tag',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: pal.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        );
      },
    );
  }
}

class _UploadedQuestionBanksSection extends StatelessWidget {
  final List<Map<String, dynamic>> banks;
  final VoidCallback onImportBank;
  final ValueChanged<Map<String, dynamic>> onOpenQuiz;
  final ValueChanged<Map<String, dynamic>> onOpenExport;
  final ValueChanged<Map<String, dynamic>> onDeleteBank;

  const _UploadedQuestionBanksSection({
    required this.banks,
    required this.onImportBank,
    required this.onOpenQuiz,
    required this.onOpenExport,
    required this.onDeleteBank,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final totalQ = banks.fold<int>(
      0,
      (sum, b) => sum + ((b['question_count'] as num?)?.toInt() ?? 0),
    );
    return EchoSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.menu_book_rounded, size: 17, color: pal.ink),
                  const SizedBox(width: 7),
                  Text(
                    '上传的题库本 · 在线刷题',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: pal.ink,
                    ),
                  ),
                  if (banks.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    EchoTag(
                      label: '${banks.length} 套 · $totalQ 题',
                      tone: EchoTagTone.slate,
                    ),
                  ],
                ],
              ),
              EchoPrimaryButton(
                label: '导入 PDF / JSON 题库',
                icon: Icons.upload_file_rounded,
                height: 32,
                onPressed: onImportBank,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (banks.isEmpty)
            Text(
              '上传 PDF、JSON、Markdown 或 ZIP 题库后，自动转为结构化题库：可直接在线刷题、一键导出 JSON/Markdown，答错自动收进错题本。',
              style: TextStyle(
                fontSize: 12.5,
                color: pal.inkSecondary,
                height: 1.5,
              ),
            )
          else
            Column(
              children: [
                for (final b in banks)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: pal.canvas,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pal.border),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 180),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                b['name']?.toString() ?? '导入题库',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: pal.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if ((b['subject']?.toString() ?? '')
                                      .isNotEmpty)
                                    EchoTag(
                                      label: b['subject'].toString(),
                                      tone: EchoTagTone.slate,
                                    ),
                                  EchoTag(
                                    label: (b['source_format']?.toString() ??
                                            'json')
                                        .toUpperCase(),
                                    tone: EchoTagTone.neutral,
                                  ),
                                  EchoTag(
                                    label:
                                        '${(b['question_count'] as num?)?.toInt() ?? 0} 题',
                                    tone: EchoTagTone.sage,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            EchoPrimaryButton(
                              label: '在线刷题',
                              icon: Icons.play_arrow_rounded,
                              height: 32,
                              onPressed: () => onOpenQuiz(b),
                            ),
                            EchoSecondaryButton(
                              label: 'JSON / MD',
                              icon: Icons.code_rounded,
                              height: 32,
                              onPressed: () => onOpenExport(b),
                            ),
                            IconButton(
                              tooltip: '删除题库',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => onDeleteBank(b),
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: pal.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
