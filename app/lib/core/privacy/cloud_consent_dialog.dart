import 'package:material_ui/material_ui.dart';

/// First-time cloud AI processing consent dialog required by PRD Section 5.
Future<bool> showCloudConsentDialog(
  BuildContext context, {
  required String scopeDescription,
  required String purposeDescription,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.privacy_tip_outlined, size: 32),
      title: const Text('云端处理隐私说明'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '在将你的学习资料发送给云端服务处理前，请确认发送范围与用途：',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text('• 发送范围：$scopeDescription'),
            const SizedBox(height: 6),
            Text('• 处理用途：$purposeDescription'),
            const SizedBox(height: 6),
            const Text('• 最小化原则：仅发送当前选中的图片、文本摘录或播报文字，不上传无关资料。'),
            const SizedBox(height: 12),
            const Text(
              '若暂不同意，你仍可正常使用手动录入、查阅已有内容、重做错题与已下载音频离线播放。',
              style: TextStyle(fontSize: 13),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('暂不同意（仅本地）'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('同意并继续'),
        ),
      ],
    ),
  );
  return result ?? false;
}
