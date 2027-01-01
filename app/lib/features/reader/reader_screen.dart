import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:studyecho_app/core/layout/adaptive_scaffold.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/privacy/cloud_consent_dialog.dart';
import 'package:studyecho_app/core/ui/echo_scratchpad.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/core/utils/pdf_geometry.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:uuid/uuid.dart';

enum ReaderToolMode { read, highlight, lasso, freehandNote, eraser }

/// Per-page annotation stored in normalized [0..1] page coordinates so marks
/// never drift across zoom, rotation, or phone/tablet devices (F04 / A09).
class _PageOverlayMark {
  final String id;
  final int pageIndex;
  final ReaderToolMode kind; // highlight | lasso | freehandNote
  final Rect normBounds;
  final List<Rect> matchedRects; // Exact character-line highlight boxes from backend hit-test
  final List<Offset> normPoints; // Used by lasso polygon & freehand ink stroke
  final String? extractedText;
  final String? noteText;

  const _PageOverlayMark({
    required this.id,
    required this.pageIndex,
    required this.kind,
    required this.normBounds,
    this.matchedRects = const [],
    this.normPoints = const [],
    this.extractedText,
    this.noteText,
  });

  bool get isExcerptForQuiz =>
      kind != ReaderToolMode.freehandNote &&
      extractedText != null &&
      extractedText!.trim().isNotEmpty;

  bool hitTest(Offset normPt) {
    for (final r in matchedRects) {
      if (r.inflate(0.015).contains(normPt)) return true;
    }
    final padded = normBounds.inflate(0.025);
    return padded.contains(normPt);
  }
}

/// Interactive per-question quiz state for generated/matched textbook practice.
class _QuizQuestionState {
  final Set<String> selectedOptions;
  final String shortDraft;
  final bool submitted;
  final bool? isCorrect;
  final String? feedback;

  const _QuizQuestionState({
    this.selectedOptions = const {},
    this.shortDraft = '',
    this.submitted = false,
    this.isCorrect,
    this.feedback,
  });

  _QuizQuestionState copyWith({
    Set<String>? selectedOptions,
    String? shortDraft,
    bool? submitted,
    bool? isCorrect,
    String? feedback,
  }) =>
      _QuizQuestionState(
        selectedOptions: selectedOptions ?? this.selectedOptions,
        shortDraft: shortDraft ?? this.shortDraft,
        submitted: submitted ?? this.submitted,
        isCorrect: isCorrect ?? this.isCorrect,
        feedback: feedback ?? this.feedback,
      );
}

/// Paper-Studio PDF Reader powered by pdfrx with:
/// 1) Direct page jump (`‹ 第 X / N 页 ›` + jump dialog),
/// 2) Distinct tools: Read / Sentence Highlight / Freehand Lasso / Ink+Note (not for quiz) / Tap Eraser,
/// 3) Side-by-side interactive grounded Practice Panel (answer, grade, view answer/explanation, jump back to source page).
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
  bool _downloading = false;
  double? _downloadProgress;
  bool _generating = false;

  int _currentPageNumber = 1; // 1-based display page
  int _totalPages = 1;

  // Per-page persistent marks & session tracking
  final List<_PageOverlayMark> _marks = [];
  final Set<String> _selectedExcerptIds = {};
  final Set<String> _sessionNewIds = {};
  String _excerptScope = 'all'; // 'current_page' | 'session_new' | 'all'
  bool _loadingBookData = false;

  // Active gesture state
  int _gesturePageIndex = 0;
  Offset? _dragStartNorm;
  Rect? _activeNormRect;
  List<Offset> _activeNormPoints = [];

  // Right workspace panel state (0 = 重点摘录, 1 = 溯源练习)
  int _panelTab = 0;
  int _requestedCount = 5;
  String _sourceMode = 'hybrid'; // bank | ai | hybrid
  final Set<String> _selectedQuestionTypes = {'single', 'multi', 'judge'};
  bool _importingBank = false;
  bool _refreshingShelf = false;
  String? _lastShortfallNotice;
  List<StudyItemModel> _generatedQuestions = []; // Latest batch
  List<StudyItemModel> _historicalQuestions = []; // All persisted questions for this textbook
  String _practiceViewMode = 'latest'; // 'latest' | 'annotation' | 'all'
  String? _historyAnnotationId;
  final Map<String, _QuizQuestionState> _quizStates = {};

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      final store = ref.read(studyStoreProvider);
      if (store.isOnlineSession) {
        ref.read(studyStoreProvider.notifier).refreshAllFromBackend();
      }
    });
  }

  Future<void> _importQuestionBank() async {
    final store = ref.read(studyStoreProvider);
    if (!store.isOnlineSession) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录同步账号后再导入云端题库。')),
      );
      return;
    }
    setState(() => _importingBank = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json', 'zip', 'csv', 'md', 'txt', 'pdf'],
      );
      if (files.isEmpty || files.first.path == null) return;
      final path = files.first.path!;
      final name = p.basenameWithoutExtension(path);
      final notifier = ref.read(studyStoreProvider.notifier);
      final res = await notifier.apiClient.importQuestionBank(
        path,
        name: name,
      );
      await notifier.refreshAllFromBackend();
      if (mounted) {
        final count = res['imported_count'] ?? 0;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('题库「$name」导入成功：共 $count 道题（0 Token 消耗）')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('题库导入失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _importingBank = false);
    }
  }

  Future<void> _refreshCloudShelf() async {
    setState(() => _refreshingShelf = true);
    try {
      await ref.read(studyStoreProvider.notifier).refreshAllFromBackend();
    } finally {
      if (mounted) setState(() => _refreshingShelf = false);
    }
  }

  int get _effectiveTotalPages {
    final store = ref.read(studyStoreProvider);
    final activeTb = store.textbooks
        .where((t) => t.id == store.activeTextbookId)
        .firstOrNull;
    if (_pdfController.isReady && (_pdfController.pageCount) > 0) {
      return _pdfController.pageCount;
    }
    if (activeTb != null && activeTb.pageCount > 0) return activeTb.pageCount;
    return _totalPages;
  }

  Future<void> _goToPageNumber(int pageNumber) async {
    final total = _effectiveTotalPages;
    final clamped = pageNumber.clamp(1, math.max(1, total)).toInt();
    setState(() => _currentPageNumber = clamped);
    if (_pdfController.isReady) {
      await _pdfController.goToPage(pageNumber: clamped);
    }
  }

  Future<void> _showPageJumpDialog() async {
    final total = _effectiveTotalPages;
    final target = await showDialog<int>(
      context: context,
      builder: (_) => _PageJumpDialog(
        initialPage: _currentPageNumber,
        totalPages: total,
      ),
    );
    if (target != null && mounted) {
      await _goToPageNumber(target);
    }
  }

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
        _currentPageNumber = 1;
        _totalPages = math.max(1, tb.pageCount);
        _marks.clear();
        _selectedExcerptIds.clear();
      });
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _loadSavedAnnotationsAndHistory(String textbookId) async {
    final store = ref.read(studyStoreProvider);
    final notifier = ref.read(studyStoreProvider.notifier);
    if (!store.isOnlineSession || textbookId.startsWith('tb-')) return;
    setState(() => _loadingBookData = true);
    try {
      final results = await Future.wait([
        notifier.apiClient.listAnnotations(textbookId),
        notifier.apiClient.listTextbookQuestions(textbookId),
      ]);
      final rawAnns = (results[0]['annotations'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final rawQs = (results[1]['questions'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => StudyItemModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();

      final restoredMarks = <_PageOverlayMark>[];
      for (final a in rawAnns) {
        final kindStr = a['kind']?.toString() ?? 'highlight';
        final kind = kindStr == 'freehand_note'
            ? ReaderToolMode.freehandNote
            : (kindStr == 'lasso'
                ? ReaderToolMode.lasso
                : ReaderToolMode.highlight);
        final rawRects = (a['norm_rects'] as List<dynamic>? ?? [])
            .whereType<List>()
            .where((r) => r.length == 4)
            .map((r) => Rect.fromLTRB(
                  (r[0] as num).toDouble(),
                  (r[1] as num).toDouble(),
                  (r[2] as num).toDouble(),
                  (r[3] as num).toDouble(),
                ))
            .toList();
        final rawStrokes = (a['ink_strokes'] as List<dynamic>? ?? []);
        final pts = <Offset>[];
        if (rawStrokes.isNotEmpty && rawStrokes.first is List) {
          for (final pt in rawStrokes.first as List) {
            if (pt is List && pt.length >= 2) {
              pts.add(Offset(
                (pt[0] as num).toDouble(),
                (pt[1] as num).toDouble(),
              ));
            }
          }
        }
        Rect bounds = Rect.zero;
        if (rawRects.isNotEmpty) {
          bounds = rawRects.first;
          for (final r in rawRects.skip(1)) {
            bounds = bounds.expandToInclude(r);
          }
        } else if (pts.isNotEmpty) {
          bounds = _boundsFromPoints(pts);
        }
        restoredMarks.add(
          _PageOverlayMark(
            id: a['id'].toString(),
            pageIndex: (a['page_index'] as num?)?.toInt() ?? 0,
            kind: kind,
            normBounds: bounds,
            matchedRects: rawRects,
            normPoints: pts,
            extractedText: a['extracted_text']?.toString(),
            noteText: a['note_text']?.toString(),
          ),
        );
      }

      if (mounted) {
        setState(() {
          _marks
            ..clear()
            ..addAll(restoredMarks);
          _selectedExcerptIds.clear();
          _sessionNewIds.clear();
          _historicalQuestions = rawQs;
          _generatedQuestions = rawQs.take(10).toList();
          _practiceViewMode = rawQs.isNotEmpty ? 'all' : 'latest';
          _historyAnnotationId = null;
          // Auto-select current page's highlights if any exist on initial page
          final onCurPage = restoredMarks
              .where((m) =>
                  m.isExcerptForQuiz && m.pageIndex == _currentPageNumber - 1)
              .toList();
          for (final m in onCurPage) {
            _selectedExcerptIds.add(m.id);
          }
          _excerptScope = onCurPage.isNotEmpty ? 'current_page' : 'all';
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingBookData = false);
    }
  }

  List<StudyItemModel> _questionsForAnnotation(String annotationId) {
    return _historicalQuestions.where((q) {
      final anchor = q.sourceAnchor ?? const <String, dynamic>{};
      final primary = anchor['annotation_id']?.toString();
      if (primary == annotationId) return true;
      final others = (anchor['source_annotation_ids'] as List<dynamic>? ?? [])
          .map((e) => e.toString());
      return others.contains(annotationId);
    }).toList();
  }

  Future<void> _deleteMark(String markId) async {
    setState(() {
      _marks.removeWhere((x) => x.id == markId);
      _selectedExcerptIds.remove(markId);
      _sessionNewIds.remove(markId);
    });
    final store = ref.read(studyStoreProvider);
    if (store.isOnlineSession &&
        !markId.startsWith('ann-') &&
        !markId.startsWith('note-')) {
      try {
        await ref
            .read(studyStoreProvider.notifier)
            .apiClient
            .deleteAnnotation(markId);
      } catch (_) {}
    }
  }

  Future<void> _openOrDownloadTextbook(TextbookModel tb) async {
    final notifier = ref.read(studyStoreProvider.notifier);
    final store = ref.read(studyStoreProvider);
    notifier.selectTextbook(tb.id);

    Future<void> openFile(String filePath) async {
      final startPage = math.max(1, tb.lastPageIndex + 1);
      setState(() {
        _localPdfPath = filePath;
        _currentPageNumber = startPage;
        _totalPages = math.max(1, tb.pageCount);
      });
      await _loadSavedAnnotationsAndHistory(tb.id);
    }

    if (tb.localFilePath != null && File(tb.localFilePath!).existsSync()) {
      await openFile(tb.localFilePath!);
      return;
    }

    final storage = await notifier.ensureStorage();
    final uid = store.userId ?? 'demo-local-user';
    final cacheDir = storage.cacheDir(uid, category: 'textbooks');
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    final cachedPath = p.join(cacheDir.path, '${tb.id}.pdf');
    if (File(cachedPath).existsSync() && File(cachedPath).lengthSync() > 0) {
      notifier.registerTextbook(tb.copyWith(localFilePath: cachedPath));
      await openFile(cachedPath);
      return;
    }

    if (!store.isOnlineSession) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('离线模式下无法下载云端教材原文件，请联网后重试。')),
        );
      }
      return;
    }

    setState(() {
      _downloading = true;
      _downloadProgress = 0;
    });
    try {
      await notifier.apiClient.downloadTextbookPdfToFile(
        tb.id,
        cachedPath,
        onReceiveProgress: (rec, total) {
          if (!mounted) return;
          setState(() {
            _downloadProgress = total > 0 ? rec / total : null;
          });
        },
      );
      notifier.registerTextbook(tb.copyWith(localFilePath: cachedPath));
      if (mounted) await openFile(cachedPath);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('下载教材失败：$e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _downloading = false;
          _downloadProgress = null;
        });
      }
    }
  }

  Rect _boundsFromPoints(List<Offset> pts) {
    if (pts.isEmpty) return Rect.zero;
    double minX = pts.first.dx, maxX = pts.first.dx;
    double minY = pts.first.dy, maxY = pts.first.dy;
    for (final pt in pts) {
      if (pt.dx < minX) minX = pt.dx;
      if (pt.dx > maxX) maxX = pt.dx;
      if (pt.dy < minY) minY = pt.dy;
      if (pt.dy > maxY) maxY = pt.dy;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  void _handleGestureStart(int pageIndex, Offset localPx, Size pageSize) {
    final normPt = PdfGeometry.normalizePoint(localPx, pageSize);
    if (_mode == ReaderToolMode.eraser) {
      _eraseAt(pageIndex, normPt);
      return;
    }
    setState(() {
      _gesturePageIndex = pageIndex;
      _dragStartNorm = normPt;
      _activeNormRect = Rect.fromPoints(normPt, normPt);
      _activeNormPoints = [normPt];
    });
  }

  void _handleGestureUpdate(int pageIndex, Offset localPx, Size pageSize) {
    final normPt = PdfGeometry.normalizePoint(localPx, pageSize);
    if (_mode == ReaderToolMode.eraser) {
      _eraseAt(pageIndex, normPt);
      return;
    }
    if (_dragStartNorm == null) return;
    setState(() {
      if (_mode == ReaderToolMode.highlight) {
        // Sentence highlight: crisp band or tight rect over a line/sentence
        _activeNormRect = Rect.fromPoints(_dragStartNorm!, normPt);
      } else {
        // Lasso & Freehand note: record smooth natural stroke trajectory
        if (_activeNormPoints.isEmpty ||
            (_activeNormPoints.last - normPt).distance > 0.004) {
          _activeNormPoints = [..._activeNormPoints, normPt];
        }
        _activeNormRect = _boundsFromPoints(_activeNormPoints);
      }
    });
  }

  void _handleGestureEnd(int pageIndex) {
    if (_mode == ReaderToolMode.eraser) return;
    final rect = _activeNormRect;
    final pts = List<Offset>.from(_activeNormPoints);
    final tool = _mode;
    setState(() {
      _dragStartNorm = null;
      _activeNormRect = null;
      _activeNormPoints = [];
    });

    if (rect == null) return;
    // Allow thin single-line highlights (height can be as small as 0.008!)
    if (tool == ReaderToolMode.highlight) {
      if (rect.width < 0.02 && rect.height < 0.01) return;
      final effective = rect.height < 0.018
          ? Rect.fromLTRB(
              rect.left,
              (rect.center.dy - 0.011).clamp(0.0, 1.0),
              rect.right,
              (rect.center.dy + 0.011).clamp(0.0, 1.0),
            )
          : rect;
      _confirmExcerptModal(
        pageIndex: pageIndex,
        tool: tool,
        normRect: effective,
      );
    } else if (tool == ReaderToolMode.lasso) {
      if (pts.length < 3 || (rect.width < 0.02 && rect.height < 0.015)) return;
      _confirmExcerptModal(
        pageIndex: pageIndex,
        tool: tool,
        normRect: rect,
        lassoPoints: pts,
      );
    } else if (tool == ReaderToolMode.freehandNote) {
      if (pts.isEmpty) return;
      _createFreehandNote(pageIndex: pageIndex, bounds: rect, stroke: pts);
    }
  }

  void _eraseAt(int pageIndex, Offset normPt) {
    final idx = _marks.lastIndexWhere(
      (m) => m.pageIndex == pageIndex && m.hitTest(normPt),
    );
    if (idx >= 0) {
      final removed = _marks[idx];
      _deleteMark(removed.id);
    }
  }

  /// Freehand ink + optional sticky note: strictly annotation-only, NEVER used for quiz (PRD F04.3).
  Future<void> _createFreehandNote({
    required int pageIndex,
    required Rect bounds,
    required List<Offset> stroke,
  }) async {
    final id = 'note-${const Uuid().v4()}';
    final savedText = await showDialog<String?>(
      context: context,
      builder: (_) => _FreehandNoteDialog(pageNumber: pageIndex + 1),
    );
    if (savedText == '__CANCEL__' || savedText == null || !mounted) return;

    final store = ref.read(studyStoreProvider);
    final notifier = ref.read(studyStoreProvider.notifier);
    final activeTbId = store.activeTextbookId;
    if (store.isOnlineSession &&
        activeTbId != null &&
        !activeTbId.startsWith('tb-')) {
      try {
        await notifier.apiClient.createAnnotation(activeTbId, {
          'page_index': pageIndex,
          'kind': 'freehand_note',
          'color_hex': '#1E557D',
          'norm_rects': [PdfGeometry.rectToList(bounds)],
          'ink_strokes': [
            stroke.map((pt) => [pt.dx, pt.dy]).toList(),
          ],
          'note_text': savedText.isEmpty ? null : savedText,
        });
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _marks.add(
          _PageOverlayMark(
            id: id,
            pageIndex: pageIndex,
            kind: ReaderToolMode.freehandNote,
            normBounds: bounds,
            normPoints: stroke,
            noteText: savedText.isEmpty ? null : savedText,
          ),
        );
      });
    }
  }

  /// Highlight (sentence-level) or Lasso (polygon-level) excerpt confirmation & trim modal.
  Future<void> _confirmExcerptModal({
    required int pageIndex,
    required ReaderToolMode tool,
    required Rect normRect,
    List<Offset>? lassoPoints,
  }) async {
    final store = ref.read(studyStoreProvider);
    final notifier = ref.read(studyStoreProvider.notifier);
    final activeTbId = store.activeTextbookId;

    String excerpt = '';
    bool emptyHit = true;
    List<Rect> matchedRects = const [];

    if (store.isOnlineSession &&
        activeTbId != null &&
        !activeTbId.startsWith('tb-')) {
      try {
        final hit = await notifier.apiClient.hitTestTextbook(
          activeTbId,
          pageIndex: pageIndex,
          normRect: tool == ReaderToolMode.highlight
              ? PdfGeometry.rectToList(normRect)
              : null,
          lassoPolygon: tool == ReaderToolMode.lasso && lassoPoints != null
              ? lassoPoints.map((pt) => [pt.dx, pt.dy]).toList()
              : null,
        );
        emptyHit = hit['empty_hit'] == true;
        excerpt = hit['extracted_text']?.toString() ?? '';
        final rawRects = (hit['matched_rects'] as List<dynamic>? ?? []);
        matchedRects = rawRects
            .whereType<List>()
            .where((r) => r.length == 4)
            .map((r) => Rect.fromLTRB(
                  (r[0] as num).toDouble(),
                  (r[1] as num).toDouble(),
                  (r[2] as num).toDouble(),
                  (r[3] as num).toDouble(),
                ))
            .toList();
      } catch (e) {
        excerpt = '';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('命中检测失败：$e')),
          );
        }
      }
    } else if (normRect.left < 0.48) {
      emptyHit = false;
      matchedRects = [normRect];
      excerpt = tool == ReaderToolMode.highlight
          ? '实践是检验真理的唯一标准。'
          : '实践是检验真理的唯一标准。任何理论都必须经由客观社会实践检验，而不是依靠多数人赞同。';
    }

    if (!mounted) return;
    final finalExcerpt = await showDialog<String>(
      context: context,
      builder: (_) => _ExcerptConfirmDialog(
        pageNumber: pageIndex + 1,
        tool: tool,
        initialExcerpt: excerpt,
        emptyHit: emptyHit,
      ),
    );
    if (finalExcerpt == null || finalExcerpt.isEmpty || !mounted) return;

    final savedRects =
        matchedRects.isNotEmpty ? matchedRects : [normRect];
    String annId = 'ann-${const Uuid().v4()}';
    if (store.isOnlineSession &&
        activeTbId != null &&
        !activeTbId.startsWith('tb-')) {
      try {
        final created = await notifier.apiClient.createAnnotation(
          activeTbId,
          {
            'page_index': pageIndex,
            'kind': tool == ReaderToolMode.lasso ? 'lasso' : 'highlight',
            'norm_rects':
                savedRects.map((r) => PdfGeometry.rectToList(r)).toList(),
            'ink_strokes': lassoPoints != null
                ? [
                    lassoPoints.map((pt) => [pt.dx, pt.dy]).toList(),
                  ]
                : [],
            'extracted_text': finalExcerpt,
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
        kind: tool.name,
        normRects: savedRects.map((r) => PdfGeometry.rectToList(r)).toList(),
        extractedText: finalExcerpt,
      ),
    );
    if (mounted) {
      setState(() {
        _marks.add(
          _PageOverlayMark(
            id: annId,
            pageIndex: pageIndex,
            kind: tool,
            normBounds: normRect,
            matchedRects: savedRects,
            normPoints: lassoPoints ?? const [],
            extractedText: finalExcerpt,
          ),
        );
        _selectedExcerptIds.add(annId);
        _sessionNewIds.add(annId);
        _panelTab = 0;
      });
    }
  }

  Future<void> _runGroundedGeneration() async {
    final chosenMarks = _marks
        .where((m) => m.isExcerptForQuiz && _selectedExcerptIds.contains(m.id))
        .toList();
    if (chosenMarks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先使用「高亮」或「圈选」选中至少一条重点句子。')),
      );
      return;
    }

    final store = ref.read(studyStoreProvider);
    final notifier = ref.read(studyStoreProvider.notifier);
    final activeTb = store.textbooks
        .where((t) => t.id == store.activeTextbookId)
        .firstOrNull;

    if (store.isOnlineSession &&
        store.activeTextbookId != null &&
        !store.activeTextbookId!.startsWith('tb-')) {
      final needsAi = _sourceMode == 'ai' || _sourceMode == 'hybrid';
      if (needsAi) {
        bool consented = store.cloudConsentGranted;
        if (!consented) {
          consented = await showCloudConsentDialog(
            context,
            scopeDescription:
                '仅当前勾选的 ${chosenMarks.length} 条教材摘录（不发送整本 PDF）',
            purposeDescription: '生成带参考答案、解析与原页证据锚点的交互练习题',
          );
          if (consented) await notifier.setCloudConsent(true);
        }
        if (!consented) return;
      }

      setState(() => _generating = true);
      try {
        final qTypes = _selectedQuestionTypes.isEmpty
            ? ['single', 'multi', 'judge']
            : _selectedQuestionTypes.toList();
        final res = await notifier.apiClient.generateQuestions(
          store.activeTextbookId!,
          annotationIds: chosenMarks.map((m) => m.id).toList(),
          questionTypes: qTypes,
          requestedCount: _requestedCount,
          sourceMode: _sourceMode,
        );
        final generatedItems = (res['questions'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => StudyItemModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        for (final it in generatedItems) {
          notifier.addItem(it);
        }
        if (mounted) {
          setState(() {
            _generatedQuestions = generatedItems;
            // Prepend newly generated questions into persisted textbook history without duplicates
            final existingIds = _historicalQuestions.map((e) => e.id).toSet();
            _historicalQuestions = [
              ...generatedItems.where((q) => !existingIds.contains(q.id)),
              ..._historicalQuestions,
            ];
            _practiceViewMode = 'latest';
            _historyAnnotationId = null;
            _quizStates.clear();
            _lastShortfallNotice = res['shortfall_reason']?.toString();
            _panelTab = 1; // Switch directly to interactive practice panel!
          });
        }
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

    // Offline local grounded generation producing real interactive Q&A items
    final items = <StudyItemModel>[];
    final maxSupport = math.min(_requestedCount, math.max(2, chosenMarks.length * 2));
    for (var i = 0; i < maxSupport; i++) {
      final m = chosenMarks[i % chosenMarks.length];
      final quote = m.extractedText!.trim();
      final isJudge = i.isEven;
      final q = StudyItemModel(
        id: 'gen-${const Uuid().v4()}',
        itemType: 'question',
        sourceStatus: 'linked',
        sourceAnchor: {
          'book_title': activeTb?.title ?? '毛概教材样张',
          'page_index': m.pageIndex,
          'annotation_id': m.id,
          'evidence_quote': quote,
        },
        title: '${activeTb?.title ?? '教材'} · 第 ${m.pageIndex + 1} 页',
        stem: isJudge
            ? '判断正误：$quote'
            : '根据第 ${m.pageIndex + 1} 页摘录，下列哪项表述与原文核心观点一致？',
        options: isJudge
            ? const ['A. 正确', 'B. 错误']
            : [
                'A. ${quote.length > 36 ? '${quote.substring(0, 36)}…' : quote}',
                'B. 与原文完全相反的表述',
                'C. 原文未提及的无关推论',
              ],
        questionType: isJudge ? 'judge' : 'single',
        aiSuggestedAnswer: 'A',
        explanation: '原文依据（第 ${m.pageIndex + 1} 页）：“$quote”。',
        subject: activeTb?.subject ?? '毛概',
        reviewState: 'ready',
      );
      items.add(q);
      notifier.addItem(q);
    }

    setState(() {
      _generatedQuestions = items;
      _quizStates.clear();
      _lastShortfallNotice = items.length < _requestedCount
          ? '选中内容只支持 ${items.length} 道独立题目，已生成 ${items.length}/$_requestedCount 道（不重复凑数）。'
          : null;
      _panelTab = 1;
    });
  }

  void _submitQuizQuestion(StudyItemModel q, {String? selfRating}) {
    final cur = _quizStates[q.id] ?? const _QuizQuestionState();
    final refAns = (q.confirmedAnswer ?? q.aiSuggestedAnswer ?? '').trim();
    bool? ok;
    String? feedback;
    String? pickedStr;

    if (q.questionType == 'short_answer' || q.options.isEmpty) {
      ok = selfRating == 'mastered';
      feedback = ok ? '已自评掌握' : '已收录进错题本，建议稍后巩固要点';
    } else if (refAns.isNotEmpty) {
      final pickedLetters = <String>{};
      for (final opt in cur.selectedOptions) {
        pickedLetters.addAll(parseObjectiveAnswerLetters(opt));
      }
      final correctSet = parseObjectiveAnswerLetters(refAns);
      pickedStr = formatLetterSet(pickedLetters);
      final correctStr = formatLetterSet(correctSet);
      ok = pickedLetters.isNotEmpty &&
          pickedLetters.length == correctSet.length &&
          pickedLetters.containsAll(correctSet);
      if (ok) {
        feedback = '回答正确 · 答案：$correctStr';
      } else {
        final missed =
            (correctSet.difference(pickedLetters).toList()..sort()).join();
        final extra =
            (pickedLetters.difference(correctSet).toList()..sort()).join();
        if (correctSet.length > 1) {
          final parts = <String>[];
          if (missed.isNotEmpty) parts.add('漏选 $missed');
          if (extra.isNotEmpty) parts.add('错选 $extra');
          feedback =
              '你选了 $pickedStr，正确答案是 $correctStr${parts.isNotEmpty ? '（${parts.join('，')}）' : ''}';
        } else {
          feedback = '你选了 $pickedStr，正确答案是 $correctStr';
        }
      }
    }

    setState(() {
      _quizStates[q.id] = cur.copyWith(
        submitted: true,
        isCorrect: ok,
        feedback: feedback,
      );
    });

    // Wrong answer automatically enters Mistake Book (PRD F04.6)
    if (ok != null) {
      final today = DateTime.now().toIso8601String().substring(0, 10);
      ref.read(studyStoreProvider.notifier).recordAttemptResult(
            item: q,
            isCorrect: ok,
            dateStr: today,
            userAnswer: pickedStr,
          );
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('已自动加入错题本，可前往「资料库 → 错题本」重做巩固。'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _confirmGeneratedAnswer(StudyItemModel q) async {
    final ans = q.confirmedAnswer ?? q.aiSuggestedAnswer;
    if (ans == null || ans.isEmpty) return;
    final updated = q.copyWith(confirmedAnswer: ans, version: q.version + 1);
    ref.read(studyStoreProvider.notifier).updateItem(updated);
    setState(() {
      _generatedQuestions = [
        for (final it in _generatedQuestions) it.id == q.id ? updated : it,
      ];
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已确认为标准答案，后续可用于错题本自动判分与听单播报。')),
      );
    }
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
      _marks.clear();
      _selectedExcerptIds.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(studyStoreProvider);
    final sizeClass = resolveWindowSizeClass(MediaQuery.sizeOf(context).width);
    final pal = EchoPalette.of(context);
    final writingMode = _mode != ReaderToolMode.read;
    final total = _effectiveTotalPages;

    final hasOpenBook =
        _localPdfPath != null && File(_localPdfPath!).existsSync();

    // When no book is open yet, show a clean Bookshelf Picker so the user picks their own book!
    if (!hasOpenBook) {
      return _buildBookshelfPicker(pal, store);
    }

    final toolbar = Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: pal.canvas,
        border: Border(bottom: BorderSide(color: pal.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            EchoSecondaryButton(
              label: '书架',
              icon: Icons.arrow_back_ios_new_rounded,
              height: 34,
              onPressed: () => setState(() {
                _localPdfPath = null;
                _mode = ReaderToolMode.read;
              }),
            ),
            const SizedBox(width: 6),
            EchoPrimaryButton(
              label: _importing ? '导入中' : '导入 PDF',
              icon: Icons.upload_file_rounded,
              height: 34,
              onPressed: _importing ? null : _importPdf,
            ),
            const SizedBox(width: 6),
            EchoSecondaryButton(
              label: _importingBank
                  ? '导入题库…'
                  : (store.questionBankTotalCount > 0
                      ? '题库 (${store.questionBankTotalCount})'
                      : '导入题库'),
              icon: Icons.library_add_outlined,
              height: 34,
              onPressed: _importingBank ? null : _importQuestionBank,
            ),
            if (store.isOnlineSession) ...[
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '刷新云端教材与题库',
                onPressed: _refreshingShelf ? null : _refreshCloudShelf,
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 18,
                  color: pal.inkSecondary,
                ),
              ),
            ],
            const SizedBox(width: 8),
            // 1. Direct Page Jump Capsule (`‹ 第 X / N 页 ›`)
            Container(
              height: 34,
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: pal.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    tooltip: '上一页',
                    onPressed: _currentPageNumber > 1
                        ? () => _goToPageNumber(_currentPageNumber - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left_rounded, size: 18),
                  ),
                  EchoPressable(
                    onTap: _showPageJumpDialog,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '第 $_currentPageNumber / $total 页',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: pal.ink,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(Icons.unfold_more_rounded,
                              size: 13, color: pal.inkMuted),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    tooltip: '下一页',
                    onPressed: _currentPageNumber < total
                        ? () => _goToPageNumber(_currentPageNumber + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right_rounded, size: 18),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // 2. Four Distinct Tools + Tap Eraser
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
                    (ReaderToolMode.highlight, '高亮句', Icons.highlight_outlined),
                    (ReaderToolMode.lasso, '自由圈', Icons.gesture_rounded),
                    (ReaderToolMode.freehandNote, '手写批注', Icons.edit_outlined),
                    (ReaderToolMode.eraser, '橡皮', Icons.auto_fix_normal),
                  ])
                    EchoPressable(
                      onTap: () => setState(() => _mode = entry.$1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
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
                              size: 14,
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
            if (_marks.isNotEmpty) ...[
              const SizedBox(width: 6),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '撤销上一条标注',
                onPressed: () => _deleteMark(_marks.last.id),
                icon: Icon(Icons.undo_rounded, size: 18, color: pal.inkSecondary),
              ),
            ],
            if (store.activeTextbookId != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '删除当前教材',
                onPressed: _deleteCurrentTextbook,
                icon: Icon(Icons.delete_outline, size: 18, color: pal.inkSecondary),
              ),
          ],
        ),
      ),
    );

    final shelfBar = store.textbooks.isEmpty
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: pal.surface,
              border: Border(bottom: BorderSide(color: pal.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final tb in store.textbooks) ...[
                        EchoPressable(
                          onTap: _downloading
                              ? null
                              : () => _openOrDownloadTextbook(tb),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: tb.id == store.activeTextbookId
                                  ? pal.ctaBg
                                  : pal.surfaceMuted,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  tb.localFilePath != null
                                      ? Icons.menu_book_rounded
                                      : Icons.cloud_download_outlined,
                                  size: 14.5,
                                  color: tb.id == store.activeTextbookId
                                      ? pal.ctaFg
                                      : pal.ink,
                                ),
                                const SizedBox(width: 6),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 260),
                                  child: Text(
                                    tb.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: tb.id == store.activeTextbookId
                                          ? pal.ctaFg
                                          : pal.ink,
                                    ),
                                  ),
                                ),
                                if (tb.pageCount > 0) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    '${tb.pageCount}页',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: tb.id == store.activeTextbookId
                                          ? pal.ctaFg.withValues(alpha: 0.75)
                                          : pal.inkSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                if (_downloading) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: LinearProgressIndicator(
                          value: _downloadProgress,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _downloadProgress != null
                            ? '下载教材 ${(_downloadProgress! * 100).round()}%'
                            : '正在下载教材…',
                        style: TextStyle(
                          fontSize: 12,
                          color: pal.inkSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );

    final Widget viewerContent = PdfViewer.file(
      _localPdfPath!,
      key: ValueKey('pdf-$_localPdfPath'),
      controller: _pdfController,
      initialPageNumber: _currentPageNumber,
      params: PdfViewerParams(
        panEnabled: !writingMode,
        scaleEnabled: !writingMode,
        onPageChanged: (pageNum) {
          if (pageNum != null && pageNum != _currentPageNumber && mounted) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && pageNum != _currentPageNumber) {
                setState(() => _currentPageNumber = pageNum);
                final tbId = ref.read(studyStoreProvider).activeTextbookId;
                if (ref.read(studyStoreProvider).isOnlineSession &&
                    tbId != null &&
                    !tbId.startsWith('tb-')) {
                  ref
                      .read(studyStoreProvider.notifier)
                      .apiClient
                      .updateTextbookProgress(tbId, lastPageIndex: pageNum - 1)
                      .catchError((_) => <String, dynamic>{});
                }
              }
            });
          }
        },
        onViewerReady: (document, controller) {
          if (mounted && document.pages.length != _totalPages) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && document.pages.length != _totalPages) {
                setState(() => _totalPages = document.pages.length);
              }
            });
          }
        },
        pageOverlaysBuilder: (ctx, pageRectInViewer, page) {
          final pageIdx = page.pageNumber - 1;
          final pageSize = pageRectInViewer.size;
          final pageMarks =
              _marks.where((m) => m.pageIndex == pageIdx).toList();
          return [
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !writingMode,
                child: GestureDetector(
                  onTapUp: _mode == ReaderToolMode.eraser
                      ? (d) => _eraseAt(
                            pageIdx,
                            PdfGeometry.normalizePoint(
                              d.localPosition,
                              pageSize,
                            ),
                          )
                      : null,
                  onPanStart: (d) =>
                      _handleGestureStart(pageIdx, d.localPosition, pageSize),
                  onPanUpdate: (d) =>
                      _handleGestureUpdate(pageIdx, d.localPosition, pageSize),
                  onPanEnd: (_) => _handleGestureEnd(pageIdx),
                  child: CustomPaint(
                    size: pageSize,
                    painter: _MultiToolOverlayPainter(
                      marks: pageMarks,
                      activeTool: pageIdx == _gesturePageIndex ? _mode : null,
                      activeRect:
                          pageIdx == _gesturePageIndex ? _activeNormRect : null,
                      activePoints: pageIdx == _gesturePageIndex
                          ? _activeNormPoints
                          : const [],
                    ),
                  ),
                ),
              ),
            ),
          ];
        },
      ),
    );

    final rightWorkspace = _buildWorkspacePanel(pal, store);

    return Column(
      children: [
        toolbar,
        ?shelfBar,
        Expanded(
          child: sizeClass == WindowSizeClass.expanded
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 60, child: viewerContent),
                    VerticalDivider(width: 1, color: pal.border),
                    Expanded(flex: 40, child: rightWorkspace),
                  ],
                )
              : Column(
                  children: [
                    Expanded(flex: 56, child: viewerContent),
                    Divider(height: 1, color: pal.border),
                    Expanded(flex: 44, child: rightWorkspace),
                  ],
                ),
        ),
      ],
    );
  }

  /// Clean Bookshelf Picker shown when entering 教材 so the user chooses a book directly.
  Widget _buildBookshelfPicker(EchoPalette pal, StudyState store) {
    return Container(
      color: pal.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
            decoration: BoxDecoration(
              color: pal.canvas,
              border: Border(bottom: BorderSide(color: pal.border)),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '我的教材书架',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '选择一本教材开始阅读划重点，或导入新的 PDF 教材与题库',
                      style: TextStyle(fontSize: 13, color: pal.inkSecondary),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    EchoPrimaryButton(
                      label: _importing ? '导入中…' : '导入 PDF 教材',
                      icon: Icons.upload_file_rounded,
                      height: 38,
                      onPressed: _importing ? null : _importPdf,
                    ),
                    EchoSecondaryButton(
                      label: _importingBank
                          ? '导入题库…'
                          : (store.questionBankTotalCount > 0
                              ? '题库 (${store.questionBankTotalCount}题)'
                              : '导入题库'),
                      icon: Icons.library_add_outlined,
                      height: 38,
                      onPressed: _importingBank ? null : _importQuestionBank,
                    ),
                    if (store.isOnlineSession)
                      EchoSecondaryButton(
                        label: _refreshingShelf ? '刷新中…' : '刷新同步',
                        icon: Icons.refresh_rounded,
                        height: 38,
                        onPressed: _refreshingShelf ? null : _refreshCloudShelf,
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (_downloading)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                      value: _downloadProgress,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _downloadProgress != null
                        ? '正在缓存教材 ${(_downloadProgress! * 100).round()}%'
                        : '正在打开教材…',
                    style: TextStyle(fontSize: 12.5, color: pal.inkSecondary),
                  ),
                ],
              ),
            ),
          Expanded(
            child: store.textbooks.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const EchoEmptyState(
                            icon: Icons.menu_book_outlined,
                            title: '书架还没有教材',
                            subtitle: '点击下方按钮导入 PDF 教材即可开始阅读、划重点并联动题库出题。',
                          ),
                          const SizedBox(height: 16),
                          EchoPrimaryButton(
                            label: '立即导入 PDF 教材',
                            icon: Icons.upload_file_rounded,
                            onPressed: _importing ? null : _importPdf,
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      EchoSectionHeader(
                        title: '已上传的教材',
                        count: store.textbooks.length,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          for (final tb in store.textbooks)
                            SizedBox(
                              width: 320,
                              child: EchoSurface(
                                padding: const EdgeInsets.all(18),
                                onTap: _downloading
                                    ? null
                                    : () => _openOrDownloadTextbook(tb),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: pal.surfaceMuted,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border:
                                                Border.all(color: pal.border),
                                          ),
                                          child: Icon(
                                            tb.localFilePath != null
                                                ? Icons.menu_book_rounded
                                                : Icons.cloud_download_outlined,
                                            size: 20,
                                            color: pal.ink,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tb.title,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w700,
                                                  color: pal.ink,
                                                  height: 1.35,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Wrap(
                                                spacing: 6,
                                                children: [
                                                  if (tb.subject != null &&
                                                      tb.subject!.isNotEmpty)
                                                    EchoTag(
                                                      label: tb.subject!,
                                                      tone: EchoTagTone.slate,
                                                    ),
                                                  EchoTag(
                                                    label: tb.pageCount > 0
                                                        ? '${tb.pageCount} 页'
                                                        : 'PDF',
                                                    tone: EchoTagTone.neutral,
                                                  ),
                                                  EchoTag(
                                                    label: tb.localFilePath !=
                                                            null
                                                        ? '已缓存'
                                                        : '云端同步',
                                                    tone: tb.localFilePath !=
                                                            null
                                                        ? EchoTagTone.sage
                                                        : EchoTagTone.amber,
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: EchoPrimaryButton(
                                            label: '打开阅读',
                                            height: 36,
                                            fullWidth: true,
                                            onPressed: _downloading
                                                ? null
                                                : () =>
                                                    _openOrDownloadTextbook(tb),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// Side-by-side Excerpt Manager & Interactive Grounded Quiz Workspace.
  Widget _buildWorkspacePanel(EchoPalette pal, StudyState store) {
    final excerptMarks = _marks.where((m) => m.isExcerptForQuiz).toList();
    final noteMarks =
        _marks.where((m) => m.kind == ReaderToolMode.freehandNote).toList();

    return Container(
      color: pal.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: EchoSegmentedControl<int>(
                    compact: true,
                    items: [
                      (0, '重点摘录 (${excerptMarks.length})'),
                      (1, '溯源练习 (${_historicalQuestions.length})'),
                    ],
                    selected: _panelTab,
                    onChanged: (v) => setState(() => _panelTab = v),
                  ),
                ),
                const SizedBox(width: 8),
                // Pinned Full-Screen Scratchpad button — pick 1 or more questions onto a full-screen draggable paper page!
                EchoSecondaryButton(
                  label: '草稿纸',
                  icon: Icons.draw_outlined,
                  height: 34,
                  onPressed: () {
                    final pool = _historicalQuestions.isNotEmpty
                        ? _historicalQuestions
                        : _generatedQuestions;
                    openFullScreenScratchpad(
                      context: context,
                      availableQuestions: pool,
                    );
                  },
                ),
              ],
            ),
          ),
          Divider(height: 1, color: pal.border),
          Expanded(
            child: _panelTab == 0
                ? _buildExcerptsTab(pal, excerptMarks, noteMarks)
                : _buildPracticeTab(pal, store),
          ),
        ],
      ),
    );
  }

  Widget _buildExcerptsTab(
    EchoPalette pal,
    List<_PageOverlayMark> excerptMarks,
    List<_PageOverlayMark> noteMarks,
  ) {
    final curPageMarks = excerptMarks
        .where((m) => m.pageIndex == _currentPageNumber - 1)
        .toList();
    final sessionMarks =
        excerptMarks.where((m) => _sessionNewIds.contains(m.id)).toList();
    final visibleMarks = switch (_excerptScope) {
      'current_page' => curPageMarks,
      'session_new' => sessionMarks,
      _ => excerptMarks,
    };

    // Group visible excerpts by page number so multi-page books stay tidy
    final Map<int, List<_PageOverlayMark>> byPage = {};
    for (final m in visibleMarks) {
      byPage.putIfAbsent(m.pageIndex, () => []).add(m);
    }
    final sortedPages = byPage.keys.toList()..sort();

    return Column(
      children: [
        // Smart Scope Filter Bar (choose which highlights to focus on & quiz!)
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: pal.surface,
            border: Border(bottom: BorderSide(color: pal.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final entry in [
                      ('current_page', '本页 P.$_currentPageNumber (${curPageMarks.length})'),
                      ('session_new', '本次新划 (${sessionMarks.length})'),
                      ('all', '全书 (${excerptMarks.length})'),
                    ]) ...[
                      EchoPressable(
                        onTap: () => setState(() => _excerptScope = entry.$1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: _excerptScope == entry.$1
                                ? pal.ctaBg
                                : pal.surfaceMuted,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            entry.$2,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: _excerptScope == entry.$1
                                  ? pal.ctaFg
                                  : pal.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (visibleMarks.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    EchoPressable(
                      onTap: () => setState(() {
                        for (final m in visibleMarks) {
                          _selectedExcerptIds.add(m.id);
                        }
                      }),
                      child: Text(
                        '全选当前范围 (${visibleMarks.length})',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: pal.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    EchoPressable(
                      onTap: () => setState(() => _selectedExcerptIds.clear()),
                      child: Text(
                        '清空勾选',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: pal.inkMuted,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (_loadingBookData)
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (visibleMarks.isEmpty)
                EchoEmptyState(
                  icon: Icons.highlight_outlined,
                  title: _excerptScope == 'current_page'
                      ? '第 $_currentPageNumber 页还没有重点摘录'
                      : '尚未选取重点句子',
                  subtitle: _excerptScope == 'current_page' &&
                          excerptMarks.isNotEmpty
                      ? '本书其他页已有 ${excerptMarks.length} 条已保存重点，可点上方「全书」查看或在本页继续划重点。'
                      : '切换「高亮句」划选单句，或「自由圈」圈选重点，系统会自动永久保存每条重点与历史题目。',
                )
              else
                for (final pageIdx in sortedPages) ...[
                  // Page group header with 1-tap "select this page" toggle
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6, top: 2),
                    child: Row(
                      children: [
                        EchoPressable(
                          onTap: () => _goToPageNumber(pageIdx + 1),
                          child: Text(
                            '第 ${pageIdx + 1} 页 · ${byPage[pageIdx]!.length} 条重点',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: pal.inkSecondary,
                            ),
                          ),
                        ),
                        const Spacer(),
                        EchoPressable(
                          onTap: () {
                            final pageIds =
                                byPage[pageIdx]!.map((e) => e.id).toSet();
                            final allChecked = pageIds
                                .every((id) => _selectedExcerptIds.contains(id));
                            setState(() {
                              if (allChecked) {
                                _selectedExcerptIds.removeAll(pageIds);
                              } else {
                                _selectedExcerptIds.addAll(pageIds);
                              }
                            });
                          },
                          child: Text(
                            byPage[pageIdx]!.every(
                                    (e) => _selectedExcerptIds.contains(e.id))
                                ? '取消本页'
                                : '勾选本页',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: pal.amberFg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final m in byPage[pageIdx]!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: EchoSurface(
                        padding: const EdgeInsets.all(12),
                        onTap: () => _goToPageNumber(m.pageIndex + 1),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Checkbox(
                              visualDensity: VisualDensity.compact,
                              value: _selectedExcerptIds.contains(m.id),
                              onChanged: (v) {
                                setState(() {
                                  if (v == true) {
                                    _selectedExcerptIds.add(m.id);
                                  } else {
                                    _selectedExcerptIds.remove(m.id);
                                  }
                                });
                              },
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      EchoTag(
                                        label: m.kind == ReaderToolMode.highlight
                                            ? '高亮句'
                                            : '自由圈',
                                        tone: m.kind == ReaderToolMode.highlight
                                            ? EchoTagTone.amber
                                            : EchoTagTone.sage,
                                      ),
                                      const SizedBox(width: 6),
                                      Builder(
                                        builder: (_) {
                                          final qCount =
                                              _questionsForAnnotation(m.id)
                                                  .length;
                                          if (qCount == 0) {
                                            return Text(
                                              '未出题',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: pal.inkMuted,
                                              ),
                                            );
                                          }
                                          return EchoPressable(
                                            onTap: () => setState(() {
                                              _historyAnnotationId = m.id;
                                              _practiceViewMode = 'annotation';
                                              _panelTab = 1;
                                            }),
                                            child: EchoTag(
                                              label: '历史题 ($qCount) ›',
                                              tone: EchoTagTone.slate,
                                              icon: Icons.history_rounded,
                                            ),
                                          );
                                        },
                                      ),
                                      const Spacer(),
                                      GestureDetector(
                                        onTap: () => _deleteMark(m.id),
                                        child: Icon(Icons.close,
                                            size: 16, color: pal.inkMuted),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    m.extractedText ?? '',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: pal.ink,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              if (noteMarks.isNotEmpty) ...[
                const SizedBox(height: 10),
                EchoSectionHeader(
                  title: '页面批注（仅记录，不参与出题）',
                  count: noteMarks.length,
                ),
                for (final n in noteMarks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: EchoSurface(
                      padding: const EdgeInsets.all(12),
                      onTap: () => _goToPageNumber(n.pageIndex + 1),
                      child: Row(
                        children: [
                          EchoTag(
                            label: 'P.${n.pageIndex + 1} 批注',
                            tone: EchoTagTone.slate,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              n.noteText ?? '（手写笔迹批注）',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: pal.inkSecondary,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () => _deleteMark(n.id),
                            child: Icon(Icons.close,
                                size: 15, color: pal.inkMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(
            color: pal.surface,
            border: Border(top: BorderSide(color: pal.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Source Mode selector: Bank Match (0 Token) / AI / Hybrid
              EchoSegmentedControl<String>(
                compact: true,
                items: [
                  (
                    'bank',
                    '题库匹配 (${ref.watch(studyStoreProvider).questionBankTotalCount})',
                  ),
                  ('hybrid', '混合推荐'),
                  ('ai', 'AI 出题'),
                ],
                selected: _sourceMode,
                onChanged: (v) => setState(() => _sourceMode = v),
              ),
              const SizedBox(height: 8),
              // Question type multi-select chips
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final qt in const [
                    ('single', '单选'),
                    ('multi', '多选'),
                    ('judge', '判断'),
                    ('short_answer', '简答'),
                  ])
                    EchoPressable(
                      onTap: () {
                        setState(() {
                          if (_selectedQuestionTypes.contains(qt.$1)) {
                            if (_selectedQuestionTypes.length > 1) {
                              _selectedQuestionTypes.remove(qt.$1);
                            }
                          } else {
                            _selectedQuestionTypes.add(qt.$1);
                          }
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedQuestionTypes.contains(qt.$1)
                              ? pal.ctaBg
                              : pal.surfaceMuted,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          qt.$2,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _selectedQuestionTypes.contains(qt.$1)
                                ? pal.ctaFg
                                : pal.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              // Excerpt count + Question count selector (quick presets + stepper)
              Row(
                children: [
                  Text(
                    '已勾 ${_selectedExcerptIds.length} 条',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: pal.inkSecondary,
                    ),
                  ),
                  const Spacer(),
                  for (final preset in const [3, 5, 10, 15]) ...[
                    EchoPressable(
                      onTap: () => setState(() => _requestedCount = preset),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        margin: const EdgeInsets.only(right: 4),
                        decoration: BoxDecoration(
                          color: _requestedCount == preset
                              ? pal.amberBg
                              : pal.surfaceMuted,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _requestedCount == preset
                                ? pal.amberFg
                                : Colors.transparent,
                          ),
                        ),
                        child: Text(
                          '$preset',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _requestedCount == preset
                                ? pal.amberFg
                                : pal.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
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
                          padding: EdgeInsets.zero,
                          constraints:
                              const BoxConstraints(minWidth: 26, minHeight: 26),
                          onPressed: _requestedCount > 1
                              ? () => setState(() => _requestedCount--)
                              : null,
                          icon: const Icon(Icons.remove, size: 14),
                        ),
                        Text(
                          '$_requestedCount题',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: pal.ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints:
                              const BoxConstraints(minWidth: 26, minHeight: 26),
                          onPressed: _requestedCount < 20
                              ? () => setState(() => _requestedCount++)
                              : null,
                          icon: const Icon(Icons.add, size: 14),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              EchoPrimaryButton(
                label: _sourceMode == 'bank'
                    ? '匹配题库对应原题'
                    : (_sourceMode == 'hybrid'
                        ? '智能出题（题库优先 + AI 补齐）'
                        : '生成 AI 溯源练习题'),
                icon: _sourceMode == 'bank'
                    ? Icons.manage_search_rounded
                    : Icons.auto_awesome_rounded,
                loading: _generating,
                fullWidth: true,
                height: 40,
                onPressed: _runGroundedGeneration,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Interactive Practice Tab: answer right here, grade, inspect reference answer + per-highlight history!
  Widget _buildPracticeTab(EchoPalette pal, StudyState store) {
    final List<StudyItemModel> displayList;
    if (_practiceViewMode == 'annotation' && _historyAnnotationId != null) {
      displayList = _questionsForAnnotation(_historyAnnotationId!);
    } else if (_practiceViewMode == 'latest' && _generatedQuestions.isNotEmpty) {
      displayList = _generatedQuestions;
    } else {
      displayList = _historicalQuestions.isNotEmpty
          ? _historicalQuestions
          : _generatedQuestions;
    }

    if (displayList.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Align(
          alignment: Alignment.topCenter,
          child: EchoEmptyState(
            icon: Icons.quiz_outlined,
            title: '还没有历史练习题',
            subtitle: '在「重点摘录」中勾选想测的重点句子，点「智能出题」后所有题目都会按重点永久保存，随时可回看重做。',
          ),
        ),
      );
    }

    final playlistIds = store.playlistItemIds.toSet();
    final notifier = ref.read(studyStoreProvider.notifier);
    final filterMark = _historyAnnotationId == null
        ? null
        : _marks.where((m) => m.id == _historyAnnotationId).firstOrNull;

    return Column(
      children: [
        // Practice History Filter Bar: Latest Batch / Specific Highlight / Full Book History
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: pal.surface,
            border: Border(bottom: BorderSide(color: pal.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (_generatedQuestions.isNotEmpty)
                      EchoPressable(
                        onTap: () => setState(() {
                          _practiceViewMode = 'latest';
                          _historyAnnotationId = null;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: _practiceViewMode == 'latest'
                                ? pal.ctaBg
                                : pal.surfaceMuted,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            '本轮新出 (${_generatedQuestions.length})',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: _practiceViewMode == 'latest'
                                  ? pal.ctaFg
                                  : pal.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                    EchoPressable(
                      onTap: () => setState(() {
                        _practiceViewMode = 'all';
                        _historyAnnotationId = null;
                      }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: _practiceViewMode == 'all'
                              ? pal.ctaBg
                              : pal.surfaceMuted,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          '整本历史 (${_historicalQuestions.length})',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _practiceViewMode == 'all'
                                ? pal.ctaFg
                                : pal.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                    if (_practiceViewMode == 'annotation' && filterMark != null)
                      EchoTag(
                        label: '仅看 P.${filterMark.pageIndex + 1} 重点 (${displayList.length})',
                        tone: EchoTagTone.amber,
                      ),
                  ],
                ),
              ),
              if (_practiceViewMode == 'annotation' &&
                  filterMark?.extractedText != null) ...[
                const SizedBox(height: 6),
                Text(
                  '对应重点：“${filterMark!.extractedText!.length > 48 ? '${filterMark.extractedText!.substring(0, 48)}…' : filterMark.extractedText!}”',
                  style: TextStyle(fontSize: 11.5, color: pal.inkSecondary),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (_lastShortfallNotice != null &&
                  _practiceViewMode == 'latest') ...[
                Container(
                  padding: const EdgeInsets.all(11),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: pal.amberBg,
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border(left: BorderSide(color: pal.amberFg, width: 3)),
                  ),
                  child: Text(
                    _lastShortfallNotice!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: pal.amberFg,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
              for (var idx = 0; idx < displayList.length; idx++) ...[
                _buildQuestionQuizCard(
                  pal: pal,
                  index: idx,
                  q: displayList[idx],
                  inPlaylist: playlistIds.contains(displayList[idx].id),
                  onTogglePlaylist: () =>
                      notifier.togglePlaylistItem(displayList[idx].id),
                ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQuestionQuizCard({
    required EchoPalette pal,
    required int index,
    required StudyItemModel q,
    required bool inPlaylist,
    required VoidCallback onTogglePlaylist,
  }) {
    final qs = _quizStates[q.id] ?? const _QuizQuestionState();
    final anchor = q.sourceAnchor ?? const <String, dynamic>{};
    final origin = anchor['origin']?.toString();
    final matchScore = (anchor['match_score'] as num?)?.toDouble();
    final bankName = anchor['bank_name']?.toString();
    final bankSource = anchor['bank_source']?.toString();
    final bankChapter = anchor['bank_chapter']?.toString();
    final bankExternalId = anchor['bank_external_id']?.toString();
    final matchedKeywords = (anchor['matched_keywords'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    final pageIdx = (anchor['page_index'] as num?)?.toInt() ?? 0;
    final evidenceQuote = anchor['evidence_quote']?.toString();
    final refAnswer = q.confirmedAnswer ?? q.aiSuggestedAnswer ?? '暂无参考答案';
    final isConfirmed =
        q.confirmedAnswer != null && q.confirmedAnswer!.isNotEmpty;
    final correctLetters = parseObjectiveAnswerLetters(refAnswer);
    final isMulti = q.questionType == 'multi' || correctLetters.length > 1;

    final bankCitationParts = [
      if (bankName != null && bankName.isNotEmpty) bankName,
      if (bankSource != null && bankSource.isNotEmpty)
        bankSource
      else if (bankChapter != null && bankChapter.isNotEmpty)
        '章节 $bankChapter',
      if (bankExternalId != null && bankExternalId.isNotEmpty)
        '编号 $bankExternalId',
    ];

    final relevanceLabel = matchScore == null
        ? '题库原题'
        : (matchScore >= 0.65
            ? '题库原题 · 高度相关'
            : (matchScore >= 0.35 ? '题库原题 · 相关匹配' : '题库原题'));

    return EchoSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    EchoTag(
                      label: '第 ${index + 1} 题 · ${_qTypeLabel(q.questionType)}',
                      tone: EchoTagTone.slate,
                    ),
                    if (origin == 'bank')
                      EchoTag(
                        label: relevanceLabel,
                        tone: EchoTagTone.sage,
                        icon: Icons.verified_outlined,
                      )
                    else
                      const EchoTag(
                        label: 'AI 溯源',
                        tone: EchoTagTone.neutral,
                      ),
                    EchoPressable(
                      onTap: () => _goToPageNumber(pageIdx + 1),
                      child: EchoTag(
                        label: '教材 P.${pageIdx + 1}',
                        tone: EchoTagTone.amber,
                        icon: Icons.my_location_rounded,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '带此题进全屏草稿纸',
                onPressed: () => openFullScreenScratchpad(
                  context: context,
                  availableQuestions: [q],
                  initialSelectedId: q.id,
                ),
                icon: Icon(
                  Icons.draw_outlined,
                  size: 18,
                  color: pal.inkSecondary,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: inPlaylist ? '移出听单' : '加入听单',
                onPressed: onTogglePlaylist,
                icon: Icon(
                  inPlaylist
                      ? Icons.headphones_rounded
                      : Icons.playlist_add_rounded,
                  size: 18,
                  color: inPlaylist ? pal.slateFg : pal.inkMuted,
                ),
              ),
            ],
          ),
          if (origin == 'bank' && bankCitationParts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '题库引用：${bankCitationParts.join(' · ')}',
              style: TextStyle(fontSize: 11.5, color: pal.inkSecondary),
            ),
          ],
          if (matchedKeywords.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '关联考点：${matchedKeywords.join(' · ')}',
              style: TextStyle(fontSize: 11.5, color: pal.sageFg),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            q.stem,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: pal.ink,
              height: 1.55,
            ),
          ),
          if (isMulti && !qs.submitted) ...[
            const SizedBox(height: 4),
            Text(
              '多选题：可点选多个选项后提交',
              style: TextStyle(fontSize: 11.5, color: pal.inkMuted),
            ),
          ],
          const SizedBox(height: 12),

          // Options for objective questions OR text area for short_answer
          if (q.options.isNotEmpty) ...[
            for (final opt in q.options) ...[
              Builder(
                builder: (_) {
                  final picked = qs.selectedOptions.contains(opt);
                  final optLetters = parseObjectiveAnswerLetters(opt);
                  final isRightOpt = qs.submitted &&
                      optLetters.isNotEmpty &&
                      correctLetters.containsAll(optLetters);
                  Color bg = picked ? pal.surfaceMuted : pal.canvas;
                  Color border = picked ? pal.ink : pal.border;
                  if (qs.submitted) {
                    if (isRightOpt) {
                      bg = pal.sageBg;
                      border = pal.sageFg;
                    } else if (picked && !isRightOpt) {
                      bg = pal.terracottaBg;
                      border = pal.terracottaFg;
                    }
                  }
                  return EchoPressable(
                    onTap: qs.submitted
                        ? null
                        : () => setState(() {
                              final next = {...qs.selectedOptions};
                              if (isMulti) {
                                if (next.contains(opt)) {
                                  next.remove(opt);
                                } else {
                                  next.add(opt);
                                }
                              } else {
                                next
                                  ..clear()
                                  ..add(opt);
                              }
                              _quizStates[q.id] =
                                  qs.copyWith(selectedOptions: next);
                            }),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: border,
                          width: (picked || isRightOpt) ? 1.4 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          if (isMulti) ...[
                            Icon(
                              picked
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded,
                              size: 18,
                              color: picked ? pal.ink : pal.inkMuted,
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              opt,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: picked
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: pal.ink,
                              ),
                            ),
                          ),
                          if (qs.submitted && isRightOpt)
                            Icon(Icons.check_circle_rounded,
                                size: 17, color: pal.sageFg)
                          else if (qs.submitted && picked && !isRightOpt)
                            Icon(Icons.cancel_rounded,
                                size: 17, color: pal.terracottaFg),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
            if (!qs.submitted)
              EchoPrimaryButton(
                label: '提交作答并查看答案',
                height: 38,
                fullWidth: true,
                onPressed: qs.selectedOptions.isEmpty
                    ? null
                    : () => _submitQuizQuestion(q),
              ),
          ] else ...[
            TextField(
              maxLines: 2,
              enabled: !qs.submitted,
              decoration: const InputDecoration(
                hintText: '写下你的简答要点，提交后对照原文参考要点自评…',
              ),
              onChanged: (v) =>
                  _quizStates[q.id] = qs.copyWith(shortDraft: v),
            ),
            const SizedBox(height: 10),
            if (!qs.submitted)
              Row(
                children: [
                  Expanded(
                    child: EchoPrimaryButton(
                      label: '已掌握（对照要点）',
                      height: 36,
                      fullWidth: true,
                      onPressed: () =>
                          _submitQuizQuestion(q, selfRating: 'mastered'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: EchoSecondaryButton(
                      label: '没记住（收进错题）',
                      height: 36,
                      onPressed: () =>
                          _submitQuizQuestion(q, selfRating: 'wrong'),
                    ),
                  ),
                ],
              ),
          ],

          // Post-submit Answer, Error Reason, Explanation, Evidence Quote & Page Jump!
          if (qs.submitted) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: qs.isCorrect == true ? pal.sageBg : pal.terracottaBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        qs.isCorrect == true
                            ? Icons.check_circle_outline
                            : Icons.highlight_off_rounded,
                        size: 16,
                        color: qs.isCorrect == true
                            ? pal.sageFg
                            : pal.terracottaFg,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          qs.feedback ??
                              (qs.isCorrect == true
                                  ? '回答正确 · 参考答案：$refAnswer'
                                  : '已收录进错题本 · 参考答案：$refAnswer'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: qs.isCorrect == true
                                ? pal.sageFg
                                : pal.terracottaFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!isConfirmed) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          '当前为 AI 参考答案',
                          style:
                              TextStyle(fontSize: 11.5, color: pal.inkSecondary),
                        ),
                        const SizedBox(width: 8),
                        EchoSecondaryButton(
                          label: '确认为标准答案',
                          height: 28,
                          onPressed: () => _confirmGeneratedAnswer(q),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              q.explanation ?? '暂无解析',
              style: TextStyle(fontSize: 13, color: pal.ink, height: 1.55),
            ),
            if (evidenceQuote != null && evidenceQuote.isNotEmpty) ...[
              const SizedBox(height: 8),
              EchoPressable(
                onTap: () => _goToPageNumber(pageIdx + 1),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: pal.amberBg.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border(left: BorderSide(color: pal.amberFg, width: 3)),
                  ),
                  child: Text(
                    '原文证据（点击跳回第 ${pageIdx + 1} 页）：“$evidenceQuote”',
                    style: TextStyle(
                      fontSize: 12,
                      color: pal.ink,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(() {
                    _quizStates.remove(q.id);
                  }),
                  child: const Text('重做本题'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    ref.read(studyStoreProvider.notifier).updateItem(
                          q.copyWith(isDisputed: true, version: q.version + 1),
                        );
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已标记存疑，暂停该题计分与复习调度。')),
                    );
                  },
                  child: const Text('报告有误'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _qTypeLabel(String? type) {
    switch (type) {
      case 'single':
        return '单选';
      case 'multi':
        return '多选';
      case 'judge':
        return '判断';
      default:
        return '简答';
    }
  }
}

/// Distinct visual painter for each tool:
/// - highlight: soft translucent warm amber highlighter bands over matched text lines
/// - lasso: soft translucent mint-green highlighter bands over matched text lines (no ring after confirm)
/// - freehandNote: crisp deep-slate ink pen stroke (visually distinct from excerpts)
class _MultiToolOverlayPainter extends CustomPainter {
  final List<_PageOverlayMark> marks;
  final ReaderToolMode? activeTool;
  final Rect? activeRect;
  final List<Offset> activePoints;

  _MultiToolOverlayPainter({
    required this.marks,
    this.activeTool,
    this.activeRect,
    this.activePoints = const [],
  });

  @override
  void paint(Canvas canvas, Size size) {
    final highlightFill = Paint()
      ..color = const Color(0x66F5C242)
      ..style = PaintingStyle.fill;

    final lassoHighlightFill = Paint()
      ..color = const Color(0x5534D399)
      ..style = PaintingStyle.fill;
    final lassoFill = Paint()
      ..color = const Color(0x1F10B981)
      ..style = PaintingStyle.fill;
    final lassoStroke = Paint()
      ..color = const Color(0xFF059669)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final inkStroke = Paint()
      ..color = const Color(0xFF1E557D)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    void drawPolygon(List<Offset> normPts,
        {required bool close, required Paint stroke, Paint? fill}) {
      if (normPts.length < 2) return;
      final path = Path();
      final p0 = PdfGeometry.denormalizePoint(normPts.first, size);
      path.moveTo(p0.dx, p0.dy);
      for (var i = 1; i < normPts.length; i++) {
        final pi = PdfGeometry.denormalizePoint(normPts[i], size);
        path.lineTo(pi.dx, pi.dy);
      }
      if (close) path.close();
      if (fill != null) canvas.drawPath(path, fill);
      canvas.drawPath(path, stroke);
    }

    for (final m in marks) {
      if (m.kind == ReaderToolMode.highlight) {
        final rects = m.matchedRects.isNotEmpty ? m.matchedRects : [m.normBounds];
        for (final r in rects) {
          final px = PdfGeometry.denormalizeRect(r, size);
          canvas.drawRRect(
            RRect.fromRectAndRadius(px, const Radius.circular(3)),
            highlightFill,
          );
        }
      } else if (m.kind == ReaderToolMode.lasso) {
        if (m.matchedRects.isNotEmpty) {
          // Draw ONLY clean mint-green text highlight bands — NO messy ring outline!
          for (final r in m.matchedRects) {
            final px = PdfGeometry.denormalizeRect(r, size);
            canvas.drawRRect(
              RRect.fromRectAndRadius(px, const Radius.circular(3)),
              lassoHighlightFill,
            );
          }
        } else if (m.normPoints.length >= 3) {
          // Fallback only when no text rects matched (e.g. pure scanned region)
          drawPolygon(
            m.normPoints,
            close: true,
            stroke: lassoStroke,
            fill: lassoFill,
          );
        } else {
          final px = PdfGeometry.denormalizeRect(m.normBounds, size);
          canvas.drawRect(px, lassoFill);
        }
      } else if (m.kind == ReaderToolMode.freehandNote) {
        drawPolygon(m.normPoints, close: false, stroke: inkStroke);
      }
    }

    // Active in-progress gesture preview
    if (activeTool == ReaderToolMode.highlight && activeRect != null) {
      final px = PdfGeometry.denormalizeRect(activeRect!, size);
      canvas.drawRRect(
        RRect.fromRectAndRadius(px, const Radius.circular(3)),
        highlightFill,
      );
    } else if (activeTool == ReaderToolMode.lasso && activePoints.length >= 2) {
      drawPolygon(activePoints, close: true, stroke: lassoStroke, fill: lassoFill);
    } else if (activeTool == ReaderToolMode.freehandNote &&
        activePoints.length >= 2) {
      drawPolygon(activePoints, close: false, stroke: inkStroke);
    }
  }

  @override
  bool shouldRepaint(covariant _MultiToolOverlayPainter old) => true;
}

/// Lifecycle-safe page jump dialog owning its own TextEditingController so it
/// is disposed only after the exit animation fully unmounts the TextField.
class _PageJumpDialog extends StatefulWidget {
  final int initialPage;
  final int totalPages;

  const _PageJumpDialog({
    required this.initialPage,
    required this.totalPages,
  });

  @override
  State<_PageJumpDialog> createState() => _PageJumpDialogState();
}

class _PageJumpDialogState extends State<_PageJumpDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: '${widget.initialPage}');
    _ctrl.selection =
        TextSelection(baseOffset: 0, extentOffset: _ctrl.text.length);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(int.tryParse(_ctrl.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('跳转到指定页码'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: '目标页码（1 – ${widget.totalPages}）',
          hintText: '输入页码数字',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        EchoPrimaryButton(
          label: '跳转',
          height: 36,
          onPressed: _submit,
        ),
      ],
    );
  }
}

/// Lifecycle-safe freehand note dialog.
class _FreehandNoteDialog extends StatefulWidget {
  final int pageNumber;
  const _FreehandNoteDialog({required this.pageNumber});

  @override
  State<_FreehandNoteDialog> createState() => _FreehandNoteDialogState();
}

class _FreehandNoteDialogState extends State<_FreehandNoteDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('添加页面批注 · 第 ${widget.pageNumber} 页'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EchoTag(
            label: '普通批注 · 默认不参与出题',
            tone: EchoTagTone.slate,
            icon: Icons.edit_outlined,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '文字批注（可留空，仅保留手写笔迹）',
              hintText: '写下你的理解或记忆口诀…',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop('__CANCEL__'),
          child: const Text('丢弃笔迹'),
        ),
        EchoPrimaryButton(
          label: '保存批注',
          height: 36,
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
        ),
      ],
    );
  }
}

/// Lifecycle-safe sentence/lasso excerpt trim & confirmation dialog.
class _ExcerptConfirmDialog extends StatefulWidget {
  final int pageNumber;
  final ReaderToolMode tool;
  final String initialExcerpt;
  final bool emptyHit;

  const _ExcerptConfirmDialog({
    required this.pageNumber,
    required this.tool,
    required this.initialExcerpt,
    required this.emptyHit,
  });

  @override
  State<_ExcerptConfirmDialog> createState() => _ExcerptConfirmDialogState();
}

class _ExcerptConfirmDialogState extends State<_ExcerptConfirmDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialExcerpt);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final titleLabel =
        widget.tool == ReaderToolMode.highlight ? '确认单句高亮摘录' : '确认套索圈选摘录';
    return AlertDialog(
      title: Text('$titleLabel · 第 ${widget.pageNumber} 页'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                EchoTag(
                  label: widget.tool == ReaderToolMode.highlight
                      ? '逐句字级命中'
                      : '自由套索字级命中',
                  tone: EchoTagTone.amber,
                ),
                const EchoTag(label: '可删减微调为精确一句'),
              ],
            ),
            const SizedBox(height: 12),
            if (widget.emptyHit)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  '当前区域未命中文字（或为扫描页）。可重选或直接手动补录重点句子（绝不擅自改用整页）：',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            TextField(
              controller: _ctrl,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: '命中的重点文字（支持直接删改微调）',
                hintText: '只保留你想用来出题的那一句或几句…',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('重选'),
        ),
        EchoPrimaryButton(
          label: '加入重点摘录',
          height: 38,
          onPressed: () {
            final text = _ctrl.text.trim();
            if (text.isEmpty) return;
            Navigator.of(context).pop(text);
          },
        ),
      ],
    );
  }
}
