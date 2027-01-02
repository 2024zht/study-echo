import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/network/ink_eraser_api.dart';
import 'package:studyecho_app/core/ui/echo_math_text.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:uuid/uuid.dart';

/// Opens a full-screen zoomable lightbox showing the cropped question (with 1-tap toggle to full page & ink eraser).
Future<void> showSourceImageLightbox(
  BuildContext context,
  WidgetRef ref,
  StudyItemModel item, {
  bool initialFull = false,
  bool initialClean = false,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.88),
    builder: (_) => _SourceImageLightboxDialog(
      parentRef: ref,
      item: item,
      initialFull: initialFull,
      initialClean: initialClean,
    ),
  );
}

/// Opens the hybrid proofing & editing dialog:
/// - Plain text (title, subject, stem text, options, answer, explanation, note): direct manual edit.
/// - Math formulas (`$...$` / `$$...$$`): rendered visually with one-tap plain-Chinese "AI 改公式".
Future<void> showItemProofingEditor(
  BuildContext context,
  WidgetRef ref,
  StudyItemModel item,
) {
  final isWide = MediaQuery.sizeOf(context).width >= 680;
  if (isWide) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780, maxHeight: 760),
          child: _ItemProofingEditorView(item: item, parentRef: ref),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.92,
        child: _ItemProofingEditorView(item: item, parentRef: ref),
      ),
    ),
  );
}

class _ItemProofingEditorView extends StatefulWidget {
  final StudyItemModel item;
  final WidgetRef parentRef;

  const _ItemProofingEditorView({
    required this.item,
    required this.parentRef,
  });

  @override
  State<_ItemProofingEditorView> createState() =>
      _ItemProofingEditorViewState();
}

class _ItemProofingEditorViewState extends State<_ItemProofingEditorView> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subjectCtrl;
  late final TextEditingController _tagInputCtrl;
  late final TextEditingController _stemRawCtrl;
  late final TextEditingController _ansCtrl;
  late final TextEditingController _explCtrl;
  late final TextEditingController _noteCtrl;

  late String _itemType;
  late String? _questionType;
  late List<String> _tags;
  late List<TextEditingController> _optionCtrls;
  bool _alsoAddToMistakes = false;

  static const _presetSubjects = [
    '高等数学',
    '线性代数',
    '概率论与数理统计',
    '408',
    '毛概',
    '马原',
    '英语',
  ];

  static const _subjectTagSuggestions = <String, List<String>>{
    '高等数学': [
      '函数极限',
      '数列极限',
      '微分方程',
      '偏导数应用',
      '多元函数可微性',
      '定积分应用',
      '级数敛散性',
      '曲线积分',
    ],
    '线性代数': [
      '行列式',
      '矩阵运算',
      '特征值与特征向量',
      '向量组线性相关性',
      '二次型',
    ],
    '概率论与数理统计': [
      '事件概率',
      '指数分布',
      '独立性与相关性',
      '数字特征',
      '假设检验',
      '参数估计',
    ],
    '408': [
      '超标量流水线',
      '主存与控存',
      '多总线结构',
      '二叉树',
      '进程与线程',
      'TCP/IP',
    ],
    '毛概': ['新民主主义革命', '社会主义改造', '全面从严治党'],
    '马原': ['认识论', '唯物辩证法', '政治经济学'],
  };

  // Segmented stem editor controllers (plain text segments only, formulas kept intact!)
  List<MathSegment> _stemSegments = const [];
  final Map<int, TextEditingController> _plainSegCtrls = {};
  bool _showRawStemSource = false;
  bool _editingExplManually = false;
  bool _editingAnsManually = false;
  final Set<int> _manualEditOptionIndices = {};
  bool _showSourceImage = true;
  bool _saving = false;

  bool get _hasSourceImage {
    final local = widget.item.localImagePath;
    if (local != null && File(local).existsSync()) return true;
    return widget.item.sourceAssetId != null &&
        widget.item.sourceAssetId!.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    final it = widget.item;
    _itemType = it.itemType;
    _questionType = it.questionType;
    _tags = [...it.tags];
    _titleCtrl = TextEditingController(text: it.title ?? '');
    _subjectCtrl = TextEditingController(text: it.subject ?? '');
    _tagInputCtrl = TextEditingController();
    _stemRawCtrl = TextEditingController(text: it.stem);
    _ansCtrl = TextEditingController(text: it.confirmedAnswer ?? '');
    _explCtrl = TextEditingController(text: it.explanation ?? '');
    _noteCtrl = TextEditingController(text: it.personalNote ?? '');
    _optionCtrls = [
      for (final opt in it.options) TextEditingController(text: opt),
    ];
    _rebuildStemSegments(it.stem);
  }

  void _rebuildStemSegments(String stem) {
    for (final c in _plainSegCtrls.values) {
      c.dispose();
    }
    _plainSegCtrls.clear();
    _stemSegments = parseMathSegments(stem);
    for (var i = 0; i < _stemSegments.length; i++) {
      if (!_stemSegments[i].isMath) {
        _plainSegCtrls[i] = TextEditingController(text: _stemSegments[i].raw);
      }
    }
  }

  /// Syncs segmented plain-text edits back into `_stemRawCtrl`.
  String _composeStemFromSegments() {
    if (_showRawStemSource || !_stemSegments.any((s) => s.isMath)) {
      return _stemRawCtrl.text;
    }
    final buf = StringBuffer();
    for (var i = 0; i < _stemSegments.length; i++) {
      final seg = _stemSegments[i];
      if (seg.isMath) {
        buf.write(seg.raw);
      } else {
        buf.write(_plainSegCtrls[i]?.text ?? seg.raw);
      }
    }
    return buf.toString();
  }

  void _syncFromSegmentsToRaw() {
    final composed = _composeStemFromSegments();
    if (_stemRawCtrl.text != composed) {
      _stemRawCtrl.text = composed;
    }
    setState(() {});
  }

  void _applyNewStem(String newStem) {
    _stemRawCtrl.text = newStem;
    _rebuildStemSegments(newStem);
    setState(() {});
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subjectCtrl.dispose();
    _tagInputCtrl.dispose();
    _stemRawCtrl.dispose();
    _ansCtrl.dispose();
    _explCtrl.dispose();
    _noteCtrl.dispose();
    for (final c in _optionCtrls) {
      c.dispose();
    }
    for (final c in _plainSegCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _openAiFormulaHelper({
    required String field,
    required String currentText,
    required ValueChanged<String> onAccepted,
    int? optionIndex,
    String? targetFormula,
    String? fieldLabel,
  }) async {
    final store = widget.parentRef.read(studyStoreProvider);
    if (!store.isOnlineSession) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('AI 修改公式需要联网登录后端服务。')),
      );
      return;
    }

    final revised = await showDialog<String>(
      context: context,
      builder: (_) => _AiFormulaRevisionDialog(
        parentRef: widget.parentRef,
        itemId: widget.item.id,
        field: field,
        fieldLabel: fieldLabel ?? _fieldTitle(field, optionIndex),
        optionIndex: optionIndex,
        currentText: currentText,
        targetFormula: targetFormula,
        hasSourceImage: _hasSourceImage,
      ),
    );
    if (revised != null && mounted) {
      onAccepted(revised);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('公式已更新到编辑区，记得点击右下角「保存校对」。')),
      );
    }
  }

  String _fieldTitle(String field, int? optionIndex) {
    return switch (field) {
      'stem' => '题干公式',
      'options' =>
        '选项 ${optionIndex != null ? String.fromCharCode(65 + optionIndex) : ''} 公式',
      'explanation' => '解析公式',
      'confirmed_answer' => '答案公式',
      _ => '公式',
    };
  }

  void _addTag(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^#+'), '').trim();
    if (cleaned.isEmpty || _tags.contains(cleaned)) return;
    setState(() {
      _tags = [..._tags, cleaned];
      _tagInputCtrl.clear();
    });
  }

  void _removeTag(String tag) {
    setState(() {
      _tags = _tags.where((t) => t != tag).toList();
    });
  }

  void _addOption() {
    final letter = String.fromCharCode(65 + _optionCtrls.length);
    setState(() {
      _optionCtrls.add(TextEditingController(text: '$letter. '));
    });
  }

  void _removeOption(int index) {
    setState(() {
      final ctrl = _optionCtrls.removeAt(index);
      ctrl.dispose();
    });
  }

  void _splitIntoTwo() {
    final txt = _composeStemFromSegments().trim();
    final mid = txt.length ~/ 2;
    final part1 = txt.isEmpty ? '拆分第 1 题' : txt.substring(0, mid);
    final part2 = txt.isEmpty ? '拆分第 2 题' : txt.substring(mid);
    final notifier = widget.parentRef.read(studyStoreProvider.notifier);
    notifier.updateItem(
      widget.item.copyWith(
        stem: part1,
        title: '${widget.item.title ?? '题目'} (1)',
      ),
    );
    notifier.addItem(
      StudyItemModel(
        id: 'split-${const Uuid().v4()}',
        itemType: widget.item.itemType,
        sourceAssetId: widget.item.sourceAssetId,
        localImagePath: widget.item.localImagePath,
        sourceStatus: widget.item.sourceStatus,
        title: '${widget.item.title ?? '题目'} (2)',
        stem: part2,
        subject: widget.item.subject,
        reviewState: 'needs_review',
      ),
    );
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已拆分为 2 条独立内容，均保留原图入口。')),
    );
  }

  Future<void> _confirmAndDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条内容？'),
        content: Text('确定删除「${widget.item.title ?? '未命名条目'}」吗？删除后将从待校对/题库中移除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          EchoPrimaryButton(
            label: '确认删除',
            height: 36,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.parentRef
        .read(studyStoreProvider.notifier)
        .deleteItem(widget.item.id);
    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已删除该条目。')),
      );
    }
  }

  Future<void> _saveChanges() async {
    final stemText = _composeStemFromSegments().trim();
    if (stemText.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('题干不能为空')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final title = _titleCtrl.text.trim();
      final subject = _subjectCtrl.text.trim();
      final confirmed = _ansCtrl.text.trim();
      final explanation = _explCtrl.text.trim();
      final note = _noteCtrl.text.trim();
      final options = _itemType == 'knowledge_card'
          ? const <String>[]
          : _optionCtrls
              .map((c) => c.text.trim())
              .where((s) => s.isNotEmpty)
              .toList();

      final updated = widget.item.copyWith(
        itemType: _itemType,
        title: title.isEmpty ? widget.item.title : title,
        subject: subject.isEmpty ? widget.item.subject : subject,
        questionType: _itemType == 'knowledge_card' ? null : _questionType,
        stem: stemText,
        options: options,
        tags: _tags,
        confirmedAnswer: confirmed.isEmpty ? null : confirmed,
        clearConfirmedAnswer: confirmed.isEmpty,
        explanation: explanation.isEmpty ? null : explanation,
        personalNote: note.isEmpty ? null : note,
        reviewState: 'ready',
        contentVersion: widget.item.contentVersion + 1,
        version: widget.item.version + 1,
      );

      final notifier = widget.parentRef.read(studyStoreProvider.notifier);
      notifier.updateItem(updated);

      // Also directly PATCH online so options/explanation/title/tags persist immediately
      final store = widget.parentRef.read(studyStoreProvider);
      if (store.isOnlineSession &&
          !widget.item.id.startsWith('cap-') &&
          !widget.item.id.startsWith('txt-') &&
          !widget.item.id.startsWith('split-')) {
        try {
          await notifier.apiClient.patchItem(widget.item.id, {
            'item_type': _itemType,
            'title': title.isEmpty ? null : title,
            'subject': subject.isEmpty ? null : subject,
            'question_type':
                _itemType == 'knowledge_card' ? null : _questionType,
            'stem': stemText,
            'options': options,
            'tags': _tags,
            'confirmed_answer': confirmed.isEmpty ? null : confirmed,
            'explanation': explanation.isEmpty ? null : explanation,
            'personal_note': note.isEmpty ? null : note,
            'review_state': 'ready',
          });
        } catch (_) {
          // Local outbox sync still holds the edit cleanly.
        }
      }

      if (_alsoAddToMistakes && _itemType == 'question') {
        await notifier.addItemToMistakeBook(updated);
      }

      if (mounted) {
        final dest = _itemType == 'knowledge_card'
            ? '「资料库 → 知识卡」'
            : (_alsoAddToMistakes
                ? '「资料库 → 题库」并已加入「错题本」'
                : '「资料库 → 题库」');
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已保存到 $dest')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final currentStem = _composeStemFromSegments();
    final stemHasMath = _stemSegments.any((s) => s.isMath);

    return Scaffold(
      backgroundColor: pal.canvas,
      body: Column(
        children: [
          // Top chrome
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
            decoration: BoxDecoration(
              color: pal.surface,
              border: Border(bottom: BorderSide(color: pal.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '校对与编辑',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: pal.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '普通文字可直接手动改 · 数学公式点「AI 改公式」用大白话修改',
                        style: TextStyle(fontSize: 12, color: pal.inkSecondary),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _splitIntoTwo,
                  child: const Text('拆分为两题'),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: pal.inkSecondary),
                  tooltip: '关闭',
                ),
              ],
            ),
          ),

          // Scrollable editor body
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Cropped question image reference (works online via /crop-image AND offline via local file)
                  if (_hasSourceImage) ...[
                    _SourceCropPreviewCard(
                      parentRef: widget.parentRef,
                      item: widget.item,
                      expanded: _showSourceImage,
                      onToggleExpanded: () => setState(
                        () => _showSourceImage = !_showSourceImage,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Uncertain spans reminder
                  if (widget.item.uncertainSpans.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(11),
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: pal.amberBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border(
                          left: BorderSide(color: pal.amberFg, width: 3),
                        ),
                      ),
                      child: Text(
                        '存疑提示：请重点核对否定词/公式 → ${widget.item.uncertainSpans.map((e) => e.text).join('、')}',
                        style: TextStyle(color: pal.amberFg, fontSize: 12.5),
                      ),
                    ),

                  // Live WYSIWYG preview card
                  EchoSurface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const EchoTag(
                              label: '排版预览',
                              tone: EchoTagTone.slate,
                            ),
                            const SizedBox(width: 8),
                            if (_subjectCtrl.text.trim().isNotEmpty)
                              EchoTag(
                                label: _subjectCtrl.text.trim(),
                                tone: EchoTagTone.neutral,
                              ),
                            const Spacer(),
                            if (stemHasMath)
                              Text(
                                '含 ${extractMathFormulas(currentStem).length} 处公式',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: pal.inkMuted,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        EchoMathText(
                          currentStem.isEmpty ? '（题干为空）' : currentStem,
                          style: TextStyle(
                            fontSize: 15,
                            color: pal.ink,
                            height: 1.65,
                          ),
                        ),
                        if (_itemType != 'knowledge_card' &&
                            _optionCtrls.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          for (final c in _optionCtrls)
                            if (c.text.trim().isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 5),
                                child: EchoMathText(
                                  normalizeAnswerForMath(c.text.trim()),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: pal.inkSecondary,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Basic metadata row (AI-detected subject + manual calibration)
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _titleCtrl,
                          decoration: const InputDecoration(
                            labelText: '标题（手动修改）',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _subjectCtrl,
                          decoration: const InputDecoration(
                            labelText: '学科（AI 生成·可校准）',
                            hintText: '高等数学 / 408',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final subj in _presetSubjects)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: _TypeChip(
                              label: subj,
                              selected: _subjectCtrl.text.trim() == subj,
                              onTap: () => setState(() {
                                _subjectCtrl.text = subj;
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // AI Knowledge-point tags calibration section
                  Text(
                    '知识点标签（AI 生成 · 可增删修改）',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: pal.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_tags.isNotEmpty) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in _tags)
                          Container(
                            padding: const EdgeInsets.fromLTRB(9, 4, 5, 4),
                            decoration: BoxDecoration(
                              color: pal.slateBg,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '#$t',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: pal.slateFg,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                GestureDetector(
                                  onTap: () => _removeTag(t),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: pal.slateFg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _tagInputCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: '输入自定义标签（如 函数极限、微分方程）后点添加',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 9,
                            ),
                          ),
                          onSubmitted: _addTag,
                        ),
                      ),
                      const SizedBox(width: 8),
                      EchoSecondaryButton(
                        label: '+ 添加标签',
                        height: 36,
                        onPressed: () => _addTag(_tagInputCtrl.text),
                      ),
                    ],
                  ),
                  if ((_subjectTagSuggestions[_subjectCtrl.text.trim()] ??
                          const <String>[])
                      .isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        for (final sug in _subjectTagSuggestions[
                            _subjectCtrl.text.trim()]!)
                          if (!_tags.contains(sug))
                            EchoPressable(
                              onTap: () => _addTag(sug),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: pal.surfaceMuted,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(color: pal.border),
                                ),
                                child: Text(
                                  '+ $sug',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: pal.inkSecondary,
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 12),

                  // Type selector pills
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final entry in const [
                        ('question', 'single', '单选题'),
                        ('question', 'multi', '多选题'),
                        ('question', 'judge', '判断题'),
                        ('question', 'short_answer', '解答/填空'),
                        ('knowledge_card', null, '知识卡片'),
                      ])
                        _TypeChip(
                          label: entry.$3,
                          selected: _itemType == entry.$1 &&
                              (_itemType == 'knowledge_card' ||
                                  _questionType == entry.$2),
                          onTap: () => setState(() {
                            _itemType = entry.$1;
                            _questionType = entry.$2;
                          }),
                        ),
                    ],
                  ),

                  const SizedBox(height: 18),

                  // Stem section: hybrid plain-text + rendered formula blocks
                  Row(
                    children: [
                      Text(
                        '题干 / 正文编辑',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: pal.ink,
                        ),
                      ),
                      const Spacer(),
                      EchoSecondaryButton(
                        label: stemHasMath ? 'AI 整体改公式' : 'AI 插入公式',
                        icon: Icons.auto_awesome_rounded,
                        height: 30,
                        onPressed: () => _openAiFormulaHelper(
                          field: 'stem',
                          currentText: _composeStemFromSegments(),
                          onAccepted: _applyNewStem,
                        ),
                      ),
                      if (stemHasMath) ...[
                        const SizedBox(width: 6),
                        TextButton(
                          onPressed: () {
                            if (!_showRawStemSource) {
                              _stemRawCtrl.text = _composeStemFromSegments();
                            } else {
                              _rebuildStemSegments(_stemRawCtrl.text);
                            }
                            setState(
                              () => _showRawStemSource = !_showRawStemSource,
                            );
                          },
                          child: Text(
                            _showRawStemSource ? '返回分段模式' : '查看源码',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),

                  if (!stemHasMath || _showRawStemSource)
                    TextField(
                      controller: _stemRawCtrl,
                      maxLines: 5,
                      decoration: InputDecoration(
                        hintText: '直接修改文字内容…',
                        helperText: _showRawStemSource
                            ? '高级模式：可直接修改含 \$...\$ 的原文，或切回分段模式由 AI 修改公式'
                            : '纯文字可直接编辑，如需数学公式请点右上角「AI 插入公式」',
                      ),
                      onChanged: (_) => setState(() {}),
                    )
                  else
                    _buildSegmentedStemEditor(pal),

                  // Options section
                  if (_itemType != 'knowledge_card') ...[
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Text(
                          '选项（文字直接改 · 公式点 AI）',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: pal.ink,
                          ),
                        ),
                        const Spacer(),
                        EchoSecondaryButton(
                          label: '+ 添加选项',
                          height: 30,
                          onPressed: _addOption,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_optionCtrls.isEmpty)
                      Text(
                        '当前为无选项题（填空/解答/简答），如需选项可点右上角添加。',
                        style: TextStyle(fontSize: 12.5, color: pal.inkMuted),
                      ),
                    for (var i = 0; i < _optionCtrls.length; i++)
                      _buildOptionEditorRow(i, pal),
                  ],

                  const SizedBox(height: 18),

                  // Answer confirmation section
                  if (widget.item.aiSuggestedAnswer != null &&
                      _ansCtrl.text.trim().isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: pal.slateBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Text(
                                  'AI 建议答案：',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: pal.slateFg,
                                  ),
                                ),
                                Flexible(
                                  child: EchoMathText(
                                    normalizeAnswerForMath(
                                      widget.item.aiSuggestedAnswer!,
                                    ),
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: pal.slateFg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          EchoSecondaryButton(
                            label: '采纳并确认',
                            height: 30,
                            onPressed: () => setState(() {
                              _ansCtrl.text = normalizeAnswerForMath(
                                widget.item.aiSuggestedAnswer!,
                              );
                              _editingAnsManually = false;
                            }),
                          ),
                        ],
                      ),
                    ),

                  Row(
                    children: [
                      Text(
                        '已确认标准答案',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: pal.ink,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '（留空则不自动判分）',
                        style: TextStyle(fontSize: 11.5, color: pal.inkMuted),
                      ),
                      const Spacer(),
                      if (_ansCtrl.text.trim().isNotEmpty &&
                          containsAnyMath(_ansCtrl.text)) ...[
                        TextButton(
                          onPressed: () => setState(
                            () => _editingAnsManually = !_editingAnsManually,
                          ),
                          child: Text(
                            _editingAnsManually ? '完成手动修改' : '手动修改',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      EchoSecondaryButton(
                        label: 'AI 改公式',
                        icon: Icons.auto_awesome_rounded,
                        height: 28,
                        onPressed: () => _openAiFormulaHelper(
                          field: 'confirmed_answer',
                          currentText: _ansCtrl.text,
                          onAccepted: (v) => setState(() {
                            _ansCtrl.text = normalizeAnswerForMath(v);
                            _editingAnsManually = false;
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_ansCtrl.text.trim().isNotEmpty &&
                      containsAnyMath(_ansCtrl.text) &&
                      !_editingAnsManually)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: pal.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: pal.border),
                      ),
                      child: EchoMathText(
                        normalizeAnswerForMath(_ansCtrl.text),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: pal.ink,
                        ),
                      ),
                    )
                  else
                    TextField(
                      controller: _ansCtrl,
                      decoration: const InputDecoration(
                        hintText: '如 A / ABD / 1/3（含公式可直接点右上角 AI 改公式）',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),

                  const SizedBox(height: 14),

                  // Explanation section: show ONLY clean rendered view when formulas exist;
                  // no raw `$...$` markdown box unless user explicitly taps "手动修改".
                  Row(
                    children: [
                      Text(
                        '解析',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: pal.ink,
                        ),
                      ),
                      const Spacer(),
                      if (_explCtrl.text.trim().isNotEmpty &&
                          containsMathFormula(_explCtrl.text)) ...[
                        TextButton(
                          onPressed: () => setState(
                            () =>
                                _editingExplManually = !_editingExplManually,
                          ),
                          child: Text(
                            _editingExplManually ? '完成手动修改' : '手动修改',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      EchoSecondaryButton(
                        label: 'AI 改解析公式',
                        icon: Icons.auto_awesome_rounded,
                        height: 28,
                        onPressed: () => _openAiFormulaHelper(
                          field: 'explanation',
                          currentText: _explCtrl.text,
                          onAccepted: (v) => setState(() => _explCtrl.text = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_explCtrl.text.trim().isNotEmpty &&
                      containsMathFormula(_explCtrl.text) &&
                      !_editingExplManually)
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: pal.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: pal.border),
                      ),
                      child: EchoMathText(
                        _explCtrl.text,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: pal.ink,
                          height: 1.6,
                        ),
                      ),
                    )
                  else
                    TextField(
                      controller: _explCtrl,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        hintText: '补充或修改解题思路…',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),

                  const SizedBox(height: 14),
                  TextField(
                    controller: _noteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: '个人笔记（可选）',
                      hintText: '记录易错点、口诀或复习提醒',
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Sticky bottom save bar
          Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
            decoration: BoxDecoration(
              color: pal.surface,
              border: Border(top: BorderSide(color: pal.border)),
            ),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: _saving ? null : _confirmAndDelete,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 17,
                    color: pal.terracottaFg,
                  ),
                  label: Text(
                    '删除',
                    style: TextStyle(color: pal.terracottaFg),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                if (_itemType == 'question') ...[
                  const SizedBox(width: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(
                      () => _alsoAddToMistakes = !_alsoAddToMistakes,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: Checkbox(
                              value: _alsoAddToMistakes,
                              onChanged: (v) => setState(
                                () => _alsoAddToMistakes = v ?? false,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '同时加入错题本',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: pal.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                EchoPrimaryButton(
                  label: _itemType == 'knowledge_card'
                      ? '保存到知识卡'
                      : '保存到题库',
                  icon: Icons.check_rounded,
                  height: 40,
                  loading: _saving,
                  onPressed: _saveChanges,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Renders stem as alternating manual plain-text boxes and visual formula cards
  /// so students never have to look at or edit raw LaTeX syntax.
  Widget _buildSegmentedStemEditor(EchoPalette pal) {
    final formulaCounter = <int, int>{};
    var idx = 0;
    for (var i = 0; i < _stemSegments.length; i++) {
      if (_stemSegments[i].isMath) {
        idx++;
        formulaCounter[i] = idx;
      }
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < _stemSegments.length; i++)
            if (_stemSegments[i].isMath)
              Container(
                margin: const EdgeInsets.symmetric(vertical: 5),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: pal.slateBg.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: pal.slateFg.withValues(alpha: 0.22),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: pal.surface,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '公式 ${formulaCounter[i]}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: pal.slateFg,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: EchoFormulaView(
                        _stemSegments[i].raw,
                        displayMode: _stemSegments[i].isBlock,
                        style: TextStyle(fontSize: 15, color: pal.ink),
                      ),
                    ),
                    const SizedBox(width: 8),
                    EchoPressable(
                      onTap: () => _openAiFormulaHelper(
                        field: 'stem',
                        fieldLabel: '题干 · 公式 ${formulaCounter[i]}',
                        currentText: _composeStemFromSegments(),
                        targetFormula: _stemSegments[i].raw,
                        onAccepted: _applyNewStem,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: pal.ctaBg,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 13,
                              color: pal.ctaFg,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'AI 改公式',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: pal.ctaFg,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: TextField(
                  controller: _plainSegCtrls[i],
                  maxLines: null,
                  style: TextStyle(fontSize: 14, color: pal.ink),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: pal.canvas,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    hintText: '手动修改普通文字…',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: pal.border),
                    ),
                  ),
                  onChanged: (_) => _syncFromSegmentsToRaw(),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildOptionEditorRow(int index, EchoPalette pal) {
    final ctrl = _optionCtrls[index];
    final hasMath = containsAnyMath(ctrl.text);
    final formulas =
        hasMath ? extractMathFormulas(normalizeAnswerForMath(ctrl.text)) : const <MathSegment>[];
    final manualEditing = !hasMath || _manualEditOptionIndices.contains(index);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: manualEditing
                ? TextField(
                    controller: ctrl,
                    maxLines: null,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '选项 ${String.fromCharCode(65 + index)}',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  )
                : EchoMathText(
                    normalizeAnswerForMath(ctrl.text),
                    style: TextStyle(fontSize: 14, color: pal.ink, height: 1.45),
                  ),
          ),
          const SizedBox(width: 6),
          if (hasMath)
            IconButton(
              icon: Icon(
                manualEditing ? Icons.check_rounded : Icons.edit_outlined,
                size: 17,
                color: pal.inkSecondary,
              ),
              visualDensity: VisualDensity.compact,
              tooltip: manualEditing ? '返回公式视图' : '手动修改',
              onPressed: () => setState(() {
                if (_manualEditOptionIndices.contains(index)) {
                  _manualEditOptionIndices.remove(index);
                } else {
                  _manualEditOptionIndices.add(index);
                }
              }),
            ),
          EchoPressable(
            onTap: () => _openAiFormulaHelper(
              field: 'options',
              optionIndex: index,
              currentText: ctrl.text,
              targetFormula: formulas.isNotEmpty ? formulas.first.raw : null,
              onAccepted: (v) => setState(() => ctrl.text = v),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 7,
              ),
              decoration: BoxDecoration(
                color: hasMath ? pal.slateBg : pal.surfaceMuted,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 13,
                    color: hasMath ? pal.slateFg : pal.inkSecondary,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    'AI 改公式',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: hasMath ? pal.slateFg : pal.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.close_rounded,
              size: 17,
              color: pal.inkMuted,
            ),
            visualDensity: VisualDensity.compact,
            tooltip: '删除选项',
            onPressed: () => _removeOption(index),
          ),
        ],
      ),
    );
  }
}

class _TypeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TypeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return EchoPressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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

/// Natural-language AI Formula Editor Dialog:
/// Students describe what to change in plain Chinese — zero LaTeX knowledge required!
class _AiFormulaRevisionDialog extends StatefulWidget {
  final WidgetRef parentRef;
  final String itemId;
  final String field;
  final String fieldLabel;
  final int? optionIndex;
  final String currentText;
  final String? targetFormula;
  final bool hasSourceImage;

  const _AiFormulaRevisionDialog({
    required this.parentRef,
    required this.itemId,
    required this.field,
    required this.fieldLabel,
    required this.currentText,
    required this.hasSourceImage,
    this.optionIndex,
    this.targetFormula,
  });

  @override
  State<_AiFormulaRevisionDialog> createState() =>
      _AiFormulaRevisionDialogState();
}

class _AiFormulaRevisionDialogState extends State<_AiFormulaRevisionDialog> {
  final _instrCtrl = TextEditingController();
  late bool _useSourceImage;
  bool _loading = false;
  String? _error;
  String? _revisedText;
  String? _revisedFormula;
  String? _summary;

  static const _quickPrompts = [
    '对照原图重新核对并修正公式',
    '把分子和分母的位置对调一下',
    '修正上下标（如把下标改成 n+1）',
    '把平方/根号符号补全',
    '把积分/极限的上下限修正准确',
  ];

  @override
  void initState() {
    super.initState();
    _useSourceImage = widget.hasSourceImage;
  }

  @override
  void dispose() {
    _instrCtrl.dispose();
    super.dispose();
  }

  Future<void> _generatePreview() async {
    final instr = _instrCtrl.text.trim();
    if (instr.isEmpty) {
      setState(() => _error = '请用大白话描述公式要怎么改');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = widget.parentRef.read(studyStoreProvider.notifier).apiClient;
      final res = await api.aiEditFormula(
        itemId: widget.itemId,
        field: widget.field,
        optionIndex: widget.optionIndex,
        currentText: widget.currentText,
        targetFormula: widget.targetFormula,
        instruction: instr,
        useSourceImage: _useSourceImage,
        apply: false,
      );
      if (!mounted) return;
      setState(() {
        _revisedText = res['revised_text']?.toString();
        _revisedFormula = res['revised_formula']?.toString();
        _summary = res['summary']?.toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'AI 修改失败：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.auto_awesome_rounded, size: 19, color: pal.ink),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'AI 修改 · ${widget.fieldLabel}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '不用懂 LaTeX 语法，直接用中文告诉 AI 哪里错了、想改成什么样。AI 只改公式，不会动你其他文字。',
                style: TextStyle(fontSize: 12.5, color: pal.inkSecondary),
              ),
              const SizedBox(height: 12),

              // Current rendered preview
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: pal.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.targetFormula != null ? '当前选中的公式' : '当前内容',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: pal.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (widget.targetFormula != null)
                      EchoFormulaView(
                        widget.targetFormula!,
                        displayMode: true,
                        style: TextStyle(fontSize: 16, color: pal.ink),
                      )
                    else
                      EchoMathText(
                        widget.currentText.isEmpty
                            ? '（空）'
                            : widget.currentText,
                        style: TextStyle(
                          fontSize: 14,
                          color: pal.ink,
                          height: 1.5,
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // Quick natural-language suggestion chips
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final q in _quickPrompts)
                    if (widget.hasSourceImage || !q.contains('原图'))
                      EchoPressable(
                        onTap: () => setState(() => _instrCtrl.text = q),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: pal.surface,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(color: pal.border),
                          ),
                          child: Text(
                            q,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: pal.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                ],
              ),

              const SizedBox(height: 12),

              TextField(
                controller: _instrCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '告诉 AI 怎么改公式',
                  hintText: '例：把分母改成 x²+y² / 把积分上限改成 π/2 / 加上绝对值符号',
                ),
              ),

              if (widget.hasSourceImage) ...[
                const SizedBox(height: 6),
                CheckboxListTile(
                  value: _useSourceImage,
                  onChanged: (v) =>
                      setState(() => _useSourceImage = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    '附带原图让 AI 对照核对（识别有偏差时推荐开启）',
                    style: TextStyle(fontSize: 12.5, color: pal.ink),
                  ),
                ),
              ],

              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12.5, color: pal.terracottaFg),
                ),
              ],

              if (_revisedText != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: pal.sageBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: pal.sageFg.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.check_circle_outline_rounded,
                            size: 16,
                            color: pal.sageFg,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _summary ?? '修改后预览',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: pal.sageFg,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_revisedFormula != null &&
                          _revisedFormula!.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: pal.surface,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: EchoFormulaView(
                            _revisedFormula!,
                            displayMode: true,
                            style: TextStyle(fontSize: 16, color: pal.ink),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      EchoMathText(
                        _revisedText!,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: pal.ink,
                          height: 1.55,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        EchoSecondaryButton(
          label: _revisedText == null ? 'AI 生成修改' : '重新生成',
          icon: Icons.auto_awesome_rounded,
          height: 36,
          onPressed: _loading ? null : _generatePreview,
        ),
        if (_revisedText != null)
          EchoPrimaryButton(
            label: '采纳应用',
            height: 36,
            onPressed: () => Navigator.of(context).pop(_revisedText),
          ),
      ],
    );
  }
}

/// Inline cropped-question image card with 1-tap toggle between "本题截取" & "整张原图" + zoom lightbox.
class _SourceCropPreviewCard extends StatefulWidget {
  final WidgetRef parentRef;
  final StudyItemModel item;
  final bool expanded;
  final VoidCallback onToggleExpanded;

  const _SourceCropPreviewCard({
    required this.parentRef,
    required this.item,
    required this.expanded,
    required this.onToggleExpanded,
  });

  @override
  State<_SourceCropPreviewCard> createState() => _SourceCropPreviewCardState();
}

class _SourceCropPreviewCardState extends State<_SourceCropPreviewCard> {
  bool _showFull = false;
  bool _eraseInk = false;
  bool _loading = false;
  Uint8List? _croppedBytes;
  Uint8List? _fullBytes;
  Uint8List? _cleanCroppedBytes;
  Uint8List? _cleanFullBytes;
  String? _error;

  bool get _hasRemote =>
      widget.item.sourceAssetId != null &&
      widget.item.sourceAssetId!.isNotEmpty &&
      widget.parentRef.read(studyStoreProvider).isOnlineSession &&
      !widget.item.id.startsWith('cap-') &&
      !widget.item.id.startsWith('split-');

  @override
  void initState() {
    super.initState();
    _loadBytes(full: false, clean: false);
  }

  Uint8List? _cachedBytes({required bool full, required bool clean}) {
    if (clean) {
      return full ? _cleanFullBytes : _cleanCroppedBytes;
    }
    return full ? _fullBytes : _croppedBytes;
  }

  Future<void> _loadBytes({required bool full, required bool clean}) async {
    if (_cachedBytes(full: full, clean: clean) != null) return;

    if (!_hasRemote) {
      final path = widget.item.localImagePath;
      if (path != null && File(path).existsSync()) {
        final data = await File(path).readAsBytes();
        if (!mounted) return;
        setState(() {
          _croppedBytes = data;
          _fullBytes = data;
        });
      }
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = widget.parentRef.read(studyStoreProvider.notifier).apiClient;
      final bytes = clean
          ? await api.downloadCleanItemImage(widget.item.id, full: full)
          : await api.downloadItemCropImage(widget.item.id, full: full);
      if (!mounted) return;
      setState(() {
        if (clean) {
          if (full) {
            _cleanFullBytes = bytes;
          } else {
            _cleanCroppedBytes = bytes;
          }
        } else {
          if (full) {
            _fullBytes = bytes;
          } else {
            _croppedBytes = bytes;
          }
        }
      });
    } catch (_) {
      final path = widget.item.localImagePath;
      if (!clean && path != null && File(path).existsSync()) {
        final data = await File(path).readAsBytes();
        if (mounted) {
          setState(() {
            _croppedBytes ??= data;
            _fullBytes ??= data;
          });
        }
      } else if (mounted) {
        setState(() => _error = clean ? '去手写原图加载失败' : '原图加载失败');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final exactBytes = _cachedBytes(full: _showFull, clean: _eraseInk);
    final activeBytes = exactBytes ??
        (_showFull ? (_fullBytes ?? _croppedBytes) : _croppedBytes);

    return Container(
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.crop_free_rounded, size: 16, color: pal.slateFg),
                    const SizedBox(width: 6),
                    Text(
                      _showFull ? '整张原图对照' : '本题原图截取',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: pal.ink,
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_hasRemote) ...[
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: pal.surfaceMuted,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _CropModeChip(
                              label: '本题截取',
                              selected: !_showFull,
                              onTap: () {
                                setState(() => _showFull = false);
                                _loadBytes(full: false, clean: _eraseInk);
                              },
                            ),
                            _CropModeChip(
                              label: '整张原图',
                              selected: _showFull,
                              onTap: () {
                                setState(() => _showFull = true);
                                _loadBytes(full: true, clean: _eraseInk);
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      _InkEraseTogglePill(
                        active: _eraseInk,
                        loading: _loading && _eraseInk && exactBytes == null,
                        onTap: () {
                          final next = !_eraseInk;
                          setState(() => _eraseInk = next);
                          _loadBytes(full: _showFull, clean: next);
                        },
                      ),
                    ],
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: '全屏放大查看',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.zoom_in_rounded,
                        size: 18,
                        color: pal.inkSecondary,
                      ),
                      onPressed: () => showSourceImageLightbox(
                        context,
                        widget.parentRef,
                        widget.item,
                        initialFull: _showFull,
                        initialClean: _eraseInk,
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: widget.onToggleExpanded,
                      child: Text(
                        widget.expanded ? '收起' : '展开',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (widget.expanded) ...[
            Divider(height: 1, color: pal.border),
            GestureDetector(
              onDoubleTap: () => showSourceImageLightbox(
                context,
                widget.parentRef,
                widget.item,
                initialFull: _showFull,
                initialClean: _eraseInk,
              ),
              child: Container(
                color: pal.canvas,
                constraints: BoxConstraints(
                  minHeight: 84,
                  maxHeight: _showFull ? 260 : 210,
                ),
                child: _loading && activeBytes == null
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    : activeBytes != null
                        ? Stack(
                            alignment: Alignment.center,
                            children: [
                              InteractiveViewer(
                                minScale: 1,
                                maxScale: 4,
                                child: Image.memory(
                                  activeBytes,
                                  width: double.infinity,
                                  fit: BoxFit.contain,
                                ),
                              ),
                              if (_loading && exactBytes == null)
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black
                                          .withValues(alpha: 0.68),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const SizedBox(
                                          width: 11,
                                          height: 11,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 1.8,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          _eraseInk ? '正在去手写…' : '加载中…',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          )
                        : Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                _error ?? '暂无原图预览',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: pal.inkMuted,
                                ),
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

class _InkEraseTogglePill extends StatelessWidget {
  final bool active;
  final bool loading;
  final bool darkSurface;
  final VoidCallback onTap;

  const _InkEraseTogglePill({
    required this.active,
    required this.onTap,
    this.loading = false,
    this.darkSurface = false,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final bg = darkSurface
        ? (active ? Colors.white : Colors.white.withValues(alpha: 0.14))
        : (active ? pal.sageBg : pal.surfaceMuted);
    final borderColor = darkSurface
        ? (active ? Colors.white : Colors.white.withValues(alpha: 0.35))
        : (active ? pal.sageFg.withValues(alpha: 0.45) : pal.border);
    final fg = darkSurface
        ? (active ? Colors.black : Colors.white)
        : (active ? pal.sageFg : pal.inkSecondary);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              SizedBox(
                width: 11,
                height: 11,
                child: CircularProgressIndicator(
                  strokeWidth: 1.7,
                  color: fg,
                ),
              )
            else
              Icon(
                Icons.auto_fix_high_rounded,
                size: 13,
                color: fg,
              ),
            const SizedBox(width: 4),
            Text(
              '去手写',
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropModeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _CropModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: selected ? pal.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? pal.ink : pal.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _SourceImageLightboxDialog extends StatefulWidget {
  final WidgetRef parentRef;
  final StudyItemModel item;
  final bool initialFull;
  final bool initialClean;

  const _SourceImageLightboxDialog({
    required this.parentRef,
    required this.item,
    required this.initialFull,
    this.initialClean = false,
  });

  @override
  State<_SourceImageLightboxDialog> createState() =>
      _SourceImageLightboxDialogState();
}

class _SourceImageLightboxDialogState
    extends State<_SourceImageLightboxDialog> {
  late bool _full;
  late bool _clean;
  bool _loading = false;
  Uint8List? _cropBytes;
  Uint8List? _fullBytes;
  Uint8List? _cleanCropBytes;
  Uint8List? _cleanFullBytes;

  bool get _hasRemote {
    final store = widget.parentRef.read(studyStoreProvider);
    return store.isOnlineSession &&
        widget.item.sourceAssetId != null &&
        widget.item.sourceAssetId!.isNotEmpty &&
        !widget.item.id.startsWith('cap-') &&
        !widget.item.id.startsWith('split-');
  }

  @override
  void initState() {
    super.initState();
    _full = widget.initialFull;
    _clean = widget.initialClean;
    _fetch(_full, clean: _clean);
  }

  Uint8List? _cached({required bool full, required bool clean}) {
    if (clean) {
      return full ? _cleanFullBytes : _cleanCropBytes;
    }
    return full ? _fullBytes : _cropBytes;
  }

  Future<void> _fetch(bool full, {required bool clean}) async {
    if (_cached(full: full, clean: clean) != null) return;
    setState(() => _loading = true);
    try {
      final api = widget.parentRef.read(studyStoreProvider.notifier).apiClient;
      if (_hasRemote) {
        final b = clean
            ? await api.downloadCleanItemImage(widget.item.id, full: full)
            : await api.downloadItemCropImage(widget.item.id, full: full);
        if (mounted) {
          setState(() {
            if (clean) {
              if (full) {
                _cleanFullBytes = b;
              } else {
                _cleanCropBytes = b;
              }
            } else {
              if (full) {
                _fullBytes = b;
              } else {
                _cropBytes = b;
              }
            }
          });
        }
      } else if (widget.item.localImagePath != null &&
          File(widget.item.localImagePath!).existsSync()) {
        final b = await File(widget.item.localImagePath!).readAsBytes();
        if (mounted) {
          setState(() {
            _cropBytes = b;
            _fullBytes = b;
          });
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final exact = _cached(full: _full, clean: _clean);
    final bytes = exact ??
        (_full ? (_fullBytes ?? _cropBytes) : (_cropBytes ?? _fullBytes));
    final title = _clean
        ? (_full ? '整张原图 · 已去手写' : '本题截取 · 已去手写')
        : (_full ? '整张原图（双指缩放）' : '本题截取原图（双指缩放）');

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (_hasRemote) ...[
                    _InkEraseTogglePill(
                      active: _clean,
                      loading: _loading && _clean && exact == null,
                      darkSurface: true,
                      onTap: () {
                        final next = !_clean;
                        setState(() => _clean = next);
                        _fetch(_full, clean: next);
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                  TextButton(
                    onPressed: () {
                      final nextFull = !_full;
                      setState(() => _full = nextFull);
                      _fetch(nextFull, clean: _clean);
                    },
                    child: Text(
                      _full ? '切回本题截取' : '查看整张原图',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading && bytes == null
                  ? const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    )
                  : bytes != null
                      ? Stack(
                          alignment: Alignment.center,
                          children: [
                            InteractiveViewer(
                              minScale: 0.8,
                              maxScale: 5.0,
                              child: Center(
                                child: Image.memory(bytes, fit: BoxFit.contain),
                              ),
                            ),
                            if (_loading && exact == null)
                              Positioned(
                                top: 12,
                                right: 16,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const SizedBox(
                                        width: 12,
                                        height: 12,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.8,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        _clean ? '正在去除手写笔迹…' : '加载原图中…',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        )
                      : const Center(
                          child: Text(
                            '无法加载原图',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
