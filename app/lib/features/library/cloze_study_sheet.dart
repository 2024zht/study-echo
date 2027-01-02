import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/network/cloze_api.dart';
import 'package:studyecho_app/core/ui/echo_math_text.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:uuid/uuid.dart';

/// Opens the Text Cloze Deletion & Image Occlusion memorization sheet for [item].
Future<void> showClozeStudySheet(
  BuildContext context,
  WidgetRef ref,
  StudyItemModel item,
) {
  final pal = EchoPalette.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: pal.canvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _ClozeStudySheetContent(parentRef: ref, item: item),
  );
}

class _OcclusionRect {
  final String id;
  final double x;
  final double y;
  final double w;
  final double h;
  final String? label;

  const _OcclusionRect({
    required this.id,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.label,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': double.parse(x.toStringAsFixed(6)),
        'y': double.parse(y.toStringAsFixed(6)),
        'w': double.parse(w.toStringAsFixed(6)),
        'h': double.parse(h.toStringAsFixed(6)),
        if (label != null && label!.trim().isNotEmpty) 'label': label!.trim(),
      };

  factory _OcclusionRect.fromJson(Map<String, dynamic> json) => _OcclusionRect(
        id: json['id']?.toString() ?? const Uuid().v4(),
        x: ((json['x'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
        y: ((json['y'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
        w: ((json['w'] as num?)?.toDouble() ?? 0.1).clamp(0.01, 1.0),
        h: ((json['h'] as num?)?.toDouble() ?? 0.1).clamp(0.01, 1.0),
        label: json['label']?.toString(),
      );
}

class _ClozeToken {
  final bool isBlank;
  final String text;
  final int? blankIndex;

  const _ClozeToken({
    required this.isBlank,
    required this.text,
    this.blankIndex,
  });
}

final _clozeTokenRegex = RegExp(r'\{\{(?:c\d+::)?([^{}]+?)\}\}');

List<_ClozeToken> _parseClozeTokens(String input) {
  if (input.isEmpty) return const [];
  final out = <_ClozeToken>[];
  var cursor = 0;
  var blankIdx = 0;
  for (final m in _clozeTokenRegex.allMatches(input)) {
    if (m.start > cursor) {
      out.add(_ClozeToken(isBlank: false, text: input.substring(cursor, m.start)));
    }
    final inner = m.group(1)?.trim() ?? '';
    if (inner.isNotEmpty) {
      out.add(_ClozeToken(isBlank: true, text: inner, blankIndex: blankIdx));
      blankIdx++;
    }
    cursor = m.end;
  }
  if (cursor < input.length) {
    out.add(_ClozeToken(isBlank: false, text: input.substring(cursor)));
  }
  return out;
}

/// Offline-safe local zero-token cloze fallback mirroring backend rules.
String _localAutoGenerateCloze(String stem) {
  if (stem.trim().isEmpty) return stem;
  final base = stem.replaceAllMapped(_clozeTokenRegex, (m) => m.group(1) ?? '');
  final latexRe = RegExp(
    r'(\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]|(?<!\\)\$(?!\s)(?:\\.|[^$\n])+?(?<!\s)\$|\\\([\s\S]+?\\\))',
  );
  final protected = [
    for (final m in latexRe.allMatches(base)) (m.start, m.end),
  ];

  bool overlaps(int s, int e, List<(int, int)> ranges) {
    for (final (rs, re) in ranges) {
      if (s < re && e > rs) return true;
    }
    return false;
  }

  final cands = <(int prio, int s, int e, String inner)>[];
  void addCand(int prio, int s, int e, String inner) {
    final t = inner.trim();
    if (t.length < 2 || t.length > 24) return;
    if (t.contains(r'$') || t.contains('{') || t.contains('}')) return;
    if (overlaps(s, e, protected)) return;
    cands.add((prio, s, e, t));
  }

  for (final m in RegExp(r'\*\*([^*\n]{2,24}?)\*\*').allMatches(base)) {
    addCand(100, m.start, m.end, m.group(1)!);
  }
  for (final re in [
    RegExp(r'“([^”\n]{2,20})”'),
    RegExp(r'《([^》\n]{2,22})》'),
    RegExp(r'「([^」\n]{2,20})」'),
  ]) {
    for (final m in re.allMatches(base)) {
      final inner = m.group(1)!;
      final innerStart = m.start + 1;
      addCand(90, innerStart, innerStart + inner.length, inner);
    }
  }
  for (final m in RegExp(r'(?:1[89]\d{2}|20\d{2})\s*年').allMatches(base)) {
    addCand(75, m.start, m.end, m.group(0)!);
  }
  for (final m in RegExp(r'\b[A-Z]{2,}(?:-[A-Z0-9]+)?\b').allMatches(base)) {
    addCand(70, m.start, m.end, m.group(0)!);
  }
  for (final m in RegExp(
    r'[\u4e00-\u9fff]{2,6}(?:理论|路线|原则|制度|机制|算法|结构|协议|定律|定理|公式|思想|主义|标准|方法|模式|模型|遍历|排序|复杂度)',
  ).allMatches(base)) {
    addCand(62, m.start, m.end, m.group(0)!);
  }

  cands.sort((a, b) {
    final p = b.$1.compareTo(a.$1);
    if (p != 0) return p;
    return a.$2.compareTo(b.$2);
  });

  final chosen = <(int, int, String)>[];
  final chosenRanges = <(int, int)>[];
  final seen = <String>{};
  for (final c in cands) {
    if (chosen.length >= 6) break;
    final key = c.$4.toLowerCase();
    if (seen.contains(key) || overlaps(c.$2, c.$3, chosenRanges)) continue;
    chosen.add((c.$2, c.$3, c.$4));
    chosenRanges.add((c.$2, c.$3));
    seen.add(key);
  }

  if (chosen.length < 3) {
    for (final m in RegExp(r'[\u4e00-\u9fff]{3,6}').allMatches(base)) {
      if (chosen.length >= 4) break;
      final t = m.group(0)!;
      if (overlaps(m.start, m.end, protected) ||
          overlaps(m.start, m.end, chosenRanges) ||
          seen.contains(t)) {
        continue;
      }
      chosen.add((m.start, m.end, t));
      chosenRanges.add((m.start, m.end));
      seen.add(t);
    }
  }

  if (chosen.isEmpty) return base;
  chosen.sort((a, b) => b.$1.compareTo(a.$1));
  var out = base;
  for (final (s, e, inner) in chosen) {
    out = '${out.substring(0, s)}{{c1::$inner}}${out.substring(e)}';
  }
  return out;
}

class _ClozeStudySheetContent extends StatefulWidget {
  final WidgetRef parentRef;
  final StudyItemModel item;

  const _ClozeStudySheetContent({
    required this.parentRef,
    required this.item,
  });

  @override
  State<_ClozeStudySheetContent> createState() =>
      _ClozeStudySheetContentState();
}

class _ClozeStudySheetContentState extends State<_ClozeStudySheetContent> {
  final Uuid _uuid = const Uuid();
  int _tabIndex = 0; // 0: 文字挖空背诵, 1: 图片遮罩挖空

  // Text Cloze state
  bool _loading = true;
  bool _generating = false;
  bool _savingText = false;
  bool _editingText = false;
  String? _clozeText;
  final Set<int> _revealedBlanks = {};
  late final TextEditingController _editorController;

  // Image Occlusion state
  bool _hasSourceImage = false;
  bool _loadingImage = false;
  Uint8List? _imageBytes;
  double _imageAspectRatio = 4 / 3;
  String? _imageError;
  bool _isEditMaskMode = false;
  bool _savingRects = false;
  List<_OcclusionRect> _rects = [];
  final List<List<_OcclusionRect>> _undoStack = [];
  final Set<String> _revealedRectIds = {};

  // Active drag rectangle in normalized 0..1 coords
  Offset? _dragStartNorm;
  Offset? _dragCurrentNorm;

  bool get _itemHasAnyImage {
    final local = widget.item.localImagePath;
    if (local != null && local.trim().isNotEmpty) return true;
    final asset = widget.item.sourceAssetId;
    if (asset != null && asset.trim().isNotEmpty) return true;
    return _hasSourceImage;
  }

  @override
  void initState() {
    super.initState();
    _editorController = TextEditingController(text: widget.item.stem);
    _hasSourceImage = (widget.item.localImagePath?.trim().isNotEmpty ?? false) ||
        (widget.item.sourceAssetId?.trim().isNotEmpty ?? false);
    _loadInitial();
  }

  @override
  void dispose() {
    _editorController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final store = widget.parentRef.read(studyStoreProvider);
    final api = widget.parentRef.read(studyStoreProvider.notifier).apiClient;

    if (store.isOnlineSession) {
      try {
        final data = await api.getCloze(widget.item.id);
        if (!mounted) return;
        final rawText = data['cloze_text']?.toString();
        final rawRects = (data['occlusion_rects'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => _OcclusionRect.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        final serverHasImg = data['has_source_image'] == true;
        setState(() {
          _clozeText =
              (rawText != null && rawText.trim().isNotEmpty) ? rawText : null;
          _editorController.text = _clozeText ?? widget.item.stem;
          _rects = rawRects;
          _isEditMaskMode = rawRects.isEmpty;
          _hasSourceImage = _hasSourceImage || serverHasImg;
          _loading = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _isEditMaskMode = _rects.isEmpty;
          _loading = false;
        });
      }
    } else {
      if (!mounted) return;
      setState(() {
        _isEditMaskMode = true;
        _loading = false;
      });
    }

    if (_itemHasAnyImage) {
      _loadSourceImage();
    }
  }

  Future<double> _measureAspectRatio(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (w > 0 && h > 0) return w / h;
    } catch (_) {}
    return 4 / 3;
  }

  Future<void> _loadSourceImage() async {
    if (_loadingImage || _imageBytes != null) return;
    setState(() {
      _loadingImage = true;
      _imageError = null;
    });
    try {
      Uint8List? bytes;
      final localPath = widget.item.localImagePath;
      if (localPath != null && localPath.trim().isNotEmpty) {
        final file = File(localPath);
        if (await file.exists()) {
          bytes = await file.readAsBytes();
        }
      }
      if (bytes == null) {
        final store = widget.parentRef.read(studyStoreProvider);
        if (store.isOnlineSession) {
          final api =
              widget.parentRef.read(studyStoreProvider.notifier).apiClient;
          bytes = await api.downloadItemCropImage(widget.item.id, full: true);
        }
      }
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        setState(() {
          _loadingImage = false;
          _imageError = '无法加载关联原图，请确认网络连接或原图是否已上传。';
        });
        return;
      }
      final ratio = await _measureAspectRatio(bytes);
      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _imageAspectRatio = ratio;
        _loadingImage = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingImage = false;
        _imageError = '原图加载失败，请稍后重试。';
      });
    }
  }

  Future<void> _handleAutoGenerate() async {
    if (_generating) return;
    setState(() => _generating = true);
    final store = widget.parentRef.read(studyStoreProvider);
    final api = widget.parentRef.read(studyStoreProvider.notifier).apiClient;

    String generated;
    try {
      if (store.isOnlineSession) {
        final resp = await api.autoGenerateCloze(widget.item.id);
        generated = resp['cloze_text']?.toString() ??
            _localAutoGenerateCloze(widget.item.stem);
      } else {
        generated = _localAutoGenerateCloze(widget.item.stem);
      }
    } catch (_) {
      generated = _localAutoGenerateCloze(widget.item.stem);
    }

    if (!mounted) return;
    final count = _parseClozeTokens(generated).where((t) => t.isBlank).length;
    setState(() {
      _clozeText = generated;
      _editorController.text = generated;
      _revealedBlanks.clear();
      _editingText = false;
      _generating = false;
    });
    showEchoSnackBar(
      context,
      message: count > 0 ? '已智能生成 $count 个考点挖空，点击胶囊即可逐个揭晓。' : '未识别到可挖空关键词，可点击「手动编辑挖空」自定义。',
    );
  }

  Future<void> _handleSaveManualCloze() async {
    final text = _editorController.text.trim();
    if (_savingText) return;
    setState(() => _savingText = true);
    final store = widget.parentRef.read(studyStoreProvider);
    final api = widget.parentRef.read(studyStoreProvider.notifier).apiClient;

    try {
      if (store.isOnlineSession) {
        await api.saveCloze(widget.item.id, clozeText: text);
      }
      if (!mounted) return;
      setState(() {
        _clozeText = text;
        _revealedBlanks.clear();
        _editingText = false;
        _savingText = false;
      });
      showEchoSnackBar(context, message: '文字挖空已保存。');
    } catch (_) {
      if (!mounted) return;
      setState(() => _savingText = false);
      showEchoSnackBar(context, message: '保存失败，请检查网络后重试。');
    }
  }

  void _wrapSelectionAsCloze() {
    final value = _editorController.value;
    final sel = value.selection;
    if (!sel.isValid || sel.isCollapsed) {
      showEchoSnackBar(context, message: '请先在输入框中选中想挖空的词语。');
      return;
    }
    final selectedText = value.text.substring(sel.start, sel.end);
    if (selectedText.trim().isEmpty) return;
    final wrapped = '{{$selectedText}}';
    final nextText = value.text.replaceRange(sel.start, sel.end, wrapped);
    _editorController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: sel.start + wrapped.length),
    );
  }

  void _pushUndoSnapshot() {
    _undoStack.add(List<_OcclusionRect>.of(_rects));
    if (_undoStack.length > 30) {
      _undoStack.removeAt(0);
    }
  }

  void _undoRects() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _rects = _undoStack.removeLast();
      _revealedRectIds.removeWhere((id) => !_rects.any((r) => r.id == id));
    });
  }

  void _clearRects() {
    if (_rects.isEmpty) return;
    _pushUndoSnapshot();
    setState(() {
      _rects = [];
      _revealedRectIds.clear();
    });
  }

  void _deleteRect(String id) {
    _pushUndoSnapshot();
    setState(() {
      _rects = _rects.where((r) => r.id != id).toList();
      _revealedRectIds.remove(id);
    });
  }

  Future<void> _saveOcclusionRects() async {
    if (_savingRects) return;
    setState(() => _savingRects = true);
    final store = widget.parentRef.read(studyStoreProvider);
    final api = widget.parentRef.read(studyStoreProvider.notifier).apiClient;

    try {
      if (store.isOnlineSession) {
        await api.saveCloze(
          widget.item.id,
          occlusionRects: _rects.map((r) => r.toJson()).toList(),
        );
      }
      if (!mounted) return;
      setState(() => _savingRects = false);
      showEchoSnackBar(
        context,
        message: _rects.isEmpty
            ? '已清空图片遮罩并保存。'
            : '已保存 ${_rects.length} 个图片遮罩，可切换「背图自测」开始记忆。',
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _savingRects = false);
      showEchoSnackBar(context, message: '保存图片遮罩失败，请检查网络后重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final media = MediaQuery.of(context);
    final maxHeight = media.size.height * 0.9;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Center(
        widthFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Padding(
            padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 6),
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: pal.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 14, 10),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: pal.amberBg,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          Icons.auto_fix_high_rounded,
                          size: 18,
                          color: pal.amberFg,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    widget.item.title?.trim().isNotEmpty == true
                                        ? widget.item.title!.trim()
                                        : '挖空背诵',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: pal.ink,
                                    ),
                                  ),
                                ),
                                if (widget.item.subject != null &&
                                    widget.item.subject!.trim().isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  EchoTag(
                                    label: widget.item.subject!,
                                    tone: EchoTagTone.slate,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '主动回忆 · 文字考点挖空与图表遮罩自测',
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
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.close_rounded, color: pal.inkSecondary),
                      ),
                    ],
                  ),
                ),
                // Two crisp tabs
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: EchoSegmentedControl<int>(
                    items: const [
                      (0, '文字挖空背诵'),
                      (1, '图片遮罩挖空'),
                    ],
                    selected: _tabIndex,
                    onChanged: (idx) {
                      setState(() => _tabIndex = idx);
                      if (idx == 1 && _itemHasAnyImage && _imageBytes == null) {
                        _loadSourceImage();
                      }
                    },
                  ),
                ),
                Divider(height: 1, color: pal.border),
                // Body
                Flexible(
                  child: _loading
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 64),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : (_tabIndex == 0
                          ? _buildTextClozeTab(context)
                          : _buildImageOcclusionTab(context)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- Tab 1: Text Cloze Deletion ----

  Widget _buildTextClozeTab(BuildContext context) {
    final pal = EchoPalette.of(context);
    final activeText = _clozeText ?? widget.item.stem;
    final tokens = _parseClozeTokens(activeText);
    final totalBlanks = tokens.where((t) => t.isBlank).length;
    final revealedCount =
        _revealedBlanks.where((idx) => idx < totalBlanks).length;
    final progress = totalBlanks > 0 ? revealedCount / totalBlanks : 0.0;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Action toolbar
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  EchoPrimaryButton(
                    label: '智能一键挖空',
                    icon: Icons.auto_awesome_rounded,
                    height: 36,
                    loading: _generating,
                    onPressed: _handleAutoGenerate,
                  ),
                  EchoSecondaryButton(
                    label: _editingText ? '返回背诵' : '手动编辑挖空',
                    icon: _editingText
                        ? Icons.visibility_rounded
                        : Icons.edit_note_rounded,
                    height: 36,
                    onPressed: () {
                      setState(() {
                        _editingText = !_editingText;
                        if (_editingText) {
                          _editorController.text =
                              _clozeText ?? widget.item.stem;
                        }
                      });
                    },
                  ),
                ],
              ),
              if (!_editingText && totalBlanks > 0)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    EchoSecondaryButton(
                      label: '全部隐藏',
                      icon: Icons.visibility_off_outlined,
                      height: 34,
                      onPressed: revealedCount == 0
                          ? null
                          : () => setState(() => _revealedBlanks.clear()),
                    ),
                    EchoSecondaryButton(
                      label: '全部揭晓',
                      icon: Icons.visibility_outlined,
                      height: 34,
                      onPressed: revealedCount >= totalBlanks
                          ? null
                          : () => setState(() {
                                _revealedBlanks.addAll(
                                  List.generate(totalBlanks, (i) => i),
                                );
                              }),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 14),

          if (_editingText) ...[
            // Manual editor panel
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: pal.slateBg.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: pal.slateFg.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  Icon(Icons.tips_and_updates_outlined,
                      size: 16, color: pal.slateFg),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '用 {{关键词}} 包裹想挖空的词（也兼容 {{c1::关键词}}），LaTeX 公式请保持完整 \$...\$。',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: pal.slateFg,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _editorController,
              minLines: 5,
              maxLines: 12,
              style: TextStyle(
                fontSize: 14.5,
                color: pal.ink,
                height: 1.65,
              ),
              decoration: InputDecoration(
                hintText: '输入或编辑带 {{关键词}} 标记的文本…',
                filled: true,
                fillColor: pal.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: pal.border),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                EchoSecondaryButton(
                  label: '将选中词设为挖空',
                  icon: Icons.data_object_rounded,
                  height: 36,
                  onPressed: _wrapSelectionAsCloze,
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _editingText = false),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 6),
                EchoPrimaryButton(
                  label: '保存挖空',
                  icon: Icons.check_rounded,
                  height: 36,
                  loading: _savingText,
                  onPressed: _handleSaveManualCloze,
                ),
              ],
            ),
          ] else ...[
            // Progress bar & counter
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: pal.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        totalBlanks > 0
                            ? '已揭晓 $revealedCount / $totalBlanks 个考点'
                            : '尚未生成挖空考点',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: pal.ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const Spacer(),
                      if (totalBlanks > 0 && revealedCount == totalBlanks)
                        const EchoTag(
                          label: '全部揭晓',
                          tone: EchoTagTone.sage,
                          icon: Icons.check_circle_outline_rounded,
                        )
                      else if (totalBlanks > 0)
                        Text(
                          '点击任意胶囊切换显隐',
                          style: TextStyle(
                            fontSize: 12,
                            color: pal.inkMuted,
                          ),
                        ),
                    ],
                  ),
                  if (totalBlanks > 0) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 5,
                        backgroundColor: pal.surfaceMuted,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          revealedCount == totalBlanks
                              ? pal.sageFg
                              : pal.amberFg,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Interactive cloze reading card
            EchoSurface(
              padding: const EdgeInsets.all(18),
              child: totalBlanks == 0
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        EchoMathText(
                          widget.item.stem,
                          style: TextStyle(
                            fontSize: 15.5,
                            color: pal.ink,
                            height: 1.75,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: pal.surfaceMuted,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.auto_awesome_outlined,
                                  size: 16, color: pal.inkSecondary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '点击上方「智能一键挖空」自动提取 3–8 个核心考点（不破坏公式），或手动编辑。',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: pal.inkSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : _buildInteractiveClozeRichText(context, tokens),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInteractiveClozeRichText(
    BuildContext context,
    List<_ClozeToken> tokens,
  ) {
    final pal = EchoPalette.of(context);
    final baseStyle = TextStyle(
      fontSize: 16,
      color: pal.ink,
      height: 1.9,
      letterSpacing: 0.15,
    );

    final spans = <InlineSpan>[];
    for (final token in tokens) {
      if (!token.isBlank) {
        spans.addAll(_buildProseWithMathSpans(token.text, baseStyle));
      } else {
        final idx = token.blankIndex!;
        final revealed = _revealedBlanks.contains(idx);
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
              child: _ClozeBlankPill(
                index: idx + 1,
                answer: token.text,
                revealed: revealed,
                onTap: () {
                  setState(() {
                    if (revealed) {
                      _revealedBlanks.remove(idx);
                    } else {
                      _revealedBlanks.add(idx);
                    }
                  });
                },
              ),
            ),
          ),
        );
      }
    }

    return Text.rich(TextSpan(children: spans, style: baseStyle));
  }

  List<InlineSpan> _buildProseWithMathSpans(String raw, TextStyle baseStyle) {
    final segments = parseMathSegments(raw);
    final out = <InlineSpan>[];
    for (final seg in segments) {
      if (seg.isMath) {
        out.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: EchoFormulaView(
                seg.raw,
                style: baseStyle.copyWith(
                  fontSize: (baseStyle.fontSize ?? 16) * 1.02,
                ),
                displayMode: seg.isBlock,
              ),
            ),
          ),
        );
      } else {
        final cleanedProse = seg.content
            .replaceAll(RegExp(r'(^|\n)[ \t]*[\*\-][ \t]+'), r'$1• ')
            .replaceAll(RegExp(r'(^|\n)[ \t]*#{1,6}[ \t]+'), r'$1');
        final boldRe = RegExp(r'\*\*(.+?)\*\*');
        var cursor = 0;
        for (final m in boldRe.allMatches(cleanedProse)) {
          if (m.start > cursor) {
            out.add(TextSpan(
              text: cleanedProse.substring(cursor, m.start),
              style: baseStyle,
            ));
          }
          out.add(TextSpan(
            text: m.group(1),
            style: baseStyle.copyWith(fontWeight: FontWeight.w700),
          ));
          cursor = m.end;
        }
        if (cursor < cleanedProse.length) {
          out.add(TextSpan(
            text: cleanedProse.substring(cursor),
            style: baseStyle,
          ));
        }
      }
    }
    return out;
  }

  // ---- Tab 2: Image Occlusion ----

  Widget _buildImageOcclusionTab(BuildContext context) {
    final pal = EchoPalette.of(context);
    if (!_itemHasAnyImage) {
      return const SingleChildScrollView(
        padding: EdgeInsets.all(20),
        child: EchoEmptyState(
          icon: Icons.hide_image_outlined,
          title: '当前条目暂无关联原图',
          subtitle: '拍照或截图导入的题目和知识卡支持在此框选遮罩挖空图表节点；无图条目可在「文字挖空背诵」中练习。',
        ),
      );
    }

    final totalMasks = _rects.length;
    final revealedMasks =
        _rects.where((r) => _revealedRectIds.contains(r.id)).length;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Mode switcher: 编辑遮罩 vs 背图自测
          Row(
            children: [
              Expanded(
                child: EchoSegmentedControl<bool>(
                  compact: true,
                  items: const [
                    (true, '编辑遮罩'),
                    (false, '背图自测'),
                  ],
                  selected: _isEditMaskMode,
                  onChanged: (editMode) => setState(() {
                    _isEditMaskMode = editMode;
                    _dragStartNorm = null;
                    _dragCurrentNorm = null;
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Context-specific toolbar
          if (_isEditMaskMode)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '已框选 ${_rects.length} 个遮罩（直接在图上拖拽绘制）',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: pal.inkSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    EchoSecondaryButton(
                      label: '撤销',
                      icon: Icons.undo_rounded,
                      height: 34,
                      onPressed: _undoStack.isEmpty ? null : _undoRects,
                    ),
                    EchoSecondaryButton(
                      label: '清空',
                      icon: Icons.delete_sweep_outlined,
                      height: 34,
                      onPressed: _rects.isEmpty ? null : _clearRects,
                    ),
                    EchoPrimaryButton(
                      label: '保存遮罩',
                      icon: Icons.save_outlined,
                      height: 34,
                      loading: _savingRects,
                      onPressed: _saveOcclusionRects,
                    ),
                  ],
                ),
              ],
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  totalMasks > 0
                      ? '已揭晓 $revealedMasks / $totalMasks 个遮罩（点击色块切换显隐）'
                      : '暂未绘制遮罩',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: pal.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (totalMasks > 0)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      EchoSecondaryButton(
                        label: '全部遮住',
                        icon: Icons.visibility_off_outlined,
                        height: 34,
                        onPressed: revealedMasks == 0
                            ? null
                            : () => setState(() => _revealedRectIds.clear()),
                      ),
                      EchoSecondaryButton(
                        label: '全部揭晓',
                        icon: Icons.visibility_outlined,
                        height: 34,
                        onPressed: revealedMasks >= totalMasks
                            ? null
                            : () => setState(() {
                                  _revealedRectIds
                                      .addAll(_rects.map((r) => r.id));
                                }),
                      ),
                    ],
                  )
                else
                  EchoPrimaryButton(
                    label: '去添加遮罩',
                    icon: Icons.crop_free_rounded,
                    height: 34,
                    onPressed: () => setState(() => _isEditMaskMode = true),
                  ),
              ],
            ),
          const SizedBox(height: 12),

          // Interactive Image + Occlusion Canvas
          EchoSurface(
            padding: const EdgeInsets.all(10),
            child: _buildImageCanvas(context),
          ),
        ],
      ),
    );
  }

  Widget _buildImageCanvas(BuildContext context) {
    final pal = EchoPalette.of(context);
    if (_loadingImage) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 64),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_imageError != null || _imageBytes == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
        child: Column(
          children: [
            Icon(Icons.broken_image_outlined, size: 32, color: pal.inkMuted),
            const SizedBox(height: 8),
            Text(
              _imageError ?? '无法加载原图',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: pal.inkSecondary),
            ),
            const SizedBox(height: 12),
            EchoSecondaryButton(
              label: '重新加载',
              icon: Icons.refresh_rounded,
              height: 34,
              onPressed: _loadSourceImage,
            ),
          ],
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: AspectRatio(
          aspectRatio: _imageAspectRatio,
          child: LayoutBuilder(
            builder: (ctx, constraints) {
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;

              Offset toNorm(Offset local) => Offset(
                    (local.dx / width).clamp(0.0, 1.0),
                    (local.dy / height).clamp(0.0, 1.0),
                  );

              Widget stack = Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      _imageBytes!,
                      fit: BoxFit.fill,
                      gaplessPlayback: true,
                    ),
                  ),
                  // Rendered occlusion boxes
                  for (var i = 0; i < _rects.length; i++)
                    _buildOcclusionBox(
                      context,
                      rect: _rects[i],
                      index: i + 1,
                      canvasWidth: width,
                      canvasHeight: height,
                    ),
                  // Live drawing preview box
                  if (_isEditMaskMode &&
                      _dragStartNorm != null &&
                      _dragCurrentNorm != null)
                    _buildDraftPreviewBox(
                      context,
                      start: _dragStartNorm!,
                      current: _dragCurrentNorm!,
                      canvasWidth: width,
                      canvasHeight: height,
                    ),
                ],
              );

              if (!_isEditMaskMode) {
                return stack;
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (details) {
                  final n = toNorm(details.localPosition);
                  setState(() {
                    _dragStartNorm = n;
                    _dragCurrentNorm = n;
                  });
                },
                onPanUpdate: (details) {
                  if (_dragStartNorm == null) return;
                  setState(() {
                    _dragCurrentNorm = toNorm(details.localPosition);
                  });
                },
                onPanEnd: (_) {
                  final s = _dragStartNorm;
                  final e = _dragCurrentNorm;
                  if (s != null && e != null) {
                    final left = math.min(s.dx, e.dx).clamp(0.0, 1.0);
                    final top = math.min(s.dy, e.dy).clamp(0.0, 1.0);
                    final right = math.max(s.dx, e.dx).clamp(0.0, 1.0);
                    final bottom = math.max(s.dy, e.dy).clamp(0.0, 1.0);
                    final w = right - left;
                    final h = bottom - top;
                    if (w >= 0.025 && h >= 0.025) {
                      _pushUndoSnapshot();
                      _rects = [
                        ..._rects,
                        _OcclusionRect(
                          id: _uuid.v4().substring(0, 8),
                          x: left,
                          y: top,
                          w: w,
                          h: h,
                        ),
                      ];
                    }
                  }
                  setState(() {
                    _dragStartNorm = null;
                    _dragCurrentNorm = null;
                  });
                },
                onPanCancel: () => setState(() {
                  _dragStartNorm = null;
                  _dragCurrentNorm = null;
                }),
                child: stack,
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDraftPreviewBox(
    BuildContext context, {
    required Offset start,
    required Offset current,
    required double canvasWidth,
    required double canvasHeight,
  }) {
    final pal = EchoPalette.of(context);
    final left = math.min(start.dx, current.dx) * canvasWidth;
    final top = math.min(start.dy, current.dy) * canvasHeight;
    final w = (start.dx - current.dx).abs() * canvasWidth;
    final h = (start.dy - current.dy).abs() * canvasHeight;
    return Positioned(
      left: left,
      top: top,
      width: w,
      height: h,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: pal.amberFg.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: pal.amberFg, width: 1.8),
          ),
        ),
      ),
    );
  }

  Widget _buildOcclusionBox(
    BuildContext context, {
    required _OcclusionRect rect,
    required int index,
    required double canvasWidth,
    required double canvasHeight,
  }) {
    final pal = EchoPalette.of(context);
    final left = rect.x * canvasWidth;
    final top = rect.y * canvasHeight;
    final boxW = math.max(24.0, rect.w * canvasWidth);
    final boxH = math.max(22.0, rect.h * canvasHeight);

    if (_isEditMaskMode) {
      return Positioned(
        left: left,
        top: top,
        width: boxW,
        height: boxH,
        child: Container(
          decoration: BoxDecoration(
            color: pal.amberFg.withValues(alpha: 0.30),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: pal.amberFg, width: 1.6),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 3,
                top: 3,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: pal.ink,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '$index',
                    style: TextStyle(
                      color: pal.ctaFg,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              Positioned(
                right: -6,
                top: -6,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _deleteRect(rect.id),
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: pal.terracottaFg,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.2),
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Study / Quiz mode ("背图自测")
    final revealed = _revealedRectIds.contains(rect.id);
    return Positioned(
      left: left,
      top: top,
      width: boxW,
      height: boxH,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          setState(() {
            if (revealed) {
              _revealedRectIds.remove(rect.id);
            } else {
              _revealedRectIds.add(rect.id);
            }
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: revealed
                ? pal.sageBg.withValues(alpha: 0.16)
                : pal.playerCardBg.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: revealed ? pal.sageFg : pal.slateFg.withValues(alpha: 0.8),
              width: revealed ? 1.5 : 1.2,
            ),
          ),
          child: revealed
              ? Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    margin: const EdgeInsets.all(2),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: pal.sageFg,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      '$index',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                )
              : Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '$index',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                          if (rect.label != null &&
                              rect.label!.trim().isNotEmpty) ...[
                            const SizedBox(width: 5),
                            Text(
                              rect.label!,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Interactive inline cloze blank pill with smooth reveal/hide animation.
class _ClozeBlankPill extends StatelessWidget {
  final int index;
  final String answer;
  final bool revealed;
  final VoidCallback onTap;

  const _ClozeBlankPill({
    required this.index,
    required this.answer,
    required this.revealed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final hiddenDots = '•' * answer.length.clamp(3, 6);

    return EchoPressable(
      onTap: onTap,
      pressedScale: 0.95,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: revealed ? pal.amberBg : pal.slateBg,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: revealed
                ? pal.amberFg.withValues(alpha: 0.45)
                : pal.slateFg.withValues(alpha: 0.35),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
              decoration: BoxDecoration(
                color: revealed
                    ? pal.amberFg.withValues(alpha: 0.16)
                    : pal.slateFg.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '$index',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: revealed ? pal.amberFg : pal.slateFg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (revealed)
              containsMathFormula(answer)
                  ? EchoMathText(
                      answer,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: pal.amberFg,
                      ),
                    )
                  : Text(
                      answer,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: pal.amberFg,
                      ),
                    )
            else
              Text(
                hiddenDots,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.4,
                  color: pal.slateFg,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
