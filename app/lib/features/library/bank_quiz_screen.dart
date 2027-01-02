import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/layout/adaptive_scaffold.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/ui/echo_math_text.dart';
import 'package:studyecho_app/core/ui/echo_scratchpad.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';

class _BankQuestionItem {
  final String id;
  final int index;
  final String? chapter;
  final String questionType;
  final String stem;
  final List<String> options;
  final String answer;
  final String? explanation;
  final String? sourceLabel;
  final String? tag;

  const _BankQuestionItem({
    required this.id,
    required this.index,
    this.chapter,
    required this.questionType,
    required this.stem,
    required this.options,
    required this.answer,
    this.explanation,
    this.sourceLabel,
    this.tag,
  });

  factory _BankQuestionItem.fromJson(Map<String, dynamic> j) =>
      _BankQuestionItem(
        id: j['id'].toString(),
        index: (j['index'] as num?)?.toInt() ?? 0,
        chapter: j['chapter']?.toString(),
        questionType: j['question_type']?.toString() ?? 'single',
        stem: j['stem']?.toString() ?? '',
        options: (j['options'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        answer: j['answer']?.toString() ?? '待确认',
        explanation: j['explanation']?.toString(),
        sourceLabel: j['source_label']?.toString(),
        tag: j['tag']?.toString(),
      );

  StudyItemModel toStudyItemModel(String? subject) => StudyItemModel(
        id: id,
        itemType: 'question',
        title: stem.length > 18 ? '${stem.substring(0, 18)}…' : stem,
        stem: stem,
        options: options,
        questionType: questionType,
        confirmedAnswer: answer == '待确认' ? null : answer,
        explanation: explanation,
        subject: subject,
        chapter: chapter,
      );
}

class _AnswerResult {
  final String userAnswer;
  final bool? isCorrect;
  final String correctAnswer;
  final String? explanation;
  final bool addedToMistakes;

  const _AnswerResult({
    required this.userAnswer,
    required this.isCorrect,
    required this.correctAnswer,
    this.explanation,
    this.addedToMistakes = false,
  });
}

String _qTypeLabel(String t) => switch (t) {
      'single' => '单选题',
      'multi' => '多选题',
      'judge' => '判断题',
      'short_answer' => '简答/解答',
      _ => '题目',
    };

/// Opens the PDF / JSON / MD / ZIP question bank import modal dialog.
Future<void> showImportQuestionBankDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _ImportBankDialog(parentRef: ref),
  );
}

class _ImportBankDialog extends StatefulWidget {
  final WidgetRef parentRef;

  const _ImportBankDialog({required this.parentRef});

  @override
  State<_ImportBankDialog> createState() => _ImportBankDialogState();
}

class _ImportBankDialogState extends State<_ImportBankDialog> {
  static const _subjects = [
    '毛概',
    '马原',
    '高等数学',
    '线性代数',
    '概率论与数理统计',
    '408',
    '英语',
  ];

  String? _filePath;
  String? _fileName;
  final _nameCtrl = TextEditingController();
  final _pageStartCtrl = TextEditingController();
  final _pageEndCtrl = TextEditingController();
  String _subject = '毛概';
  String _parseMode = 'auto'; // auto | ai | local
  bool _importing = false;
  String? _error;

  bool get _isPdf => (_fileName ?? '').toLowerCase().endsWith('.pdf');

  @override
  void dispose() {
    _nameCtrl.dispose();
    _pageStartCtrl.dispose();
    _pageEndCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'json', 'md', 'txt', 'csv', 'zip'],
    );
    if (files.isEmpty) return;
    final f = files.first;
    if (f.path == null) return;
    setState(() {
      _filePath = f.path;
      _fileName = f.name;
      _error = null;
      if (_nameCtrl.text.trim().isEmpty) {
        final dot = f.name.lastIndexOf('.');
        _nameCtrl.text = dot > 0 ? f.name.substring(0, dot) : f.name;
      }
    });
  }

  Future<void> _runImport() async {
    final path = _filePath;
    if (path == null) return;
    final notifier = widget.parentRef.read(studyStoreProvider.notifier);
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final pStart = int.tryParse(_pageStartCtrl.text.trim());
      final pEnd = int.tryParse(_pageEndCtrl.text.trim());
      final res = await notifier.apiClient.importQuestionBank(
        path,
        name: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim(),
        subject: _subject,
        parseMode: _isPdf ? _parseMode : 'local',
        pageStart: _isPdf ? pStart : null,
        pageEnd: _isPdf ? pEnd : null,
      );
      await notifier.refreshAllFromBackend();
      if (!mounted) return;
      final bank = Map<String, dynamic>.from(res['bank'] as Map);
      final count = (res['imported_count'] as num?)?.toInt() ?? 0;
      final bankId = bank['id'].toString();
      final bankName = bank['name']?.toString() ?? '导入题库';
      final bankSubj = bank['subject']?.toString();
      Navigator.of(context).pop();
      final parentCtx = widget.parentRef.context;
      if (parentCtx.mounted) {
        showEchoSnackBar(
          parentCtx,
          message: '已成功转换并导入「$bankName」（共 $count 题），可立即在线刷题或导出 JSON/MD！',
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: '开始刷题',
            onPressed: () {
              Navigator.of(parentCtx).push(
                MaterialPageRoute<void>(
                  builder: (_) => BankQuizScreen(
                    bankId: bankId,
                    bankName: bankName,
                    subject: bankSubj,
                  ),
                ),
              );
            },
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _importing = false;
          _error = '导入失败：$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return AlertDialog(
      title: const Text('导入 PDF / JSON / MD 题库'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '上传 PDF、JSON、Markdown、CSV 或 ZIP 题库，自动转成结构化题库，支持直接在线答题、错题自动入本与导出 JSON/Markdown。',
                style: TextStyle(
                  fontSize: 12.5,
                  color: pal.inkSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              EchoPressable(
                onTap: _importing ? null : _pickFile,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: pal.surfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _filePath != null ? pal.ink : pal.border,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _filePath != null
                            ? Icons.description_rounded
                            : Icons.upload_file_rounded,
                        color: pal.ink,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _fileName ?? '点击选择题库文件',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: pal.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _filePath != null
                                  ? '点击可重新选择文件'
                                  : '支持 .pdf / .json / .md / .txt / .csv / .zip',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: pal.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                enabled: !_importing,
                decoration: const InputDecoration(
                  labelText: '题库名称',
                  hintText: '例如：毛概期末真题库',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '所属学科',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: pal.inkSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in _subjects)
                    EchoPressable(
                      onTap: _importing
                          ? null
                          : () => setState(() => _subject = s),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _subject == s ? pal.ctaBg : pal.surfaceMuted,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          s,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color:
                                _subject == s ? pal.ctaFg : pal.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_isPdf) ...[
                const SizedBox(height: 14),
                Text(
                  'PDF 转换引擎',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: pal.inkSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                EchoSegmentedControl<String>(
                  compact: true,
                  items: const [
                    ('auto', '智能自动'),
                    ('ai', 'AI 公式/扫描件'),
                    ('local', '本地零 Token'),
                  ],
                  selected: _parseMode,
                  onChanged: (v) {
                    if (!_importing) setState(() => _parseMode = v);
                  },
                ),
                const SizedBox(height: 6),
                Text(
                  _parseMode == 'auto'
                      ? '电子文字版 PDF 零 Token 秒转；扫描件/图片 PDF 自动调用 Qwen3.6-Plus 高精度转结构化题库。'
                      : _parseMode == 'ai'
                          ? '强制逐页调用 Qwen3.6-Plus 识别（精准还原数学公式与多选项，单次最多 15 页防 Token 爆炸）。'
                          : '全程本地免费解析，不消耗任何云端 Token（适合清晰电子文字版 PDF）。',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: pal.inkMuted,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _pageStartCtrl,
                        enabled: !_importing,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '起始页（可选）',
                          hintText: '如 1',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _pageEndCtrl,
                        enabled: !_importing,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '结束页（可选）',
                          hintText: '如 10',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (_importing) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: pal.slateBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: pal.slateFg,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _isPdf
                              ? '正在解析并转换 PDF 题库为结构化 JSON，扫描件约需 15–45 秒…'
                              : '正在解析并导入题库…',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: pal.slateFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: pal.terracottaFg),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _importing ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        EchoPrimaryButton(
          label: _importing ? '转换中…' : '开始转换并导入',
          height: 36,
          onPressed: (_filePath == null || _importing) ? null : _runImport,
        ),
      ],
    );
  }
}

/// Preview & export any uploaded question bank as clean Markdown or re-importable JSON.
Future<void> showBankExportDialog(
  BuildContext context,
  WidgetRef ref, {
  required String bankId,
  required String bankName,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _BankExportDialog(
      parentRef: ref,
      bankId: bankId,
      bankName: bankName,
    ),
  );
}

class _BankExportDialog extends StatefulWidget {
  final WidgetRef parentRef;
  final String bankId;
  final String bankName;

  const _BankExportDialog({
    required this.parentRef,
    required this.bankId,
    required this.bankName,
  });

  @override
  State<_BankExportDialog> createState() => _BankExportDialogState();
}

class _BankExportDialogState extends State<_BankExportDialog> {
  String _fmt = 'markdown'; // markdown | json
  bool _loading = true;
  String _content = '';
  String _filename = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = widget.parentRef.read(studyStoreProvider.notifier).apiClient;
      final res = await api.exportQuestionBank(widget.bankId, fmt: _fmt);
      if (!mounted) return;
      setState(() {
        _content = res['content']?.toString() ?? '';
        _filename = res['filename']?.toString() ??
            '${widget.bankName}.${_fmt == 'json' ? 'json' : 'md'}';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '加载导出内容失败：$e';
        _loading = false;
      });
    }
  }

  Future<void> _saveToFile() async {
    if (_content.isEmpty) return;
    try {
      final notifier = widget.parentRef.read(studyStoreProvider.notifier);
      final uid = widget.parentRef.read(studyStoreProvider).userId ?? 'local';
      final storage = await notifier.ensureStorage();
      final safeName = _filename.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final saved = await storage.saveLocalBytes(
        userId: uid,
        category: 'exports',
        filename: safeName,
        bytes: utf8.encode(_content),
        isCache: false,
      );
      if (mounted) {
        showEchoSnackBar(context, message: '已保存到本地：${saved.path}');
      }
    } catch (e) {
      if (mounted) {
        showEchoSnackBar(context, message: '保存失败：$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '题库转换预览 · ${widget.bankName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: pal.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  SizedBox(
                    width: 240,
                    child: EchoSegmentedControl<String>(
                      compact: true,
                      items: const [
                        ('markdown', 'Markdown'),
                        ('json', 'JSON'),
                      ],
                      selected: _fmt,
                      onChanged: (v) {
                        if (v == _fmt) return;
                        setState(() => _fmt = v);
                        unawaited(_load());
                      },
                    ),
                  ),
                  const Spacer(),
                  EchoSecondaryButton(
                    label: '复制全文',
                    icon: Icons.copy_rounded,
                    height: 34,
                    onPressed: _content.isEmpty
                        ? null
                        : () async {
                            await Clipboard.setData(
                              ClipboardData(text: _content),
                            );
                            if (context.mounted) {
                              showEchoSnackBar(
                                context,
                                message:
                                    '已复制 ${_fmt.toUpperCase()} 全文到剪贴板。',
                              );
                            }
                          },
                  ),
                  const SizedBox(width: 8),
                  EchoPrimaryButton(
                    label: '导出文件',
                    icon: Icons.download_rounded,
                    height: 34,
                    onPressed: _content.isEmpty ? null : _saveToFile,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: pal.surfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: pal.border),
                  ),
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(
                              child: Text(
                                _error!,
                                style: TextStyle(color: pal.terracottaFg),
                              ),
                            )
                          : SingleChildScrollView(
                              child: SelectableText(
                                _content,
                                style: TextStyle(
                                  fontFamily:
                                      _fmt == 'json' ? 'monospace' : null,
                                  fontSize: _fmt == 'json' ? 12 : 13.5,
                                  color: pal.ink,
                                  height: 1.55,
                                ),
                              ),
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

/// Full online quiz & recitation screen for any uploaded PDF/JSON/Markdown question bank.
class BankQuizScreen extends ConsumerStatefulWidget {
  final String bankId;
  final String bankName;
  final String? subject;

  const BankQuizScreen({
    super.key,
    required this.bankId,
    required this.bankName,
    this.subject,
  });

  @override
  ConsumerState<BankQuizScreen> createState() => _BankQuizScreenState();
}

class _BankQuizScreenState extends ConsumerState<BankQuizScreen> {
  bool _loading = true;
  String? _error;
  String _typeFilter = 'all';
  bool _shuffle = false;
  bool _reciteMode = false; // 背题模式：直接展示标准答案与解析
  bool _onlyWrongFilter = false;
  int _currentIndex = 0;

  List<_BankQuestionItem> _questions = const [];
  Map<String, int> _typeCounts = const {};
  final Map<String, _AnswerResult> _results = {};
  final Map<String, Set<String>> _multiDraft = {};
  final Set<String> _revealedShortAnswers = {};
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadQuestions());
  }

  Future<void> _loadQuestions() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(studyStoreProvider.notifier).apiClient;
      final res = await api.getBankQuestions(
        widget.bankId,
        questionType: _typeFilter,
        shuffle: _shuffle,
      );
      if (!mounted) return;
      final list = (res['questions'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((m) => _BankQuestionItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final countsRaw = res['type_counts'] is Map
          ? Map<String, dynamic>.from(res['type_counts'] as Map)
          : const <String, dynamic>{};
      setState(() {
        _questions = list;
        _typeCounts = {
          for (final e in countsRaw.entries) e.key: (e.value as num?)?.toInt() ?? 0,
        };
        _currentIndex = 0;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '加载题库失败：$e';
        _loading = false;
      });
    }
  }

  List<_BankQuestionItem> get _visibleQuestions {
    if (!_onlyWrongFilter) return _questions;
    return _questions
        .where((q) => _results[q.id]?.isCorrect == false)
        .toList();
  }

  String _optionLetter(String opt, int idx) {
    final m = RegExp(r'^([A-Ja-j])[\.．、\)\s]').firstMatch(opt.trim());
    if (m != null) return m.group(1)!.toUpperCase();
    const letters = 'ABCDEFGHIJ';
    return idx < letters.length ? letters[idx] : '${idx + 1}';
  }

  Future<void> _submitAnswer(
    _BankQuestionItem q, {
    String? userAnswer,
    String? selfRating,
    bool forceAddToMistakes = false,
  }) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final notifier = ref.read(studyStoreProvider.notifier);
      final res = await notifier.apiClient.submitBankAnswer(
        widget.bankId,
        q.id,
        userAnswer: userAnswer,
        selfRating: selfRating,
        addToMistakesIfWrong: true,
        forceAddToMistakes: forceAddToMistakes,
      );
      if (!mounted) return;
      final isCorrect = res['is_correct'] as bool?;
      final added = res['added_to_mistakes'] == true;
      final correctAns = res['correct_answer']?.toString() ?? q.answer;
      final expl = res['explanation']?.toString() ?? q.explanation;

      setState(() {
        if (!forceAddToMistakes) {
          _results[q.id] = _AnswerResult(
            userAnswer: userAnswer ?? (selfRating == 'mastered' ? '已掌握' : '未掌握'),
            isCorrect: isCorrect,
            correctAnswer: correctAns,
            explanation: expl,
            addedToMistakes: added,
          );
        } else if (_results[q.id] != null) {
          final prev = _results[q.id]!;
          _results[q.id] = _AnswerResult(
            userAnswer: prev.userAnswer,
            isCorrect: prev.isCorrect,
            correctAnswer: prev.correctAnswer,
            explanation: prev.explanation,
            addedToMistakes: true,
          );
        }
        _submitting = false;
      });
      if (added) {
        unawaited(notifier.refreshAllFromBackend());
        if (mounted) {
          showEchoSnackBar(
            context,
            message: forceAddToMistakes
                ? '已手动加入「错题本」。'
                : '回答有误，已自动收入「错题本」以便后续复习。',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        showEchoSnackBar(context, message: '提交失败：$e');
      }
    }
  }

  void _showQuestionMapSheet(List<_BankQuestionItem> visible) {
    final pal = EchoPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '答题卡（点击题号跳转）',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: pal.ink,
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: SingleChildScrollView(
                child: _buildAnswerGrid(visible, closeOnTap: true),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnswerGrid(
    List<_BankQuestionItem> visible, {
    bool closeOnTap = false,
  }) {
    final pal = EchoPalette.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < visible.length; i++)
          Builder(
            builder: (ctx) {
              final q = visible[i];
              final r = _results[q.id];
              final isCur = i == _currentIndex;
              Color bg = pal.surfaceMuted;
              Color fg = pal.inkSecondary;
              if (r?.isCorrect == true) {
                bg = pal.sageBg;
                fg = pal.sageFg;
              } else if (r?.isCorrect == false) {
                bg = pal.terracottaBg;
                fg = pal.terracottaFg;
              }
              return EchoPressable(
                onTap: () {
                  setState(() => _currentIndex = i);
                  if (closeOnTap && Navigator.of(ctx).canPop()) {
                    Navigator.of(ctx).pop();
                  }
                },
                child: Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: isCur ? pal.ink : Colors.transparent,
                      width: isCur ? 1.8 : 1,
                    ),
                  ),
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: fg,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final sizeClass = resolveWindowSizeClass(MediaQuery.sizeOf(context).width);
    final visible = _visibleQuestions;
    if (_currentIndex >= visible.length && visible.isNotEmpty) {
      _currentIndex = visible.length - 1;
    }
    final activeQ = visible.isNotEmpty ? visible[_currentIndex] : null;
    final answeredCount = _results.length;
    final correctCount =
        _results.values.where((r) => r.isCorrect == true).length;
    final wrongCount =
        _results.values.where((r) => r.isCorrect == false).length;
    final accuracy = answeredCount > 0
        ? ((correctCount * 100) / answeredCount).round()
        : 0;

    return Scaffold(
      backgroundColor: pal.canvas,
      appBar: AppBar(
        backgroundColor: pal.canvas,
        elevation: 0,
        titleSpacing: 4,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.bankName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: pal.ink,
              ),
            ),
            Text(
              '在线刷题 · 已答 $answeredCount / ${_questions.length}${answeredCount > 0 ? ' · 正确率 $accuracy%' : ''}',
              style: TextStyle(fontSize: 11.5, color: pal.inkSecondary),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: EchoSecondaryButton(
              label: 'JSON / MD',
              icon: Icons.code_rounded,
              height: 32,
              onPressed: () => showBankExportDialog(
                context,
                ref,
                bankId: widget.bankId,
                bankName: widget.bankName,
              ),
            ),
          ),
          if (activeQ != null)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: EchoSecondaryButton(
                label: '草稿纸',
                icon: Icons.draw_outlined,
                height: 32,
                onPressed: () => openFullScreenScratchpad(
                  context: context,
                  availableQuestions: [
                    for (final q in visible) q.toStudyItemModel(widget.subject),
                  ],
                  initialSelectedId: activeQ.id,
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          // Top toolbar: type filter + mode toggles
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            decoration: BoxDecoration(
              color: pal.canvas,
              border: Border(bottom: BorderSide(color: pal.border)),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final entry in [
                  ('all', '全部 (${_typeCounts.values.fold<int>(0, (a, b) => a + b)})'),
                  if ((_typeCounts['single'] ?? 0) > 0)
                    ('single', '单选 (${_typeCounts['single']})'),
                  if ((_typeCounts['multi'] ?? 0) > 0)
                    ('multi', '多选 (${_typeCounts['multi']})'),
                  if ((_typeCounts['judge'] ?? 0) > 0)
                    ('judge', '判断 (${_typeCounts['judge']})'),
                  if ((_typeCounts['short_answer'] ?? 0) > 0)
                    ('short_answer', '简答 (${_typeCounts['short_answer']})'),
                ])
                  EchoPressable(
                    onTap: () {
                      if (_typeFilter == entry.$1) return;
                      setState(() {
                        _typeFilter = entry.$1;
                        _onlyWrongFilter = false;
                      });
                      unawaited(_loadQuestions());
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _typeFilter == entry.$1
                            ? pal.ctaBg
                            : pal.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _typeFilter == entry.$1
                              ? pal.ctaBg
                              : pal.border,
                        ),
                      ),
                      child: Text(
                        entry.$2,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _typeFilter == entry.$1
                              ? pal.ctaFg
                              : pal.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                EchoPressable(
                  onTap: () {
                    setState(() => _shuffle = !_shuffle);
                    unawaited(_loadQuestions());
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _shuffle ? pal.slateBg : pal.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _shuffle ? '随机抽题' : '顺序刷题',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _shuffle ? pal.slateFg : pal.inkSecondary,
                      ),
                    ),
                  ),
                ),
                EchoPressable(
                  onTap: () => setState(() => _reciteMode = !_reciteMode),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _reciteMode ? pal.sageBg : pal.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _reciteMode ? '背题模式：开' : '做题模式',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _reciteMode ? pal.sageFg : pal.inkSecondary,
                      ),
                    ),
                  ),
                ),
                if (wrongCount > 0)
                  EchoPressable(
                    onTap: () => setState(() {
                      _onlyWrongFilter = !_onlyWrongFilter;
                      _currentIndex = 0;
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _onlyWrongFilter
                            ? pal.terracottaBg
                            : pal.surfaceMuted,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _onlyWrongFilter
                            ? '仅看本次错题 ($wrongCount)'
                            : '本次错题 ($wrongCount)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _onlyWrongFilter
                              ? pal.terracottaFg
                              : pal.inkSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              style: TextStyle(color: pal.terracottaFg),
                            ),
                            const SizedBox(height: 12),
                            EchoPrimaryButton(
                              label: '重试',
                              onPressed: _loadQuestions,
                            ),
                          ],
                        ),
                      )
                    : activeQ == null
                        ? const Padding(
                            padding: EdgeInsets.all(24),
                            child: EchoEmptyState(
                              icon: Icons.quiz_outlined,
                              title: '当前筛选下暂无题目',
                              subtitle: '请切换上方题型筛选或关闭「仅看本次错题」。',
                            ),
                          )
                        : sizeClass == WindowSizeClass.compact
                            ? _buildQuestionBody(activeQ, visible)
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 68,
                                    child: _buildQuestionBody(activeQ, visible),
                                  ),
                                  VerticalDivider(width: 1, color: pal.border),
                                  Expanded(
                                    flex: 32,
                                    child: SingleChildScrollView(
                                      padding: const EdgeInsets.all(18),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                '答题卡',
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color: pal.ink,
                                                ),
                                              ),
                                              const Spacer(),
                                              Text(
                                                '对 $correctCount · 错 $wrongCount',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: pal.inkSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),
                                          _buildAnswerGrid(visible),
                                          if (_results.isNotEmpty) ...[
                                            const SizedBox(height: 16),
                                            EchoSecondaryButton(
                                              label: '清空本次作答重新刷',
                                              icon: Icons.refresh_rounded,
                                              height: 34,
                                              onPressed: () => setState(() {
                                                _results.clear();
                                                _multiDraft.clear();
                                                _revealedShortAnswers.clear();
                                                _onlyWrongFilter = false;
                                                _currentIndex = 0;
                                              }),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
          ),
          // Bottom navigation bar
          if (activeQ != null)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                color: pal.surface,
                border: Border(top: BorderSide(color: pal.border)),
              ),
              child: Row(
                children: [
                  EchoSecondaryButton(
                    label: '上一题',
                    icon: Icons.chevron_left_rounded,
                    height: 36,
                    onPressed: _currentIndex > 0
                        ? () => setState(() => _currentIndex--)
                        : null,
                  ),
                  const SizedBox(width: 8),
                  if (sizeClass == WindowSizeClass.compact)
                    EchoSecondaryButton(
                      label: '${_currentIndex + 1}/${visible.length}',
                      icon: Icons.grid_view_rounded,
                      height: 36,
                      onPressed: () => _showQuestionMapSheet(visible),
                    ),
                  const Spacer(),
                  EchoSecondaryButton(
                    label: _results[activeQ.id]?.addedToMistakes == true
                        ? '已在错题本'
                        : '收错题本',
                    icon: _results[activeQ.id]?.addedToMistakes == true
                        ? Icons.bookmark_added_rounded
                        : Icons.bookmark_add_outlined,
                    height: 36,
                    onPressed: _results[activeQ.id]?.addedToMistakes == true
                        ? null
                        : () => _submitAnswer(
                              activeQ,
                              forceAddToMistakes: true,
                            ),
                  ),
                  const SizedBox(width: 8),
                  EchoPrimaryButton(
                    label: _currentIndex + 1 < visible.length ? '下一题' : '已是最后一题',
                    icon: Icons.chevron_right_rounded,
                    height: 36,
                    onPressed: _currentIndex + 1 < visible.length
                        ? () => setState(() => _currentIndex++)
                        : null,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildQuestionBody(
    _BankQuestionItem q,
    List<_BankQuestionItem> visible,
  ) {
    final pal = EchoPalette.of(context);
    final res = _results[q.id];
    final showAnswer =
        _reciteMode || res != null || _revealedShortAnswers.contains(q.id);
    final stdAnswer = (res?.correctAnswer ?? q.answer).toUpperCase();
    final isMulti = q.questionType == 'multi';
    final selectedMulti = _multiDraft[q.id] ?? <String>{};

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EchoSurface(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    EchoTag(
                      label:
                          '第 ${_currentIndex + 1} / ${visible.length} 题',
                      tone: EchoTagTone.neutral,
                    ),
                    EchoTag(
                      label: _qTypeLabel(q.questionType),
                      tone: EchoTagTone.slate,
                    ),
                    if (q.chapter != null && q.chapter!.isNotEmpty)
                      EchoTag(label: q.chapter!, tone: EchoTagTone.amber),
                    if (res?.isCorrect == true)
                      const EchoTag(label: '回答正确', tone: EchoTagTone.sage)
                    else if (res?.isCorrect == false)
                      const EchoTag(
                        label: '回答错误 · 已入错题本',
                        tone: EchoTagTone.terracotta,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                EchoMathText(
                  q.stem,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: pal.ink,
                    height: 1.65,
                  ),
                ),
                if (q.options.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  for (var i = 0; i < q.options.length; i++)
                    Builder(
                      builder: (ctx) {
                        final opt = q.options[i];
                        final letter = _optionLetter(opt, i);
                        final isStd = stdAnswer.contains(letter);
                        final isUserPicked = res != null
                            ? res.userAnswer.toUpperCase().contains(letter)
                            : selectedMulti.contains(letter);

                        Color bg = pal.canvas;
                        Color border = pal.border;
                        if (showAnswer && isStd) {
                          bg = pal.sageBg;
                          border = pal.sageFg;
                        } else if (res != null && isUserPicked && !isStd) {
                          bg = pal.terracottaBg;
                          border = pal.terracottaFg;
                        } else if (isUserPicked) {
                          bg = pal.slateBg;
                          border = pal.slateFg;
                        }

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: EchoPressable(
                            onTap: (res != null || _reciteMode || _submitting)
                                ? null
                                : () {
                                    if (isMulti) {
                                      setState(() {
                                        final set =
                                            _multiDraft.putIfAbsent(
                                          q.id,
                                          () => <String>{},
                                        );
                                        if (set.contains(letter)) {
                                          set.remove(letter);
                                        } else {
                                          set.add(letter);
                                        }
                                      });
                                    } else {
                                      unawaited(
                                        _submitAnswer(q, userAnswer: letter),
                                      );
                                    }
                                  },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 13,
                              ),
                              decoration: BoxDecoration(
                                color: bg,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: border,
                                  width: (isUserPicked || (showAnswer && isStd))
                                      ? 1.5
                                      : 1,
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (isMulti)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        right: 8,
                                        top: 2,
                                      ),
                                      child: Icon(
                                        isUserPicked
                                            ? Icons.check_box_rounded
                                            : Icons
                                                .check_box_outline_blank_rounded,
                                        size: 18,
                                        color: isUserPicked
                                            ? pal.slateFg
                                            : pal.inkMuted,
                                      ),
                                    ),
                                  Expanded(
                                    child: EchoMathText(
                                      normalizeAnswerForMath(opt),
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        color: pal.ink,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  if (isMulti && res == null && !_reciteMode) ...[
                    const SizedBox(height: 6),
                    EchoPrimaryButton(
                      label: selectedMulti.isEmpty
                          ? '请勾选多个选项后提交'
                          : '提交多选答案 (${(selectedMulti.toList()..sort()).join()})',
                      onPressed: selectedMulti.isEmpty || _submitting
                          ? null
                          : () {
                              final ans = (selectedMulti.toList()..sort()).join();
                              unawaited(_submitAnswer(q, userAnswer: ans));
                            },
                    ),
                  ],
                ] else ...[
                  // Short answer / essay question controls
                  const SizedBox(height: 18),
                  if (!showAnswer)
                    EchoPrimaryButton(
                      label: '查看参考答案并自评',
                      icon: Icons.visibility_outlined,
                      onPressed: () =>
                          setState(() => _revealedShortAnswers.add(q.id)),
                    )
                  else if (res == null && !_reciteMode)
                    Row(
                      children: [
                        Expanded(
                          child: EchoSecondaryButton(
                            label: '没记住 · 收入错题本',
                            icon: Icons.close_rounded,
                            onPressed: _submitting
                                ? null
                                : () => _submitAnswer(
                                      q,
                                      selfRating: 'wrong',
                                    ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: EchoPrimaryButton(
                            label: '已掌握',
                            icon: Icons.check_rounded,
                            onPressed: _submitting
                                ? null
                                : () => _submitAnswer(
                                      q,
                                      selfRating: 'mastered',
                                    ),
                          ),
                        ),
                      ],
                    ),
                ],
              ],
            ),
          ),
          if (showAnswer) ...[
            const SizedBox(height: 14),
            EchoSurface(
              color: res?.isCorrect == false
                  ? pal.terracottaBg.withValues(alpha: 0.35)
                  : pal.sageBg.withValues(alpha: 0.35),
              borderColor: res?.isCorrect == false
                  ? pal.terracottaFg.withValues(alpha: 0.3)
                  : pal.sageFg.withValues(alpha: 0.3),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '参考答案',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: pal.ink,
                        ),
                      ),
                      const Spacer(),
                      if (res != null)
                        Text(
                          '你的作答：${res.userAnswer}',
                          style: TextStyle(
                            fontSize: 12,
                            color: pal.inkSecondary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  EchoMathText(
                    normalizeAnswerForMath(res?.correctAnswer ?? q.answer),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: pal.sageFg,
                      height: 1.5,
                    ),
                  ),
                  if ((res?.explanation ?? q.explanation)?.trim().isNotEmpty ==
                      true) ...[
                    const SizedBox(height: 12),
                    Text(
                      '解析',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: pal.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    EchoMathText(
                      (res?.explanation ?? q.explanation)!,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: pal.ink,
                        height: 1.6,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
