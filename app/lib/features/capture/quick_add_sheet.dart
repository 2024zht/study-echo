import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/models/study_models.dart';
import 'package:studyecho_app/core/privacy/cloud_consent_dialog.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:studyecho_app/features/capture/item_proofing_editor.dart';
import 'package:uuid/uuid.dart';

/// Quick Add sheet supporting real camera/gallery capture, desktop file picker,
/// local-first persist before showing "原图已保存", duplicate detection, and link/text entry (F01).
Future<void> showQuickAddSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _QuickAddContent(parentRef: ref),
  );
}

/// Shared helper used by BOTH Quick Add and Android ACTION_SEND Share Intent (A01).
Future<void> ingestLocalImagePath({
  required BuildContext context,
  required WidgetRef ref,
  required String sourcePath,
  String? subject,
  String? customPrompt,
}) async {
  final notifier = ref.read(studyStoreProvider.notifier);
  final current = ref.read(studyStoreProvider);
  final srcFile = File(sourcePath);
  if (!await srcFile.exists()) return;

  final bytes = await srcFile.readAsBytes();
  final uid = current.userId ?? 'demo-local-user';
  final fileId = const Uuid().v4();
  final storage = await notifier.ensureStorage();

  final savedFile = await storage.saveLocalBytes(
    userId: uid,
    category: 'assets',
    filename: '$fileId.jpg',
    bytes: bytes,
    isCache: false,
  );

  if (context.mounted) {
    showEchoSnackBar(context, message: '原图已保存，可立即离开；正在后台准备识别。');
  }

  if (!current.isOnlineSession) {
    notifier.addItem(
      StudyItemModel(
        id: 'cap-$fileId',
        itemType: 'question',
        localImagePath: savedFile.path,
        sourceStatus: 'linked',
        title: '截图收集（待联网识别）',
        stem: '已保存原图至本地隔离存储，联网登录后可自动识别并拆分多题。',
        subject: subject,
        reviewState: 'needs_review',
      ),
    );
    return;
  }

  try {
    notifier.setActiveOcrStatus('正在上传图片并检查是否重复…');
    var uploadRes = await notifier.apiClient.uploadImage(savedFile.path);
    if (uploadRes['duplicate_detected'] == true && context.mounted) {
      notifier.setActiveOcrStatus(null);
      final keepAnyway = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('检测到重复图片'),
          content: const Text('资料库中仍有来自这张图片的题目，你可以查看已有内容或仍然重新保存并识别一份。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('查看已有内容'),
            ),
            EchoPrimaryButton(
              label: '仍然保存',
              height: 36,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      );
      if (keepAnyway != true) return;
      notifier.setActiveOcrStatus('正在重新保存图片并准备 AI 识别…');
      if (context.mounted) {
        showEchoSnackBar(context, message: '已确认仍然保存，正在上传并识别…');
      }
      uploadRes =
          await notifier.apiClient.uploadImage(savedFile.path, forceSave: true);
    }

    final asset = Map<String, dynamic>.from(uploadRes['asset'] as Map);
    final assetId = asset['id'].toString();

    bool consented = ref.read(studyStoreProvider).cloudConsentGranted;
    if (!consented && context.mounted) {
      notifier.setActiveOcrStatus(null);
      consented = await showCloudConsentDialog(
        context,
        scopeDescription: '仅当前选中的题目截图',
        purposeDescription: '云端文字识别（OCR）并拆分为可编辑题目与存疑提示',
      );
      if (consented) await notifier.setCloudConsent(true);
    }

    if (!consented) {
      notifier.addItem(
        StudyItemModel(
          id: 'cap-$assetId',
          itemType: 'question',
          sourceAssetId: assetId,
          localImagePath: savedFile.path,
          sourceStatus: 'linked',
          title: '原图已保存（未授权云端识别）',
          stem: '可点击校对手动录入题干和答案。',
          subject: subject,
          reviewState: 'needs_review',
        ),
      );
      return;
    }

    final hasCustomPrompt = customPrompt != null && customPrompt.trim().isNotEmpty;
    notifier.setActiveOcrStatus(
      hasCustomPrompt
          ? 'AI 正在按提示词「${customPrompt.trim()}」识别题目与公式…'
          : 'AI 正在识别图片文字、公式与考点标签（多题整页约需 15–45 秒）…',
    );
    final ocrRes = await notifier.apiClient.retryOcr(
      assetId,
      customPrompt: customPrompt,
    );
    final rawItems = (ocrRes['items'] as List<dynamic>? ?? []).whereType<Map>();
    final added = <StudyItemModel>[];
    for (final raw in rawItems) {
      final it = StudyItemModel.fromJson(Map<String, dynamic>.from(raw))
          .copyWith(localImagePath: savedFile.path);
      notifier.addServerItem(it);
      added.add(it);
    }
    if (context.mounted) {
      final msg = added.isEmpty
          ? (ocrRes['message']?.toString() ?? '未提取到符合条件的题目，请调整提示词后重试。')
          : '已识别 ${added.length} 条，存入「资料库 → 收件箱」';
      showEchoSnackBar(
        context,
        message: msg,
        duration: const Duration(seconds: 3),
        action: added.isNotEmpty
            ? SnackBarAction(
                label: '立即校对',
                onPressed: () =>
                    showItemProofingEditor(context, ref, added.first),
              )
            : null,
      );
    }
  } catch (e) {
    notifier.addItem(
      StudyItemModel(
        id: 'cap-$fileId',
        itemType: 'question',
        localImagePath: savedFile.path,
        sourceStatus: 'linked',
        title: '原图已保存（上传/识别失败）',
        stem: '网络异常或识别失败：$e。原图仍安全保存在本机，可手动录入或稍后重试。',
        subject: subject,
        reviewState: 'needs_review',
      ),
    );
    if (context.mounted) {
      showEchoSnackBar(context, message: '上传或识别遇到异常：$e');
    }
  } finally {
    notifier.setActiveOcrStatus(null);
  }
}

class _QuickAddContent extends StatefulWidget {
  final WidgetRef parentRef;

  const _QuickAddContent({required this.parentRef});

  @override
  State<_QuickAddContent> createState() => _QuickAddContentState();
}

class _QuickAddContentState extends State<_QuickAddContent> {
  final _ocrPromptCtrl = TextEditingController();
  final _textCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _subjectCtrl = TextEditingController();
  String? _pendingImagePath;
  bool _busy = false;

  static const _quickOcrPrompts = [
    '只识别第 15 题',
    '只提取红笔圈出或打星号的题',
    '只提取选择题',
    '整理为背诵知识卡片',
  ];

  @override
  void dispose() {
    _ocrPromptCtrl.dispose();
    _textCtrl.dispose();
    _titleCtrl.dispose();
    _subjectCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage({required bool camera}) async {
    setState(() => _busy = true);
    try {
      String? pickedPath;
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        final picker = ImagePicker();
        final file = await picker.pickImage(
          source: camera ? ImageSource.camera : ImageSource.gallery,
          imageQuality: 92,
        );
        pickedPath = file?.path;
      } else {
        final files = await FilePicker.pickFiles(type: FileType.image);
        pickedPath = files.isNotEmpty ? files.first.path : null;
      }
      if (pickedPath == null) return;
      // Do NOT immediately run OCR — stay in the sheet so user can preview the image,
      // write/adjust their optional prompt (e.g. "只识别第 15 题"), and confirm!
      if (mounted) {
        setState(() => _pendingImagePath = pickedPath);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmStartOcr() async {
    final path = _pendingImagePath;
    if (path == null) return;
    final prompt = _ocrPromptCtrl.text.trim();
    if (mounted) Navigator.of(context).pop();
    await ingestLocalImagePath(
      // ignore: use_build_context_synchronously
      context: widget.parentRef.context,
      ref: widget.parentRef,
      sourcePath: path,
      customPrompt: prompt.isEmpty ? null : prompt,
    );
  }

  Future<void> _saveTextOrLink() async {
    final raw = _textCtrl.text.trim();
    if (raw.isEmpty) return;
    final isLink = raw.startsWith('http://') || raw.startsWith('https://');
    final notifier = widget.parentRef.read(studyStoreProvider.notifier);
    final current = widget.parentRef.read(studyStoreProvider);

    if (isLink) {
      if (current.isOnlineSession) {
        try {
          await notifier.apiClient.captureLinkOrText(
            assetType: 'link',
            rawUrl: raw,
          );
        } catch (_) {}
      }
      if (mounted) {
        Navigator.of(context).pop();
        showEchoSnackBar(
          context,
          message: '链接已保存，请补充题目截图后再执行识别（未标记为已识别）。',
        );
      }
      return;
    }

    final item = StudyItemModel(
      id: 'txt-${const Uuid().v4()}',
      itemType: 'knowledge_card',
      sourceStatus: 'manual',
      title: _titleCtrl.text.trim().isEmpty
          ? raw.substring(0, raw.length > 16 ? 16 : raw.length)
          : _titleCtrl.text.trim(),
      stem: raw,
      subject:
          _subjectCtrl.text.trim().isEmpty ? null : _subjectCtrl.text.trim(),
      reviewState: 'ready',
    );
    notifier.addItem(item);
    if (mounted) {
      Navigator.of(context).pop();
      showEchoSnackBar(context, message: '已保存至资料库。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);

    // Step 2: Image picked -> preview image + optional prompt + explicit confirm button
    if (_pendingImagePath != null) {
      return SingleChildScrollView(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('确认识别设置', style: Theme.of(context).textTheme.titleLarge),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _pendingImagePath = null),
                  child: const Text('重新选图'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '可先双指放大看清题号，再填写提示词（如“只识别第 15 题”）；留空则识别整张图。',
              style: TextStyle(fontSize: 12.5, color: pal.inkSecondary),
            ),
            const SizedBox(height: 12),
            Container(
              height: 220,
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pal.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: Image.file(
                  File(_pendingImagePath!),
                  width: double.infinity,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _ocrPromptCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: '识别提示词（可选 · 留空默认识别全图）',
                hintText: '例：只识别第 15 题 / 只提取红笔圈出的错题 / 整理为背诵知识卡',
                suffixIcon: _ocrPromptCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 17),
                        onPressed: () => setState(() => _ocrPromptCtrl.clear()),
                      ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                EchoPressable(
                  onTap: () => setState(() => _ocrPromptCtrl.clear()),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _ocrPromptCtrl.text.trim().isEmpty
                          ? pal.ctaBg
                          : pal.surfaceMuted,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: _ocrPromptCtrl.text.trim().isEmpty
                            ? pal.ctaBg
                            : pal.border,
                      ),
                    ),
                    child: Text(
                      '全部识别（默认）',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _ocrPromptCtrl.text.trim().isEmpty
                            ? pal.ctaFg
                            : pal.inkSecondary,
                      ),
                    ),
                  ),
                ),
                for (final p in _quickOcrPrompts)
                  EchoPressable(
                    onTap: () => setState(() => _ocrPromptCtrl.text = p),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _ocrPromptCtrl.text.trim() == p
                            ? pal.slateBg
                            : pal.surfaceMuted,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: _ocrPromptCtrl.text.trim() == p
                              ? pal.slateFg
                              : pal.border,
                        ),
                      ),
                      child: Text(
                        p,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: _ocrPromptCtrl.text.trim() == p
                              ? pal.slateFg
                              : pal.inkSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: EchoSecondaryButton(
                    label: '取消',
                    height: 44,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: EchoPrimaryButton(
                    label: _ocrPromptCtrl.text.trim().isEmpty
                        ? '确认开始识别全图'
                        : '按提示词开始识别',
                    icon: Icons.auto_awesome_rounded,
                    fullWidth: true,
                    onPressed: _confirmStartOcr,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Step 1: Choose image or type text/link
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('快速收集', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            '选完图片后可预览并填写识别提示词（如只识别某一道题），确认后再开始 AI 识别。',
            style: TextStyle(fontSize: 12.5, color: pal.inkSecondary),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _BentoCaptureTile(
                  icon: Icons.photo_library_outlined,
                  title: '导入截图',
                  subtitle: '选图后确认提示词',
                  toneBg: pal.slateBg,
                  toneFg: pal.slateFg,
                  onTap: _busy ? null : () => _pickImage(camera: false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _BentoCaptureTile(
                  icon: Icons.camera_alt_outlined,
                  title: '拍照收集',
                  subtitle: '拍完预览再识别',
                  toneBg: pal.amberBg,
                  toneFg: pal.amberFg,
                  onTap: _busy ? null : () => _pickImage(camera: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: pal.border),
          const SizedBox(height: 12),
          Text(
            '或手动记录文字 / 链接',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: pal.inkSecondary,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(labelText: '标题（可选）', isDense: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _textCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '粘贴文字笔记或短视频链接',
              hintText: '仅粘贴链接时会提示补充截图，不会误标已识别',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _subjectCtrl,
            decoration: const InputDecoration(
              labelText: '文字笔记学科（可选，拍照无需填）',
              hintText: '如 高等数学 / 408 / 毛概',
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),
          EchoPrimaryButton(
            label: '保存文字到知识卡',
            fullWidth: true,
            loading: _busy,
            onPressed: _saveTextOrLink,
          ),
        ],
      ),
    );
  }
}

class _BentoCaptureTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color toneBg;
  final Color toneFg;
  final VoidCallback? onTap;

  const _BentoCaptureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.toneBg,
    required this.toneFg,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return EchoSurface(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: toneBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 19, color: toneFg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: pal.ink,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11.5, color: pal.inkSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the upgraded hybrid manual-text + AI-formula proofing & editing dialog.
Future<void> showProofingDialog(
  BuildContext context,
  WidgetRef ref,
  StudyItemModel item,
) {
  return showItemProofingEditor(context, ref, item);
}
