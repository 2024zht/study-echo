import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:studyecho_app/core/layout/adaptive_scaffold.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/privacy/cloud_consent_dialog.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/core/utils/pdf_geometry.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:uuid/uuid.dart';

enum ReaderToolMode { read, highlight, lasso, freehandNote, eraser }

/// Paper-Studio PDF Reader powered by pdfrx with normalized [0..1] annotations,
/// anti-accidental-page-turn tools, dual-column /hit-test, and grounded generation (F04 / A09 / A10).
class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({super.key});

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  final PdfViewerController _pdfController = PdfViewerController();
  ReaderToolMode _mode = ReaderToolMode.read;
  String? _localPdfPath;
  bool _importing = false;
  bool _generating = false;

  final List<Rect> _normHighlights = [];
  Rect? _dragStartEndNorm;
  Offset? _dragStartPx;
  int _activePageIndex = 0;
  String? _selectedExcerpt;
  String? _selectedAnnotationId;
  int _requestedCount = 5;

  Future<void> _importPdf() async {
    setState(() => _importing = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isEmpty || files.first.path == null) return;
      final srcPath = files.first.path!;
      final bytes = await File(srcPath).readAsBytes();
      final notifier = ref.read(studyStoreProvider.notifier);
      final store = ref.read(studyStoreProvider);
      final storage = await notifier.ensureStorage();
      final uid = store.userId ?? 'demo-local-user';
      final localId = const Uuid().v4();

      final localCopy = await storage.saveLocalBytes(
        userId: uid,
        category: 'textbooks',
        filename: '$localId.pdf',
        bytes: bytes,
        isCache: false,
      );

      TextbookModel tb = TextbookModel(
        id: 'tb-$localId',
        title: files.first.name.replaceAll('.pdf', ''),
        localFilePath: localCopy.path,
      );

      if (store.isOnlineSession) {
        try {
          final remote = await notifier.apiClient.importTextbookPdf(
            localCopy.path,
            title: tb.title,
          );
          tb = TextbookModel.fromJson(remote)
              .copyWith(localFilePath: localCopy.path);
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('云端解析失败：$e（仍可本地预览）')),
            );
          }
        }
      }

      notifier.registerTextbook(tb);
      setState(() {
        _localPdfPath = localCopy.path;
        _normHighlights.clear();
        _selectedExcerpt = null;
        _selectedAnnotationId = null;
      });
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _confirmSelectionModal(int pageIndex, Rect normRect) async {
    final store = ref.read(studyStoreProvider);
    final notifier = ref.read(studyStoreProvider.notifier);
    final activeTbId = store.activeTextbookId;
    final pal = EchoPalette.of(context);

    String excerpt = '';
    bool emptyHit = true;

    if (store.isOnlineSession &&
        activeTbId != null &&
        !activeTbId.startsWith('tb-')) {
      try {
        final hit = await notifier.apiClient.hitTestTextbook(
          activeTbId,
          pageIndex: pageIndex,
          normRect: PdfGeometry.rectToList(normRect),
        );
        emptyHit = hit['empty_hit'] == true;
        excerpt = hit['extracted_text']?.toString() ?? '';
      } catch (e) {
        excerpt = '命中检测失败：$e';
      }
    } else if (normRect.left < 0.48) {
      emptyHit = false;
      excerpt = '实践是检验真理的唯一标准。任何理论都必须经由客观社会实践检验，而不是依靠多数人赞同。';
    }

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('确认圈选范围 · 第 ${pageIndex + 1} 页'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            EchoTag(
              label:
                  '归一化 (${normRect.left.toStringAsFixed(2)}, ${normRect.top.toStringAsFixed(2)}) → (${normRect.right.toStringAsFixed(2)}, ${normRect.bottom.toStringAsFixed(2)})',
            ),
            const SizedBox(height: 12),
            if (emptyHit || excerpt.isEmpty)
              const Text('未命中正文文字。请重新圈选或手动补录（系统绝不擅自改用整页）。')
            else ...[
              Text(
                '已自动过滤未选中栏及页眉页脚：',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: pal.inkSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: pal.amberBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border(
                    left: BorderSide(color: pal.amberFg, width: 3),
                  ),
                ),
                child: Text(
                  excerpt,
                  style: TextStyle(color: pal.ink, height: 1.55),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('重选'),
          ),
          if (!emptyHit && excerpt.isNotEmpty)
            EchoPrimaryButton(
              label: '保留此选段',
              height: 38,
              onPressed: () async {
                String annId = 'ann-${const Uuid().v4()}';
                if (store.isOnlineSession &&
                    activeTbId != null &&
                    !activeTbId.startsWith('tb-')) {
                  try {
                    final created = await notifier.apiClient.createAnnotation(
                      activeTbId,
                      {
                        'page_index': pageIndex,
                        'kind': _mode == ReaderToolMode.lasso
                            ? 'lasso'
                            : 'highlight',
                        'norm_rects': [PdfGeometry.rectToList(normRect)],
                        'extracted_text': excerpt,
                      },
                    );
                    annId = created['id'].toString();
                  } catch (_) {}
                }
                notifier.addAnnotation(
                  PdfAnnotationModel(
                    id: annId,
                    textbookId: activeTbId ?? 'sample',
                    pageIndex: pageIndex,
                    kind: _mode.name,
                    normRects: [PdfGeometry.rectToList(normRect)],
                    extractedText: excerpt,
                  ),
                );
                if (mounted) {
                  setState(() {
                    _normHighlights.add(normRect);
                    _activePageIndex = pageIndex;
                    _selectedExcerpt = excerpt;
                    _selectedAnnotationId = annId;
                  });
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
        ],
      ),
    );
  }

  Future<void> _runGroundedGeneration() async {
    final text = _selectedExcerpt;
    if (text == null || text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先切换「圈选」或「高亮」选中教材正文。')),
      );
      return;
    }

    final store = ref.read(studyStoreProvider);
    final notifier = ref.read(studyStoreProvider.notifier);
    final pal = EchoPalette.of(context);

    if (store.isOnlineSession &&
        store.activeTextbookId != null &&
        _selectedAnnotationId != null) {
      bool consented = store.cloudConsentGranted;
      if (!consented) {
        consented = await showCloudConsentDialog(
          context,
          scopeDescription: '仅当前选中的教材摘录（不发送整本 PDF）',
          purposeDescription: '生成可追溯原文页码与证据句的练习题',
        );
        if (consented) await notifier.setCloudConsent(true);
      }
      if (!consented) return;

      setState(() => _generating = true);
      try {
        final res = await notifier.apiClient.generateQuestions(
          store.activeTextbookId!,
          annotationIds: [_selectedAnnotationId!],
          requestedCount: _requestedCount,
        );
        final generatedItems = (res['questions'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => StudyItemModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        for (final it in generatedItems) {
          notifier.addItem(it);
        }
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('已生成 ${generatedItems.length}/$_requestedCount 道溯源题'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (res['shortfall_reason'] != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: pal.amberBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        res['shortfall_reason'].toString(),
                        style: TextStyle(color: pal.amberFg, fontSize: 13),
                      ),
                    ),
                  for (final q in generatedItems)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('• ${q.stem}'),
                    ),
                ],
              ),
            ),
            actions: [
              EchoPrimaryButton(
                label: '好的',
                height: 36,
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('出题失败：$e')),
          );
        }
      } finally {
        if (mounted) setState(() => _generating = false);
      }
      return;
    }

    final supported = text.length < 80 ? 2 : 3;
    final generated = supported < _requestedCount ? supported : _requestedCount;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('溯源出题结果'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (generated < _requestedCount)
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: pal.amberBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '选中内容只支持 $generated 道独立题目，已生成 $generated/$_requestedCount 道（不重复改写凑数）。',
                  style: TextStyle(color: pal.amberFg, fontSize: 13),
                ),
              ),
            Text('来源：第 ${_activePageIndex + 1} 页摘录',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('证据摘录：“$text”', style: const TextStyle(fontSize: 13)),
          ],
        ),
        actions: [
          EchoPrimaryButton(
            label: '知道了',
            height: 36,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteCurrentTextbook() async {
    final store = ref.read(studyStoreProvider);
    final notifier = ref.read(studyStoreProvider.notifier);
    final tbId = store.activeTextbookId;
    if (tbId == null) return;

    String impactText = '删除后可选择保留已生成的独立摘录与题目。';
    if (store.isOnlineSession && !tbId.startsWith('tb-')) {
      try {
        final impact = await notifier.apiClient.getTextbookDeleteImpact(tbId);
        impactText =
            '关联 ${impact['annotation_count']} 条标注、${impact['linked_question_count']} 道题目。请选择处理方式：';
      } catch (_) {}
    }

    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除教材确认'),
        content: Text(impactText),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('delete_all'),
            child: const Text('一并删除'),
          ),
          EchoPrimaryButton(
            label: '保留独立题目',
            height: 36,
            onPressed: () => Navigator.of(ctx).pop('keep_derived'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    if (store.isOnlineSession && !tbId.startsWith('tb-')) {
      try {
        await notifier.apiClient.deleteTextbook(
          tbId,
          keepDerived: choice == 'keep_derived',
        );
      } catch (_) {}
    }
    notifier.removeTextbookLocal(tbId);
    setState(() {
      _localPdfPath = null;
      _normHighlights.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(studyStoreProvider);
    final sizeClass = resolveWindowSizeClass(MediaQuery.sizeOf(context).width);
    final pal = EchoPalette.of(context);
    final writingMode = _mode != ReaderToolMode.read;

    final toolbar = Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      decoration: BoxDecoration(
        color: pal.canvas,
        border: Border(bottom: BorderSide(color: pal.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            EchoPrimaryButton(
              label: _importing ? '导入中' : '导入 PDF',
              icon: Icons.upload_file_rounded,
              height: 36,
              onPressed: _importing ? null : _importPdf,
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: pal.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  for (final entry in const [
                    (ReaderToolMode.read, '阅读', Icons.chrome_reader_mode_outlined),
                    (ReaderToolMode.highlight, '高亮', Icons.highlight_outlined),
                    (ReaderToolMode.lasso, '圈选', Icons.gesture_rounded),
                    (ReaderToolMode.freehandNote, '批注', Icons.edit_outlined),
                    (ReaderToolMode.eraser, '橡皮', Icons.auto_fix_normal),
                  ])
                    EchoPressable(
                      onTap: () => setState(() => _mode = entry.$1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _mode == entry.$1
                              ? pal.surface
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(7.5),
                          border: _mode == entry.$1
                              ? Border.all(color: pal.border)
                              : null,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              entry.$3,
                              size: 14.5,
                              color: _mode == entry.$1
                                  ? pal.ink
                                  : pal.inkSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              entry.$2,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _mode == entry.$1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _mode == entry.$1
                                    ? pal.ink
                                    : pal.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_normHighlights.isNotEmpty) ...[
              const SizedBox(width: 8),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '撤销上一条圈选',
                onPressed: () => setState(() => _normHighlights.removeLast()),
                icon: Icon(Icons.undo_rounded, size: 19, color: pal.inkSecondary),
              ),
            ],
            if (store.activeTextbookId != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '删除当前教材',
                onPressed: _deleteCurrentTextbook,
                icon: Icon(Icons.delete_outline, size: 19, color: pal.inkSecondary),
              ),
          ],
        ),
      ),
    );

    final Widget viewerContent;
    if (_localPdfPath != null && File(_localPdfPath!).existsSync()) {
      viewerContent = PdfViewer.file(
        _localPdfPath!,
        controller: _pdfController,
        params: PdfViewerParams(
          panEnabled: !writingMode,
          scaleEnabled: !writingMode,
          pageOverlaysBuilder: (ctx, pageRectInViewer, page) {
            final pageIdx = page.pageNumber - 1;
            final pageSize = pageRectInViewer.size;
            return [
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: !writingMode,
                  child: GestureDetector(
                    onPanStart: (d) => setState(() {
                      _dragStartPx = d.localPosition;
                      _activePageIndex = pageIdx;
                    }),
                    onPanUpdate: (d) {
                      if (_dragStartPx == null) return;
                      final rect =
                          Rect.fromPoints(_dragStartPx!, d.localPosition);
                      setState(() {
                        _dragStartEndNorm =
                            PdfGeometry.normalizeRect(rect, pageSize);
                      });
                    },
                    onPanEnd: (_) {
                      final r = _dragStartEndNorm;
                      setState(() {
                        _dragStartPx = null;
                        _dragStartEndNorm = null;
                      });
                      if (r != null && r.width > 0.03 && r.height > 0.02) {
                        _confirmSelectionModal(pageIdx, r);
                      }
                    },
                    child: CustomPaint(
                      size: pageSize,
                      painter: _NormalizedOverlayPainter(
                        highlights: pageIdx == _activePageIndex
                            ? _normHighlights
                            : const [],
                        activeRect: pageIdx == _activePageIndex
                            ? _dragStartEndNorm
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ];
          },
        ),
      );
    } else {
      viewerContent = _buildSampleDualColumnPreview(pal);
    }

    final practicePanel = Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      decoration: BoxDecoration(
        color: pal.surface,
        border: Border(top: BorderSide(color: pal.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                '选段溯源出题',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: pal.ink,
                ),
              ),
              const Spacer(),
              // Compact stepper instead of bulky slider
              Container(
                decoration: BoxDecoration(
                  color: pal.surfaceMuted,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _requestedCount > 1
                          ? () => setState(() => _requestedCount--)
                          : null,
                      icon: const Icon(Icons.remove, size: 15),
                    ),
                    Text(
                      '$_requestedCount 题',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: pal.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _requestedCount < 10
                          ? () => setState(() => _requestedCount++)
                          : null,
                      icon: const Icon(Icons.add, size: 15),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: _selectedExcerpt != null ? pal.amberBg : pal.surfaceMuted,
              borderRadius: BorderRadius.circular(8),
              border: _selectedExcerpt != null
                  ? Border(left: BorderSide(color: pal.amberFg, width: 3))
                  : null,
            ),
            child: Text(
              _selectedExcerpt ?? '点顶部「导入 PDF」打开真实教材，或切到「圈选」在样张左栏框选段落。',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: _selectedExcerpt != null ? pal.ink : pal.inkSecondary,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 10),
          EchoPrimaryButton(
            label: '生成溯源练习题',
            icon: Icons.auto_awesome_rounded,
            loading: _generating,
            fullWidth: true,
            height: 42,
            onPressed: _runGroundedGeneration,
          ),
        ],
      ),
    );

    return Column(
      children: [
        toolbar,
        Expanded(
          child: sizeClass == WindowSizeClass.expanded
              ? Row(
                  children: [
                    Expanded(flex: 65, child: viewerContent),
                    VerticalDivider(width: 1, color: pal.border),
                    Expanded(
                      flex: 35,
                      child: SingleChildScrollView(child: practicePanel),
                    ),
                  ],
                )
              : Column(
                  children: [
                    Expanded(child: viewerContent),
                    practicePanel,
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildSampleDualColumnPreview(EchoPalette pal) {
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final pageW = (constraints.maxWidth - 32).clamp(280.0, 580.0);
        final pageSize = Size(pageW, pageW * 1.32);
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: GestureDetector(
              onPanStart: _mode == ReaderToolMode.read
                  ? null
                  : (d) => setState(() => _dragStartPx = d.localPosition),
              onPanUpdate: _mode == ReaderToolMode.read
                  ? null
                  : (d) {
                      if (_dragStartPx == null) return;
                      final rect =
                          Rect.fromPoints(_dragStartPx!, d.localPosition);
                      setState(() {
                        _dragStartEndNorm =
                            PdfGeometry.normalizeRect(rect, pageSize);
                      });
                    },
              onPanEnd: _mode == ReaderToolMode.read
                  ? null
                  : (_) {
                      final r = _dragStartEndNorm;
                      setState(() {
                        _dragStartPx = null;
                        _dragStartEndNorm = null;
                      });
                      if (r != null && r.width > 0.03 && r.height > 0.02) {
                        _confirmSelectionModal(0, r);
                      }
                    },
              child: Container(
                width: pageSize.width,
                height: pageSize.height,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFEFA),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: pal.border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    const Padding(
                      padding: EdgeInsets.all(22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'CHAPTER 01 · 毛概教材双栏样张（页眉自动排除）',
                            style: TextStyle(
                              fontSize: 10,
                              letterSpacing: 0.6,
                              color: Color(0xFF9C9990),
                            ),
                          ),
                          SizedBox(height: 8),
                          Divider(height: 1, color: Color(0xFFEAE7DF)),
                          SizedBox(height: 14),
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    '一、实践与真理标准\n\n实践是检验真理的唯一标准。任何理论都必须经由客观社会实践检验，而不是依靠多数人赞同。这一原则防止教条主义并指导持续创新。',
                                    style: TextStyle(
                                      color: Color(0xFF1F1E1C),
                                      fontSize: 13.5,
                                      height: 1.7,
                                    ),
                                  ),
                                ),
                                SizedBox(width: 22),
                                Expanded(
                                  child: Text(
                                    '二、高质量发展格局\n\n（右栏未选内容不参与出题）高质量发展强调科技自立自强与生态文明协同推进，构建新发展格局。',
                                    style: TextStyle(
                                      color: Color(0xFF6B6963),
                                      fontSize: 13.5,
                                      height: 1.7,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, color: Color(0xFFEAE7DF)),
                          SizedBox(height: 8),
                          Text(
                            'P. 01 · 版权声明（页脚自动排除）',
                            style: TextStyle(fontSize: 10, color: Color(0xFF9C9990)),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                    CustomPaint(
                      size: pageSize,
                      painter: _NormalizedOverlayPainter(
                        highlights: _normHighlights,
                        activeRect: _dragStartEndNorm,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NormalizedOverlayPainter extends CustomPainter {
  final List<Rect> highlights;
  final Rect? activeRect;

  _NormalizedOverlayPainter({required this.highlights, this.activeRect});

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()
      ..color = const Color(0x45D99B26)
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = const Color(0xFFB4780C)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    for (final nr in highlights) {
      final px = PdfGeometry.denormalizeRect(nr, size);
      canvas.drawRRect(RRect.fromRectAndRadius(px, const Radius.circular(3)), fill);
      canvas.drawRRect(RRect.fromRectAndRadius(px, const Radius.circular(3)), stroke);
    }
    if (activeRect != null) {
      final px = PdfGeometry.denormalizeRect(activeRect!, size);
      canvas.drawRRect(RRect.fromRectAndRadius(px, const Radius.circular(3)), fill);
      canvas.drawRRect(RRect.fromRectAndRadius(px, const Radius.circular(3)), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _NormalizedOverlayPainter old) =>
      old.highlights.length != highlights.length || old.activeRect != activeRect;
}
