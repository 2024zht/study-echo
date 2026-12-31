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
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('原图已保存，可立即离开；正在后台准备识别。')),
    );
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
    var uploadRes = await notifier.apiClient.uploadImage(savedFile.path);
    if (uploadRes['duplicate_detected'] == true && context.mounted) {
      final keepAnyway = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('检测到重复图片'),
          content: const Text('资料库中已保存过相同图片，你可以查看已有内容或仍然重新保存一份。'),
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
      uploadRes =
          await notifier.apiClient.uploadImage(savedFile.path, forceSave: true);
    }

    final asset = Map<String, dynamic>.from(uploadRes['asset'] as Map);
    final assetId = asset['id'].toString();

    bool consented = ref.read(studyStoreProvider).cloudConsentGranted;
    if (!consented && context.mounted) {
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

    final ocrRes = await notifier.apiClient.retryOcr(assetId);
    final rawItems = (ocrRes['items'] as List<dynamic>? ?? []).whereType<Map>();
    for (final raw in rawItems) {
      final it = StudyItemModel.fromJson(Map<String, dynamic>.from(raw))
          .copyWith(localImagePath: savedFile.path);
      notifier.addItem(it);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ocrRes['message']?.toString() ?? '识别完成，请校对内容。'),
        ),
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
  }
}

class _QuickAddContent extends StatefulWidget {
  final WidgetRef parentRef;

  const _QuickAddContent({required this.parentRef});

  @override
  State<_QuickAddContent> createState() => _QuickAddContentState();
}

class _QuickAddContentState extends State<_QuickAddContent> {
  final _textCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _subjectCtrl = TextEditingController(text: '马原');
  bool _busy = false;

  @override
  void dispose() {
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
      final subj = _subjectCtrl.text.trim();
      if (mounted) Navigator.of(context).pop();
      await ingestLocalImagePath(
        // ignore: use_build_context_synchronously
        context: widget.parentRef.context,
        ref: widget.parentRef,
        sourcePath: pickedPath,
        subject: subj.isEmpty ? null : subj,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('链接已保存，请补充题目截图后再执行识别（未标记为已识别）。')),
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存至资料库。')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return Padding(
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
            '先保原图再识别，无需先选分类。',
            style: TextStyle(fontSize: 13, color: pal.inkSecondary),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _BentoCaptureTile(
                  icon: Icons.photo_library_outlined,
                  title: '导入截图',
                  subtitle: '相册 / 刷题图',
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
                  subtitle: '纸质题 / 板书',
                  toneBg: pal.amberBg,
                  toneFg: pal.amberFg,
                  onTap: _busy ? null : () => _pickImage(camera: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(labelText: '标题（可选）'),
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
            decoration: const InputDecoration(labelText: '学科（可选，如 马原 / 毛概 / 408）'),
          ),
          const SizedBox(height: 16),
          EchoPrimaryButton(
            label: '保存到知响',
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

/// Editorial proofing dialog with original image frame, uncertain spans, split, and answer confirmation.
Future<void> showProofingDialog(
  BuildContext context,
  WidgetRef ref,
  StudyItemModel item,
) {
  final stemCtrl = TextEditingController(text: item.stem);
  final ansCtrl = TextEditingController(text: item.confirmedAnswer ?? '');
  final noteCtrl = TextEditingController(text: item.personalNote ?? '');

  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final pal = EchoPalette.of(ctx);
      return AlertDialog(
        title: Text('对照校对 · ${item.title ?? '未命名'}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.localImagePath != null &&
                    File(item.localImagePath!).existsSync()) ...[
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pal.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.file(
                      File(item.localImagePath!),
                      height: 160,
                      width: double.infinity,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (item.uncertainSpans.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(11),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: pal.amberBg,
                      borderRadius: BorderRadius.circular(9),
                      border: Border(
                        left: BorderSide(color: pal.amberFg, width: 3),
                      ),
                    ),
                    child: Text(
                      '存疑提示：请重点核对否定词/公式 → ${item.uncertainSpans.map((e) => e.text).join('、')}',
                      style: TextStyle(color: pal.amberFg, fontSize: 12.5),
                    ),
                  ),
                TextField(
                  controller: stemCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: '题干 / 正文'),
                ),
                const SizedBox(height: 12),
                if (item.aiSuggestedAnswer != null &&
                    item.confirmedAnswer == null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        EchoTag(
                          label: 'AI 建议·未确认：${item.aiSuggestedAnswer}',
                          tone: EchoTagTone.slate,
                        ),
                        const SizedBox(width: 8),
                        EchoSecondaryButton(
                          label: '采纳并确认',
                          height: 30,
                          onPressed: () =>
                              ansCtrl.text = item.aiSuggestedAnswer!,
                        ),
                      ],
                    ),
                  ),
                TextField(
                  controller: ansCtrl,
                  decoration: const InputDecoration(
                    labelText: '已确认标准答案（留空则不自动判分）',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: '个人笔记（可选）'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              final txt = stemCtrl.text.trim();
              final mid = txt.length ~/ 2;
              final part1 = txt.isEmpty ? '拆分第 1 题' : txt.substring(0, mid);
              final part2 = txt.isEmpty ? '拆分第 2 题' : txt.substring(mid);
              final notifier = ref.read(studyStoreProvider.notifier);
              notifier.updateItem(
                item.copyWith(stem: part1, title: '${item.title ?? '题目'} (1)'),
              );
              notifier.addItem(
                StudyItemModel(
                  id: 'split-${const Uuid().v4()}',
                  itemType: item.itemType,
                  sourceAssetId: item.sourceAssetId,
                  localImagePath: item.localImagePath,
                  sourceStatus: item.sourceStatus,
                  title: '${item.title ?? '题目'} (2)',
                  stem: part2,
                  subject: item.subject,
                  reviewState: 'needs_review',
                ),
              );
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已拆分为 2 条独立内容，均保留原图入口。')),
              );
            },
            child: const Text('拆分为两题'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          EchoPrimaryButton(
            label: '保存为可使用',
            height: 38,
            onPressed: () {
              final confirmed = ansCtrl.text.trim();
              final updated = item.copyWith(
                stem: stemCtrl.text.trim(),
                confirmedAnswer: confirmed.isEmpty ? null : confirmed,
                clearConfirmedAnswer: confirmed.isEmpty,
                personalNote: noteCtrl.text.trim(),
                reviewState: 'ready',
                contentVersion: item.contentVersion + 1,
                version: item.version + 1,
              );
              ref.read(studyStoreProvider.notifier).updateItem(updated);
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('校对已保存，关联旧音频将自动标为待更新。')),
              );
            },
          ),
        ],
      );
    },
  );
}
