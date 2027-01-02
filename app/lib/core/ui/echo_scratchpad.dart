import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/network/scratchpad_api.dart';
import 'package:studyecho_app/core/ui/echo_math_text.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';

class ScratchStroke {
  final List<Offset> points; // Stored in infinite world coordinates
  final Color color;
  final double width;

  const ScratchStroke({
    required this.points,
    required this.color,
    required this.width,
  });
}

enum _PaperPattern { dots, grid, blank }

enum _CanvasTool { pen, eraser, pan }

class _FloatingQuestionCardState {
  final StudyItemModel item;
  final int indexLabel;
  Offset screenOffset; // Used when pinnedToScreen == true
  Offset worldOffset; // Used when pinnedToScreen == false (stuck onto infinite canvas)
  bool pinnedToScreen;
  bool collapsed;
  bool showAnswer = false;

  _FloatingQuestionCardState({
    required this.item,
    required this.indexLabel,
    required this.screenOffset,
    required this.worldOffset,
    this.pinnedToScreen = true,
    this.collapsed = false,
  });
}

/// Entry point: lets the user pick one or multiple questions (when >1 exist)
/// and opens a brand-new FULL-SCREEN INFINITE CANVAS scratchpad page with the
/// chosen questions floating on top as freely draggable cards.
Future<void> openFullScreenScratchpad({
  required BuildContext context,
  required List<StudyItemModel> availableQuestions,
  String? initialSelectedId,
  bool skipPickerIfSingle = true,
}) async {
  List<StudyItemModel> chosen;
  if (availableQuestions.isEmpty) {
    chosen = const [];
  } else if (skipPickerIfSingle && availableQuestions.length == 1) {
    chosen = [availableQuestions.first];
  } else {
    final picked = await showDialog<List<StudyItemModel>>(
      context: context,
      builder: (_) => _ScratchpadQuestionPickerDialog(
        questions: availableQuestions,
        initialSelectedId: initialSelectedId,
      ),
    );
    if (picked == null || !context.mounted) return;
    chosen = picked;
  }

  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => FullScreenScratchpadPage(
        initialQuestions: chosen,
        allAvailableQuestions: availableQuestions,
      ),
    ),
  );
}

class _ScratchpadQuestionPickerDialog extends StatefulWidget {
  final List<StudyItemModel> questions;
  final String? initialSelectedId;

  const _ScratchpadQuestionPickerDialog({
    required this.questions,
    this.initialSelectedId,
  });

  @override
  State<_ScratchpadQuestionPickerDialog> createState() =>
      _ScratchpadQuestionPickerDialogState();
}

class _ScratchpadQuestionPickerDialogState
    extends State<_ScratchpadQuestionPickerDialog> {
  late final Set<String> _selectedIds;

  @override
  void initState() {
    super.initState();
    _selectedIds = {};
    if (widget.initialSelectedId != null &&
        widget.questions.any((q) => q.id == widget.initialSelectedId)) {
      _selectedIds.add(widget.initialSelectedId!);
    } else if (widget.questions.isNotEmpty) {
      _selectedIds.add(widget.questions.first.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return AlertDialog(
      title: const Text('选择要带入无限草稿画布的题目'),
      content: SizedBox(
        width: 480,
        height: math.min(380, widget.questions.length * 76.0 + 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '已选 ${_selectedIds.length} / ${widget.questions.length} 题（置于顶层，可自由拖动或钉在画布上）',
                  style: TextStyle(fontSize: 12, color: pal.inkSecondary),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (_selectedIds.length == widget.questions.length) {
                        _selectedIds.clear();
                      } else {
                        _selectedIds
                            .addAll(widget.questions.map((e) => e.id));
                      }
                    });
                  },
                  child: Text(
                    _selectedIds.length == widget.questions.length
                        ? '清空'
                        : '全选',
                  ),
                ),
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: widget.questions.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (ctx, i) {
                  final q = widget.questions[i];
                  final checked = _selectedIds.contains(q.id);
                  return EchoPressable(
                    onTap: () => setState(() {
                      if (checked) {
                        _selectedIds.remove(q.id);
                      } else {
                        _selectedIds.add(q.id);
                      }
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: checked ? pal.surfaceMuted : pal.canvas,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: checked ? pal.ink : pal.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Checkbox(
                            visualDensity: VisualDensity.compact,
                            value: checked,
                            onChanged: (v) => setState(() {
                              if (v == true) {
                                _selectedIds.add(q.id);
                              } else {
                                _selectedIds.remove(q.id);
                              }
                            }),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '第 ${i + 1} 题 · ${_qTypeText(q.questionType)}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: pal.inkSecondary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  q.stem,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: pal.ink,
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
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(<StudyItemModel>[]),
          child: const Text('纯空白画布'),
        ),
        EchoPrimaryButton(
          label: '进入无限草稿纸 (${_selectedIds.length})',
          height: 38,
          onPressed: () {
            final chosen = widget.questions
                .where((q) => _selectedIds.contains(q.id))
                .toList();
            Navigator.of(context).pop(chosen);
          },
        ),
      ],
    );
  }
}

/// Full-Screen INFINITE CANVAS Scratchpad Page:
/// - Unbounded infinite world space with smooth pan + pinch-to-zoom (0.3x – 3.5x)
/// - 1-finger draws in pen/eraser mode; 2-finger ALWAYS pans & zooms smoothly;
///   or switch to Grab/Pan tool for 1-finger/mouse panning
/// - Selected questions float on TOP of the canvas, freely draggable, collapsible,
///   and toggleable between "悬浮在屏幕" vs "钉在无限画布上"
class FullScreenScratchpadPage extends StatefulWidget {
  final List<StudyItemModel> initialQuestions;
  final List<StudyItemModel> allAvailableQuestions;

  const FullScreenScratchpadPage({
    super.key,
    required this.initialQuestions,
    this.allAvailableQuestions = const [],
  });

  @override
  State<FullScreenScratchpadPage> createState() =>
      _FullScreenScratchpadPageState();
}

class _FullScreenScratchpadPageState extends State<FullScreenScratchpadPage> {
  static const _inkPalette = [
    (Color(0xFF191918), '墨黑'),
    (Color(0xFFC2412D), '朱红'),
    (Color(0xFF2563EB), '靛蓝'),
    (Color(0xFF2D6A4F), '松绿'),
  ];

  // Infinite viewport transform: screenPt = worldPt * _scale + _panOffset
  Offset _panOffset = Offset.zero;
  double _scale = 1.0;

  // Multi-touch scale/pan gesture state
  double _gestureStartScale = 1.0;
  Offset _gestureStartPan = Offset.zero;
  Offset _gestureStartFocal = Offset.zero;
  bool _isPanningOrZooming = false;

  final List<ScratchStroke> _strokes = [];
  final List<ScratchStroke> _redoStack = [];
  List<Offset> _activeWorldPoints = [];

  _CanvasTool _tool = _CanvasTool.pen;
  Color _color = const Color(0xFF191918);
  double _width = 2.6;
  _PaperPattern _paperPattern = _PaperPattern.dots;

  final GlobalKey _canvasRepaintKey = GlobalKey();
  bool _isGrading = false;
  ScratchpadGradeResult? _lastGradeResult;

  late final List<_FloatingQuestionCardState> _cards;

  @override
  void initState() {
    super.initState();
    _cards = [];
    for (var i = 0; i < widget.initialQuestions.length; i++) {
      final pos = Offset(24.0 + (i % 4) * 28.0, 20.0 + (i % 4) * 34.0);
      _cards.add(
        _FloatingQuestionCardState(
          item: widget.initialQuestions[i],
          indexLabel: i + 1,
          screenOffset: pos,
          worldOffset: pos,
          pinnedToScreen: true,
          collapsed: i >= 2,
        ),
      );
    }
  }

  Offset _screenToWorld(Offset screenPt) => (screenPt - _panOffset) / _scale;
  Offset _worldToScreen(Offset worldPt) => worldPt * _scale + _panOffset;

  void _handleScaleStart(ScaleStartDetails details) {
    _gestureStartScale = _scale;
    _gestureStartPan = _panOffset;
    _gestureStartFocal = details.localFocalPoint;

    // 2+ fingers OR explicit Pan tool -> pan/zoom the infinite canvas!
    if (details.pointerCount >= 2 || _tool == _CanvasTool.pan) {
      _isPanningOrZooming = true;
      if (_activeWorldPoints.isNotEmpty) {
        setState(() => _activeWorldPoints = []);
      }
      return;
    }

    _isPanningOrZooming = false;
    final worldPt = _screenToWorld(details.localFocalPoint);
    setState(() => _activeWorldPoints = [worldPt]);
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    // Transition seamlessly into pan/zoom if a 2nd finger lands mid-stroke
    if (!_isPanningOrZooming && details.pointerCount >= 2) {
      _isPanningOrZooming = true;
      _gestureStartScale = _scale;
      _gestureStartPan = _panOffset;
      _gestureStartFocal = details.localFocalPoint;
      setState(() => _activeWorldPoints = []);
    }

    if (_isPanningOrZooming) {
      final nextScale = (_gestureStartScale * details.scale).clamp(0.3, 3.5);
      // Keep the world point under the initial focal point anchored under the current focal point
      final worldAnchor =
          (_gestureStartFocal - _gestureStartPan) / _gestureStartScale;
      final nextPan = details.localFocalPoint - worldAnchor * nextScale;
      setState(() {
        _scale = nextScale;
        _panOffset = nextPan;
      });
      return;
    }

    if (_activeWorldPoints.isEmpty) return;
    final worldPt = _screenToWorld(details.localFocalPoint);
    if ((worldPt - _activeWorldPoints.last).distance < (1.2 / _scale)) return;
    setState(() => _activeWorldPoints = [..._activeWorldPoints, worldPt]);
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    if (_isPanningOrZooming) {
      _isPanningOrZooming = false;
      return;
    }
    if (_activeWorldPoints.isEmpty) return;
    final pts = _activeWorldPoints;
    setState(() {
      _activeWorldPoints = [];
      if (_tool == _CanvasTool.eraser) {
        final hitRadius = 22.0 / _scale;
        _strokes.removeWhere((s) {
          for (final ep in pts) {
            for (final sp in s.points) {
              if ((ep - sp).distance < hitRadius) return true;
            }
          }
          return false;
        });
      } else if (_tool == _CanvasTool.pen) {
        _strokes.add(
          ScratchStroke(points: pts, color: _color, width: _width),
        );
        _redoStack.clear();
      }
    });
  }

  void _zoomBy(double factor, Size viewport) {
    final center = Offset(viewport.width / 2, viewport.height / 2);
    final worldCenter = _screenToWorld(center);
    final nextScale = (_scale * factor).clamp(0.3, 3.5);
    setState(() {
      _scale = nextScale;
      _panOffset = center - worldCenter * nextScale;
    });
  }

  void _resetViewport() {
    setState(() {
      _scale = 1.0;
      _panOffset = Offset.zero;
    });
  }

  void _bringToFront(_FloatingQuestionCardState card) {
    final idx = _cards.indexOf(card);
    if (idx >= 0 && idx != _cards.length - 1) {
      setState(() {
        _cards.removeAt(idx);
        _cards.add(card);
      });
    }
  }

  StudyItemModel? get _activeProblem {
    if (_cards.isNotEmpty) return _cards.last.item;
    if (widget.initialQuestions.isNotEmpty) {
      return widget.initialQuestions.first;
    }
    return null;
  }

  Future<void> _gradeCurrentScratchpad(WidgetRef ref) async {
    if (_isGrading) return;
    if (_strokes.isEmpty) {
      showEchoSnackBar(
        context,
        message: '请先在草稿纸上写下演算步骤，再使用 AI 批改步骤',
      );
      return;
    }

    setState(() => _isGrading = true);
    try {
      final boundary = _canvasRepaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) {
          showEchoSnackBar(context, message: '草稿画布尚未就绪，请稍后再试');
        }
        return;
      }

      final ui.Image image = await boundary.toImage(pixelRatio: 1.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) {
        if (mounted) {
          showEchoSnackBar(context, message: '导出草稿画布图片失败，请重试');
        }
        return;
      }

      final pngBytes = byteData.buffer.asUint8List();
      final storeNotifier = ref.read(studyStoreProvider.notifier);
      final active = _activeProblem;

      final result = await storeNotifier.apiClient.gradeScratchpadImage(
        imageBytes: pngBytes,
        studyItemId: active?.id,
        stem: active?.stem,
        confirmedAnswer: active?.confirmedAnswer ?? active?.aiSuggestedAnswer,
        explanation: active?.explanation,
      );

      if (!mounted) return;
      setState(() => _lastGradeResult = result);
      if (result.recordedToMistake) {
        unawaited(
          storeNotifier.refreshAllFromBackend().catchError((_) {}),
        );
      }
      await _showGradeResultSheet(result, activeItem: active);
    } on DioException catch (e) {
      if (!mounted) return;
      final data = e.response?.data;
      String? detail;
      if (data is Map && data['detail'] != null) {
        detail = data['detail'].toString();
      }
      final msg = detail ??
          (e.response?.statusCode == 401
              ? '请先登录在线账号后再使用 AI 批改步骤'
              : 'AI 批改请求失败，请检查网络连接或后端服务状态');
      showEchoSnackBar(context, message: msg);
    } catch (e) {
      if (!mounted) return;
      showEchoSnackBar(context, message: 'AI 批改失败：$e');
    } finally {
      if (mounted) {
        setState(() => _isGrading = false);
      }
    }
  }

  Future<void> _showGradeResultSheet(
    ScratchpadGradeResult result, {
    StudyItemModel? activeItem,
  }) async {
    final screenW = MediaQuery.sizeOf(context).width;
    if (screenW >= 760) {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '关闭 AI 步骤批改报告',
        barrierColor: Colors.black.withValues(alpha: 0.28),
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (dialogCtx, _, _) {
          final sheetW = math.min(460.0, screenW * 0.48);
          return Align(
            alignment: Alignment.centerRight,
            child: Material(
              color: Colors.transparent,
              child: SizedBox(
                width: sheetW,
                height: double.infinity,
                child: _ScratchpadGradingResultSheet(
                  result: result,
                  activeItem: activeItem,
                  isSideSheet: true,
                  onClose: () => Navigator.of(dialogCtx).pop(),
                ),
              ),
            ),
          );
        },
        transitionBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(1, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          );
        },
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => FractionallySizedBox(
        heightFactor: 0.86,
        child: _ScratchpadGradingResultSheet(
          result: result,
          activeItem: activeItem,
          isSideSheet: false,
          onClose: () => Navigator.of(sheetCtx).pop(),
        ),
      ),
    );
  }

  Future<void> _manageCards() async {
    if (widget.allAvailableQuestions.isEmpty) return;
    final picked = await showDialog<List<StudyItemModel>>(
      context: context,
      builder: (_) => _ScratchpadQuestionPickerDialog(
        questions: widget.allAvailableQuestions,
        initialSelectedId: _cards.isNotEmpty ? _cards.last.item.id : null,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final existingMap = {for (final c in _cards) c.item.id: c};
      _cards.clear();
      for (var i = 0; i < picked.length; i++) {
        final q = picked[i];
        final pos = Offset(24.0 + (i % 4) * 28.0, 20.0 + (i % 4) * 34.0);
        _cards.add(
          existingMap[q.id] ??
              _FloatingQuestionCardState(
                item: q,
                indexLabel: i + 1,
                screenOffset: pos,
                worldOffset: _screenToWorld(pos),
              ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return Scaffold(
      backgroundColor: pal.canvas,
      body: SafeArea(
        child: Column(
          children: [
            // Infinite Canvas Studio Top Toolbar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: pal.surface,
                border: Border(bottom: BorderSide(color: pal.border)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    EchoSecondaryButton(
                      label: '返回',
                      icon: Icons.arrow_back_ios_new_rounded,
                      height: 34,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '无限草稿画布',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: pal.ink,
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Tool Switcher: Pen / Eraser / Grab-Pan
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: pal.surfaceMuted,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Row(
                        children: [
                          for (final t in const [
                            (_CanvasTool.pen, '画笔', Icons.edit_outlined),
                            (_CanvasTool.eraser, '橡皮', Icons.auto_fix_normal),
                            (_CanvasTool.pan, '平移', Icons.pan_tool_alt_outlined),
                          ])
                            EchoPressable(
                              onTap: () => setState(() => _tool = t.$1),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: _tool == t.$1
                                      ? pal.surface
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(7),
                                  border: _tool == t.$1
                                      ? Border.all(color: pal.border)
                                      : null,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      t.$3,
                                      size: 14,
                                      color: _tool == t.$1
                                          ? pal.ink
                                          : pal.inkSecondary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      t.$2,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: _tool == t.$1
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: _tool == t.$1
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
                    const SizedBox(width: 10),
                    for (final entry in _inkPalette)
                      GestureDetector(
                        onTap: () => setState(() {
                          _color = entry.$1;
                          _tool = _CanvasTool.pen;
                        }),
                        child: Container(
                          width: 24,
                          height: 24,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color: entry.$1,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: (_tool == _CanvasTool.pen &&
                                      _color == entry.$1)
                                  ? pal.amberFg
                                  : pal.border,
                              width: (_tool == _CanvasTool.pen &&
                                      _color == entry.$1)
                                  ? 2.6
                                  : 1,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 8),
                    EchoSecondaryButton(
                      label: _width < 2.2
                          ? '细笔'
                          : (_width < 4.0 ? '中笔' : '粗笔'),
                      height: 32,
                      onPressed: () => setState(() {
                        _width = _width < 2.2
                            ? 2.6
                            : (_width < 4.0 ? 4.8 : 1.6);
                        _tool = _CanvasTool.pen;
                      }),
                    ),
                    const SizedBox(width: 6),
                    EchoSecondaryButton(
                      label: switch (_paperPattern) {
                        _PaperPattern.dots => '点阵',
                        _PaperPattern.grid => '方格',
                        _PaperPattern.blank => '纯白',
                      },
                      height: 32,
                      onPressed: () => setState(() {
                        _paperPattern = switch (_paperPattern) {
                          _PaperPattern.dots => _PaperPattern.grid,
                          _PaperPattern.grid => _PaperPattern.blank,
                          _PaperPattern.blank => _PaperPattern.dots,
                        };
                      }),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '撤销',
                      onPressed: _strokes.isEmpty
                          ? null
                          : () => setState(() {
                                _redoStack.add(_strokes.removeLast());
                              }),
                      icon: const Icon(Icons.undo_rounded, size: 19),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '重做',
                      onPressed: _redoStack.isEmpty
                          ? null
                          : () => setState(() {
                                _strokes.add(_redoStack.removeLast());
                              }),
                      icon: const Icon(Icons.redo_rounded, size: 19),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '清空笔迹',
                      onPressed: _strokes.isEmpty
                          ? null
                          : () => setState(() {
                                _strokes.clear();
                                _redoStack.clear();
                              }),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 19),
                    ),
                    const SizedBox(width: 8),
                    Consumer(
                      builder: (ctx, ref, _) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          EchoPrimaryButton(
                            label: 'AI 批改步骤',
                            icon: Icons.auto_awesome_rounded,
                            height: 32,
                            loading: _isGrading,
                            onPressed: _isGrading
                                ? null
                                : () => _gradeCurrentScratchpad(ref),
                          ),
                          if (_lastGradeResult != null && !_isGrading) ...[
                            const SizedBox(width: 6),
                            EchoSecondaryButton(
                              label: '上次批改 (${_lastGradeResult!.scorePercent}分)',
                              icon: Icons.fact_check_outlined,
                              height: 32,
                              onPressed: () => _showGradeResultSheet(
                                _lastGradeResult!,
                                activeItem: _activeProblem,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (widget.allAvailableQuestions.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      EchoSecondaryButton(
                        label: '选题目贴片 (${_cards.length})',
                        icon: Icons.layers_outlined,
                        height: 32,
                        onPressed: _manageCards,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // Infinite Pan + Zoom Canvas + Floating/World-Pinned Draggable Question Cards
            Expanded(
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  final viewport =
                      Size(constraints.maxWidth, constraints.maxHeight);
                  final defaultCardW = math.min(400.0, viewport.width - 32.0);
                  final worldCenter = _screenToWorld(
                    Offset(viewport.width / 2, viewport.height / 2),
                  );
                  final isOffCenter =
                      _panOffset.distance > 40 || (_scale - 1.0).abs() > 0.05;

                  return Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      // Bottom layer: Unbounded infinite vector ink canvas
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onScaleStart: _handleScaleStart,
                          onScaleUpdate: _handleScaleUpdate,
                          onScaleEnd: _handleScaleEnd,
                          child: RepaintBoundary(
                            key: _canvasRepaintKey,
                            child: ColoredBox(
                              color: pal.canvas,
                              child: CustomPaint(
                                size: viewport,
                                painter: _InfiniteCanvasPainter(
                                  panOffset: _panOffset,
                                  scale: _scale,
                                  strokes: _strokes,
                                  activeWorldPoints: _activeWorldPoints,
                                  activeColor: _tool == _CanvasTool.eraser
                                      ? pal.terracottaFg
                                      : _color,
                                  activeWidth: _tool == _CanvasTool.eraser
                                      ? (12.0 / _scale)
                                      : _width,
                                  isEraser: _tool == _CanvasTool.eraser,
                                  pattern: _paperPattern,
                                  gridColor: pal.border.withValues(alpha: 0.6),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Canvas-pinned question cards (move & scale along with infinite canvas!)
                      for (final card
                          in _cards.where((c) => !c.pinnedToScreen))
                        Builder(
                          builder: (_) {
                            final screenPos = _worldToScreen(card.worldOffset);
                            return Positioned(
                              left: screenPos.dx,
                              top: screenPos.dy,
                              child: Transform.scale(
                                scale: _scale,
                                alignment: Alignment.topLeft,
                                child: _DraggableFloatingQuestionCard(
                                  card: card,
                                  expandedWidth: defaultCardW,
                                  onBringToFront: () => _bringToFront(card),
                                  onDragDelta: (delta) {
                                    _bringToFront(card);
                                    setState(() {
                                      card.worldOffset += delta;
                                    });
                                  },
                                  onTogglePinMode: () => setState(() {
                                    card.screenOffset =
                                        _worldToScreen(card.worldOffset);
                                    card.pinnedToScreen = true;
                                  }),
                                  onToggleCollapse: () => setState(
                                    () => card.collapsed = !card.collapsed,
                                  ),
                                  onToggleAnswer: () => setState(
                                    () => card.showAnswer = !card.showAnswer,
                                  ),
                                  onRemove: () =>
                                      setState(() => _cards.remove(card)),
                                ),
                              ),
                            );
                          },
                        ),

                      // Screen-floating question cards (always stay on top as you pan infinite paper!)
                      for (final card in _cards.where((c) => c.pinnedToScreen))
                        Positioned(
                          left: card.screenOffset.dx.clamp(
                            8.0,
                            math.max(
                              8.0,
                              viewport.width -
                                  (card.collapsed ? 180.0 : defaultCardW) -
                                  8.0,
                            ),
                          ),
                          top: card.screenOffset.dy
                              .clamp(8.0, math.max(8.0, viewport.height - 56.0)),
                          child: _DraggableFloatingQuestionCard(
                            card: card,
                            expandedWidth: defaultCardW,
                            onBringToFront: () => _bringToFront(card),
                            onDragDelta: (delta) {
                              _bringToFront(card);
                              setState(() {
                                final w = card.collapsed ? 180.0 : defaultCardW;
                                card.screenOffset = Offset(
                                  (card.screenOffset.dx + delta.dx).clamp(
                                    8.0,
                                    math.max(8.0, viewport.width - w - 8.0),
                                  ),
                                  (card.screenOffset.dy + delta.dy).clamp(
                                    8.0,
                                    math.max(8.0, viewport.height - 56.0),
                                  ),
                                );
                              });
                            },
                            onTogglePinMode: () => setState(() {
                              card.worldOffset =
                                  _screenToWorld(card.screenOffset);
                              card.pinnedToScreen = false;
                            }),
                            onToggleCollapse: () => setState(
                              () => card.collapsed = !card.collapsed,
                            ),
                            onToggleAnswer: () => setState(
                              () => card.showAnswer = !card.showAnswer,
                            ),
                            onRemove: () => setState(() => _cards.remove(card)),
                          ),
                        ),

                      // Bottom-left Infinite Canvas Zoom & Origin HUD Pill
                      Positioned(
                        left: 14,
                        bottom: 14,
                        child: Material(
                          elevation: 3,
                          shadowColor: Colors.black.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          color: pal.surface.withValues(alpha: 0.94),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: pal.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 28,
                                  ),
                                  tooltip: '缩小画布',
                                  onPressed: () => _zoomBy(0.8, viewport),
                                  icon: const Icon(Icons.remove, size: 15),
                                ),
                                EchoPressable(
                                  onTap: _resetViewport,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Text(
                                      '${(_scale * 100).round()}%',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: pal.ink,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 28,
                                  ),
                                  tooltip: '放大画布',
                                  onPressed: () => _zoomBy(1.25, viewport),
                                  icon: const Icon(Icons.add, size: 15),
                                ),
                                if (isOffCenter) ...[
                                  Container(
                                    width: 1,
                                    height: 16,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    color: pal.border,
                                  ),
                                  EchoPressable(
                                    onTap: _resetViewport,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.my_location_rounded,
                                            size: 13,
                                            color: pal.inkSecondary,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '回原点 (${worldCenter.dx.round()},${worldCenter.dy.round()})',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: pal.inkSecondary,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ] else ...[
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 4,
                                      right: 6,
                                    ),
                                    child: Text(
                                      '双指缩放/无限平移',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: pal.inkMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DraggableFloatingQuestionCard extends StatelessWidget {
  final _FloatingQuestionCardState card;
  final double expandedWidth;
  final VoidCallback onBringToFront;
  final ValueChanged<Offset> onDragDelta;
  final VoidCallback onTogglePinMode;
  final VoidCallback onToggleCollapse;
  final VoidCallback onToggleAnswer;
  final VoidCallback onRemove;

  const _DraggableFloatingQuestionCard({
    required this.card,
    required this.expandedWidth,
    required this.onBringToFront,
    required this.onDragDelta,
    required this.onTogglePinMode,
    required this.onToggleCollapse,
    required this.onToggleAnswer,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final q = card.item;
    final refAns = q.confirmedAnswer ?? q.aiSuggestedAnswer;

    if (card.collapsed) {
      return GestureDetector(
        onTap: onToggleCollapse,
        onPanUpdate: (d) => onDragDelta(d.delta),
        child: Material(
          elevation: 4,
          shadowColor: Colors.black.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          color: pal.surface,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: pal.ink.withValues(alpha: 0.25)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.drag_indicator_rounded,
                    size: 16, color: pal.inkMuted),
                const SizedBox(width: 4),
                Text(
                  '第 ${card.indexLabel} 题 · ${_qTypeText(q.questionType)}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: pal.ink,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.open_in_full_rounded, size: 14, color: pal.inkMuted),
              ],
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      onTapDown: (_) => onBringToFront(),
      child: Material(
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
        color: pal.surface.withValues(alpha: 0.96),
        child: Container(
          width: expandedWidth,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: card.pinnedToScreen
                  ? pal.ink.withValues(alpha: 0.25)
                  : pal.amberFg.withValues(alpha: 0.65),
              width: card.pinnedToScreen ? 1 : 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag Handle Header
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (d) => onDragDelta(d.delta),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                  decoration: BoxDecoration(
                    color: card.pinnedToScreen ? pal.surfaceMuted : pal.amberBg,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(13),
                    ),
                    border: Border(bottom: BorderSide(color: pal.border)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.drag_indicator_rounded,
                          size: 18, color: pal.inkSecondary),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '第 ${card.indexLabel} 题 · ${_qTypeText(q.questionType)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: pal.ink,
                          ),
                        ),
                      ),
                      EchoPressable(
                        onTap: onTogglePinMode,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: pal.surface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: pal.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                card.pinnedToScreen
                                    ? Icons.push_pin_outlined
                                    : Icons.push_pin_rounded,
                                size: 12,
                                color: card.pinnedToScreen
                                    ? pal.inkSecondary
                                    : pal.amberFg,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                card.pinnedToScreen ? '悬浮屏幕' : '已钉画布',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: card.pinnedToScreen
                                      ? pal.inkSecondary
                                      : pal.amberFg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (refAns != null && refAns.isNotEmpty)
                        EchoPressable(
                          onTap: onToggleAnswer,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  card.showAnswer ? pal.sageBg : pal.surface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: pal.border),
                            ),
                            child: Text(
                              card.showAnswer ? '隐答案' : '看答案',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: card.showAnswer
                                    ? pal.sageFg
                                    : pal.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 26, minHeight: 26),
                        tooltip: '收起为小标签',
                        onPressed: onToggleCollapse,
                        icon: Icon(Icons.unfold_less_rounded,
                            size: 16, color: pal.inkSecondary),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 26, minHeight: 26),
                        tooltip: '移除题目贴片',
                        onPressed: onRemove,
                        icon: Icon(Icons.close_rounded,
                            size: 15, color: pal.inkMuted),
                      ),
                    ],
                  ),
                ),
              ),
              // Scrollable Question Body
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EchoMathText(
                        q.stem,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: pal.ink,
                          height: 1.55,
                        ),
                      ),
                      if (q.options.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        for (final opt in q.options)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: EchoMathText(
                              opt,
                              style: TextStyle(
                                fontSize: 13,
                                color: pal.inkSecondary,
                                height: 1.45,
                              ),
                            ),
                          ),
                      ],
                      if (card.showAnswer &&
                          refAns != null &&
                          refAns.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: pal.sageBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '参考答案：$refAns',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: pal.sageFg,
                                ),
                              ),
                              if (q.explanation != null &&
                                  q.explanation!.trim().isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  q.explanation!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: pal.ink,
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfiniteCanvasPainter extends CustomPainter {
  final Offset panOffset;
  final double scale;
  final List<ScratchStroke> strokes;
  final List<Offset> activeWorldPoints;
  final Color activeColor;
  final double activeWidth;
  final bool isEraser;
  final _PaperPattern pattern;
  final Color gridColor;

  _InfiniteCanvasPainter({
    required this.panOffset,
    required this.scale,
    required this.strokes,
    required this.activeWorldPoints,
    required this.activeColor,
    required this.activeWidth,
    required this.isEraser,
    required this.pattern,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Render truly infinite dot/grid pattern aligned to world origin (0,0)
    if (pattern != _PaperPattern.blank) {
      const worldStep = 32.0;
      final screenStep = worldStep * scale;
      if (screenStep >= 8.0) {
        final startX = panOffset.dx % screenStep;
        final startY = panOffset.dy % screenStep;
        if (pattern == _PaperPattern.dots) {
          final dotPaint = Paint()..color = gridColor;
          final r = (1.15 * scale).clamp(0.7, 2.0);
          for (double x = startX; x < size.width; x += screenStep) {
            for (double y = startY; y < size.height; y += screenStep) {
              canvas.drawCircle(Offset(x, y), r, dotPaint);
            }
          }
        } else {
          final linePaint = Paint()
            ..color = gridColor.withValues(alpha: 0.42)
            ..strokeWidth = 0.8;
          for (double x = startX; x < size.width; x += screenStep) {
            canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
          }
          for (double y = startY; y < size.height; y += screenStep) {
            canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
          }
        }
      }
    }

    // 2. Transform into infinite world coordinates and render vector strokes
    canvas.save();
    canvas.translate(panOffset.dx, panOffset.dy);
    canvas.scale(scale);

    void drawWorldList(List<Offset> pts, Color c, double w) {
      if (pts.isEmpty) return;
      final paint = Paint()
        ..color = c
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      if (pts.length == 1) {
        canvas.drawCircle(pts.first, w / 2, paint..style = PaintingStyle.fill);
        return;
      }
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, paint);
    }

    for (final s in strokes) {
      drawWorldList(s.points, s.color, s.width);
    }
    if (activeWorldPoints.isNotEmpty) {
      drawWorldList(
        activeWorldPoints,
        isEraser ? activeColor.withValues(alpha: 0.35) : activeColor,
        activeWidth,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _InfiniteCanvasPainter old) => true;
}

String _qTypeText(String? type) {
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

class _ScratchpadGradingResultSheet extends StatelessWidget {
  final ScratchpadGradeResult result;
  final StudyItemModel? activeItem;
  final bool isSideSheet;
  final VoidCallback onClose;

  const _ScratchpadGradingResultSheet({
    required this.result,
    required this.activeItem,
    required this.isSideSheet,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final (
      String verdictLabel,
      EchoTagTone verdictTone,
      IconData verdictIcon,
      Color scoreColor,
    ) = switch (result.verdict) {
      'correct' => (
          '全部正确',
          EchoTagTone.sage,
          Icons.check_circle_outline_rounded,
          pal.sageFg,
        ),
      'partial' => (
          '部分正确',
          EchoTagTone.amber,
          Icons.change_circle_outlined,
          pal.amberFg,
        ),
      _ => (
          '演算有误',
          EchoTagTone.terracotta,
          Icons.highlight_off_rounded,
          pal.terracottaFg,
        ),
    };

    final hasFirstError = result.firstErrorStep != null ||
        (result.firstErrorSummary != null &&
            result.firstErrorSummary!.trim().isNotEmpty);
    final hasCorrection = result.correctedSolution != null &&
        result.correctedSolution!.trim().isNotEmpty;
    final hasMistakeTag = result.mistakeReasonTag != null &&
        result.mistakeReasonTag!.trim().isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: pal.canvas,
        borderRadius: isSideSheet
            ? BorderRadius.zero
            : const BorderRadius.vertical(top: Radius.circular(20)),
        border: isSideSheet
            ? Border(left: BorderSide(color: pal.border, width: 1))
            : Border(top: BorderSide(color: pal.border, width: 1)),
      ),
      child: SafeArea(
        top: isSideSheet,
        bottom: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isSideSheet)
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(top: 10, bottom: 4),
                  decoration: BoxDecoration(
                    color: pal.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            // Sheet Header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 10, 10),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: pal.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      size: 16,
                      color: pal.ink,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'AI 步骤批改报告',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: pal.ink,
                          ),
                        ),
                        if (activeItem?.title != null &&
                            activeItem!.title!.trim().isNotEmpty)
                          Text(
                            activeItem!.title!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: pal.inkSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: onClose,
                    icon: Icon(Icons.close_rounded, color: pal.inkSecondary),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: pal.border),
            // Scrollable Body
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                children: [
                  // 1. Verdict Badge + Tabular Score Hero Card
                  EchoSurface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            EchoTag(
                              label: verdictLabel,
                              tone: verdictTone,
                              icon: verdictIcon,
                            ),
                            const Spacer(),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  '${result.scorePercent}',
                                  style: TextStyle(
                                    fontSize: 30,
                                    fontWeight: FontWeight.w800,
                                    color: scoreColor,
                                    height: 1.0,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  '分',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: pal.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (result.summary.trim().isNotEmpty) ...[
                          const SizedBox(height: 12),
                          EchoMathText(
                            result.summary,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: pal.ink,
                              height: 1.55,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // 2. Highlighted "首次出错位置" Callout Card
                  if (hasFirstError) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: pal.terracottaBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: pal.terracottaFg.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.error_outline_rounded,
                                size: 17,
                                color: pal.terracottaFg,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '首次出错位置',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: pal.terracottaFg,
                                ),
                              ),
                              if (result.firstErrorStep != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: pal.terracottaFg,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '第 ${result.firstErrorStep} 步',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (result.firstErrorSummary != null &&
                              result.firstErrorSummary!.trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            EchoMathText(
                              result.firstErrorSummary!,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: pal.ink,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  // 3. Step-by-Step Breakdown with LaTeX Rendering
                  if (result.steps.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    EchoSectionHeader(
                      title: '逐步演算批改',
                      count: result.steps.length,
                    ),
                    for (final step in result.steps)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _ScratchpadStepCard(
                          step: step,
                          isFirstError: result.firstErrorStep == step.stepNo,
                        ),
                      ),
                  ],

                  // 4. Corrected Steps
                  if (hasCorrection) ...[
                    const SizedBox(height: 10),
                    const EchoSectionHeader(title: '订正推导步骤'),
                    EchoSurface(
                      color: pal.sageBg.withValues(alpha: 0.65),
                      borderColor: pal.sageFg.withValues(alpha: 0.3),
                      padding: const EdgeInsets.all(14),
                      child: EchoMathText(
                        result.correctedSolution!,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: pal.ink,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],

                  // 5. Mistake Reason Tag & Auto-Record Status
                  if (hasMistakeTag) ...[
                    const SizedBox(height: 16),
                    const EchoSectionHeader(title: '错因标签归档'),
                    EchoSurface(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          EchoTag(
                            label: result.mistakeReasonTag!,
                            tone: EchoTagTone.amber,
                            icon: Icons.label_outline_rounded,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Row(
                              children: [
                                Icon(
                                  result.recordedToMistake
                                      ? Icons.check_circle_rounded
                                      : Icons.info_outline_rounded,
                                  size: 15,
                                  color: result.recordedToMistake
                                      ? pal.sageFg
                                      : pal.inkSecondary,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    result.recordedToMistake
                                        ? '已自动写入错题本错因标签'
                                        : 'AI 诊断错因（当前题目尚未在错题本中）',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: result.recordedToMistake
                                          ? pal.sageFg
                                          : pal.inkSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // Footer Action
            Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              decoration: BoxDecoration(
                color: pal.surface,
                border: Border(top: BorderSide(color: pal.border)),
              ),
              child: EchoPrimaryButton(
                label: '返回草稿纸继续演算',
                icon: Icons.edit_outlined,
                fullWidth: true,
                height: 42,
                onPressed: onClose,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScratchpadStepCard extends StatelessWidget {
  final ScratchpadGradeStep step;
  final bool isFirstError;

  const _ScratchpadStepCard({
    required this.step,
    required this.isFirstError,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final (
      String statusLabel,
      EchoTagTone tagTone,
      IconData statusIcon,
      Color accentBorder,
      Color badgeBg,
      Color badgeFg,
    ) = switch (step.status) {
      'error' => (
          isFirstError ? '首次出错' : '有误',
          EchoTagTone.terracotta,
          Icons.close_rounded,
          pal.terracottaFg.withValues(alpha: 0.45),
          pal.terracottaBg,
          pal.terracottaFg,
        ),
      'hint' => (
          '提示',
          EchoTagTone.amber,
          Icons.lightbulb_outline_rounded,
          pal.amberFg.withValues(alpha: 0.4),
          pal.amberBg,
          pal.amberFg,
        ),
      _ => (
          '正确',
          EchoTagTone.sage,
          Icons.check_rounded,
          pal.border,
          pal.sageBg,
          pal.sageFg,
        ),
    };

    return EchoSurface(
      padding: const EdgeInsets.all(13),
      borderColor: accentBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeBg,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${step.stepNo}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: badgeFg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '第 ${step.stepNo} 步',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: pal.ink,
                ),
              ),
              const Spacer(),
              EchoTag(
                label: statusLabel,
                tone: tagTone,
                icon: statusIcon,
              ),
            ],
          ),
          if (step.expression.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: pal.surfaceMuted,
                borderRadius: BorderRadius.circular(9),
              ),
              child: EchoMathText(
                normalizeAnswerForMath(step.expression),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: pal.ink,
                  height: 1.5,
                ),
              ),
            ),
          ],
          if (step.comment.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            EchoMathText(
              step.comment,
              style: TextStyle(
                fontSize: 12.8,
                color: pal.inkSecondary,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
