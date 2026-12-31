import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:studyecho_app/features/capture/quick_add_sheet.dart';
import 'package:studyecho_app/features/mistakes/mistakes_screen.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  int _tabIndex = 0; // 0: 错题本, 1: 收件箱, 2: 知识卡
  String _keyword = '';
  String? _subjectFilter;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(studyStoreProvider);
    final pal = EchoPalette.of(context);
    final subjects = state.items
        .map((e) => e.subject)
        .whereType<String>()
        .toSet()
        .toList()
      ..sort();

    List<StudyItemModel> filter(List<StudyItemModel> src) {
      return src.where((it) {
        if (_subjectFilter != null && it.subject != _subjectFilter) return false;
        if (_keyword.trim().isNotEmpty) {
          final k = _keyword.trim().toLowerCase();
          final hay = '${it.title ?? ''} ${it.stem} ${it.personalNote ?? ''}'
              .toLowerCase();
          if (!hay.contains(k)) return false;
        }
        return true;
      }).toList();
    }

    final inbox = filter(
      state.items.where((it) => it.reviewState == 'needs_review').toList(),
    );
    final cards = filter(
      state.items.where((it) => it.itemType == 'knowledge_card').toList(),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('资料库', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 14),
              // Minimal search bar
              TextField(
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded, size: 20, color: pal.inkMuted),
                  hintText: '搜索题干、知识卡、个人笔记…',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
                ),
                onChanged: (v) => setState(() => _keyword = v),
              ),
              const SizedBox(height: 12),
              EchoSegmentedControl<int>(
                items: [
                  (0, '错题本 (${state.mistakes.length})'),
                  (1, '收件箱 (${inbox.length})'),
                  (2, '知识卡 (${cards.length})'),
                ],
                selected: _tabIndex,
                onChanged: (i) => setState(() => _tabIndex = i),
              ),
              if (subjects.isNotEmpty) ...[
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _SubjectPill(
                        label: '全部学科',
                        selected: _subjectFilter == null,
                        onTap: () => setState(() => _subjectFilter = null),
                      ),
                      for (final s in subjects)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: _SubjectPill(
                            label: s,
                            selected: _subjectFilter == s,
                            onTap: () => setState(() => _subjectFilter = s),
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
              const MistakesAdaptiveView(),
              _ItemListView(
                items: inbox,
                emptyTitle: '收件箱已清空',
                emptySubtitle: '所有截图和粘贴内容都已校对完毕。',
                onTap: (it) => showProofingDialog(context, ref, it),
              ),
              _ItemListView(
                items: cards,
                emptyTitle: '暂无知识卡',
                emptySubtitle: '点击底部「+」随手记录或从教材摘录生成。',
                onTap: (it) => showProofingDialog(context, ref, it),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SubjectPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SubjectPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return EchoPressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? pal.ctaBg : pal.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? pal.ctaBg : pal.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? pal.ctaFg : pal.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _ItemListView extends ConsumerWidget {
  final List<StudyItemModel> items;
  final String emptyTitle;
  final String emptySubtitle;
  final ValueChanged<StudyItemModel> onTap;

  const _ItemListView({
    required this.items,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlistIds = ref.watch(studyStoreProvider).playlistItemIds.toSet();
    final notifier = ref.read(studyStoreProvider.notifier);
    final pal = EchoPalette.of(context);

    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Align(
          alignment: Alignment.topCenter,
          child: EchoEmptyState(
            icon: Icons.inbox_outlined,
            title: emptyTitle,
            subtitle: emptySubtitle,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (ctx, i) {
        final it = items[i];
        final inPlaylist = playlistIds.contains(it.id);
        return EchoSurface(
          onTap: () => onTap(it),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (it.subject != null) ...[
                    EchoTag(label: it.subject!, tone: EchoTagTone.slate),
                    const SizedBox(width: 6),
                  ],
                  if (it.reviewState == 'needs_review')
                    const EchoTag(label: '待校对', tone: EchoTagTone.amber)
                  else if (it.needsVisual)
                    const EchoTag(label: '含图表', tone: EchoTagTone.amber)
                  else
                    const EchoTag(label: '可使用', tone: EchoTagTone.sage),
                  const Spacer(),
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
            ],
          ),
        );
      },
    );
  }
}
