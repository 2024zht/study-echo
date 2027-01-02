import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:studyecho_app/data/sync/sync_coordinator.dart';
import 'package:studyecho_app/features/playlist/bedtime_audio_engine.dart';
import 'package:studyecho_app/features/voices/voice_studio_page.dart';

/// Apple Settings-inspired Account, Sync, Dual-Version Conflict & Privacy Center (F05 / A07 / A12).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  (String, EchoTagTone) _syncBadge(StudyState s) {
    if (s.isOfflineDemoMode) return ('离线体验', EchoTagTone.neutral);
    switch (s.syncState) {
      case SyncConnectionState.onlineWs:
        return ('实时在线', EchoTagTone.sage);
      case SyncConnectionState.syncing:
        return ('同步中', EchoTagTone.slate);
      case SyncConnectionState.connecting:
        return ('连接中', EchoTagTone.slate);
      case SyncConnectionState.error:
        return ('同步异常', EchoTagTone.terracotta);
      case SyncConnectionState.offline:
        return ('离线 · 待传 ${s.pendingOutboxCount}', EchoTagTone.amber);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(studyStoreProvider);
    final notifier = ref.read(studyStoreProvider.notifier);
    final pal = EchoPalette.of(context);
    final (syncText, syncTone) = _syncBadge(store);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
      children: [
        Text('我的', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 16),

        // Account Hero Card
        EchoSurface(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: pal.ctaBg,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Text(
                  (store.displayName ?? '小').substring(0, 1),
                  style: TextStyle(
                    color: pal.ctaFg,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          store.displayName ?? '未登录',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: pal.ink,
                          ),
                        ),
                        const SizedBox(width: 8),
                        EchoTag(label: syncText, tone: syncTone),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      store.currentAccountEmail ?? '本地账号隔离存储',
                      style: TextStyle(fontSize: 12.5, color: pal.inkSecondary),
                    ),
                  ],
                ),
              ),
              EchoSecondaryButton(
                label: '切换',
                height: 34,
                onPressed: () async {
                  final pending = store.pendingOutboxCount;
                  if (pending > 0) {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('存在未同步内容'),
                        content:
                            Text('当前账号有 $pending 条离线编辑尚未同步至云端，确定退出并切换账号吗？'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('取消'),
                          ),
                          EchoPrimaryButton(
                            label: '仍然退出',
                            height: 36,
                            onPressed: () => Navigator.of(ctx).pop(true),
                          ),
                        ],
                      ),
                    );
                    if (ok != true) return;
                  }
                  ref
                      .read(bedtimeAudioControllerProvider.notifier)
                      .clearCacheInMemory();
                  await notifier.logoutAndSwitchAccount(wipeCache: false);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Personal BYOK API Key Card (each user configures their own DashScope key)
        if (store.isOnlineSession) ...[
          const _PersonalApiKeyCard(),
          const SizedBox(height: 20),
        ],

        // Dual-version conflict resolution cards (A07)
        if (store.conflicts.isNotEmpty) ...[
          EchoSectionHeader(
            title: '待处理同步冲突（双版本保留）',
            count: store.conflicts.length,
          ),
          for (final c in store.conflicts)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: EchoSurface(
                borderColor: pal.amberFg.withValues(alpha: 0.35),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const EchoTag(
                          label: '并发编辑冲突',
                          tone: EchoTagTone.amber,
                          icon: Icons.call_split_rounded,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            c.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: pal.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _DiffBox(
                      label: '本机离线版本',
                      text: c.localText,
                      bg: pal.slateBg,
                      accent: pal.slateFg,
                    ),
                    const SizedBox(height: 8),
                    _DiffBox(
                      label: '云端最新版本',
                      text: c.serverText,
                      bg: pal.surfaceMuted,
                      accent: pal.inkSecondary,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: EchoPrimaryButton(
                            label: '保留我的版本',
                            height: 38,
                            fullWidth: true,
                            onPressed: () =>
                                notifier.resolveConflict(c.id, keepLocal: true),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: EchoSecondaryButton(
                            label: '保留云端版本',
                            height: 38,
                            onPressed: () => notifier.resolveConflict(
                              c.id,
                              keepLocal: false,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
        ],

        // Grouped Preferences Surface
        const EchoSectionHeader(title: '显示与同步'),
        EchoSurface(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (store.isOnlineSession) ...[
                _SettingsRow(
                  icon: Icons.record_voice_over_outlined,
                  iconBg: pal.amberBg,
                  iconFg: pal.amberFg,
                  title: '语音音色与声音克隆（阿里云 CosyVoice v2）',
                  subtitle: store.dashscopeConfigured
                      ? '当前音色：${store.activeVoiceName} · 阿里云 API 已启用'
                      : '当前音色：${store.activeVoiceName} · 点击填入阿里云 API Key 并复刻声线',
                  trailing: EchoSecondaryButton(
                    label: '管理',
                    height: 32,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const VoiceStudioPage(),
                      ),
                    ),
                  ),
                ),
                Divider(height: 1, indent: 56, color: pal.border),
                _SettingsRow(
                  icon: Icons.sync_rounded,
                  iconBg: pal.sageBg,
                  iconFg: pal.sageFg,
                  title: '立即双向同步',
                  subtitle: '待补传 Outbox：${store.pendingOutboxCount} 条',
                  trailing: EchoSecondaryButton(
                    label: '同步',
                    height: 32,
                    onPressed: () => notifier.refreshAllFromBackend(),
                  ),
                ),
                Divider(height: 1, indent: 56, color: pal.border),
              ],
              _SettingsRow(
                icon: Icons.dark_mode_outlined,
                iconBg: pal.slateBg,
                iconFg: pal.slateFg,
                title: '夜间深色护眼模式',
                subtitle: '睡前听单不强制亮屏',
                trailing: Switch(
                  value: store.isDarkMode,
                  onChanged: (_) => notifier.toggleDarkMode(),
                ),
              ),
              Divider(height: 1, indent: 56, color: pal.border),
              _SettingsRow(
                icon: Icons.privacy_tip_outlined,
                iconBg: pal.amberBg,
                iconFg: pal.amberFg,
                title: '允许云端 AI 处理',
                subtitle: '关闭后仍可手动记录、查阅与离线听单',
                trailing: Switch(
                  value: store.cloudConsentGranted,
                  onChanged: notifier.setCloudConsent,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Data Control Surface
        const EchoSectionHeader(title: '数据与存储'),
        EchoSurface(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _SettingsRow(
                icon: Icons.cleaning_services_outlined,
                iconBg: pal.surfaceMuted,
                iconFg: pal.inkSecondary,
                title: '清理本机缓存',
                subtitle: '仅清理已下载音频/预览缓存，不删云端原件',
                onTap: () async {
                  final uid = store.userId;
                  if (uid != null && !store.isOfflineDemoMode) {
                    final storage = await notifier.ensureStorage();
                    await storage.clearLocalCacheOnly(uid);
                  }
                  ref
                      .read(bedtimeAudioControllerProvider.notifier)
                      .clearCacheInMemory();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已清理本机缓存，云端原件完好无损。')),
                    );
                  }
                },
              ),
              Divider(height: 1, indent: 56, color: pal.border),
              _SettingsRow(
                icon: Icons.download_outlined,
                iconBg: pal.surfaceMuted,
                iconFg: pal.inkSecondary,
                title: '导出错题与笔记',
                subtitle: '支持 Markdown / JSON 格式',
                onTap: () async {
                  if (store.isOnlineSession) {
                    try {
                      final res =
                          await notifier.apiClient.exportData(fmt: 'markdown');
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('已导出 ${res['item_count']} 条资料。'),
                          ),
                        );
                      }
                      return;
                    } catch (_) {}
                  }
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('离线模式下暂不可拉取云端导出，联网后可导出完整 Markdown。'),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DiffBox extends StatelessWidget {
  final String label;
  final String text;
  final Color bg;
  final Color accent;

  const _DiffBox({
    required this.label,
    required this.text,
    required this.bg,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            text,
            style: TextStyle(fontSize: 13.5, color: pal.ink, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _SettingsRow({
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 17, color: iconFg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: pal.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: pal.inkSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing ?? Icon(Icons.chevron_right_rounded, size: 18, color: pal.inkMuted),
        ],
      ),
    );
    if (onTap == null) return row;
    return EchoPressable(onTap: onTap, child: row);
  }
}

class _PersonalApiKeyCard extends ConsumerStatefulWidget {
  const _PersonalApiKeyCard();

  @override
  ConsumerState<_PersonalApiKeyCard> createState() =>
      _PersonalApiKeyCardState();
}

class _PersonalApiKeyCardState extends ConsumerState<_PersonalApiKeyCard> {
  final _keyCtrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _obscure = true;
  bool _hasPersonalKey = false;
  bool _serverDefault = false;
  String? _maskedKey;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadStatus);
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    try {
      final api = ref.read(studyStoreProvider.notifier).apiClient;
      final res = await api.listVoices();
      if (!mounted) return;
      setState(() {
        _hasPersonalKey = res['has_personal_key'] == true;
        _serverDefault = res['server_default_configured'] == true;
        _maskedKey = res['dashscope_key_masked']?.toString();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveKey() async {
    final raw = _keyCtrl.text.trim();
    if (raw.length < 8) {
      showEchoSnackBar(context, message: '请输入有效的阿里云百炼 API Key（以 sk- 开头）。');
      return;
    }
    setState(() => _saving = true);
    try {
      final notifier = ref.read(studyStoreProvider.notifier);
      final res = await notifier.apiClient.saveDashScopeKey(raw);
      await notifier.refreshAllFromBackend();
      if (!mounted) return;
      _keyCtrl.clear();
      setState(() {
        _hasPersonalKey = true;
        _maskedKey = res['dashscope_key_masked']?.toString();
        _saving = false;
      });
      showEchoSnackBar(
        context,
        message: res['message']?.toString() ?? 'API Key 已保存并生效！',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showEchoSnackBar(context, message: '保存失败：$e');
      }
    }
  }

  Future<void> _clearKey() async {
    setState(() => _saving = true);
    try {
      final notifier = ref.read(studyStoreProvider.notifier);
      final res = await notifier.apiClient.clearDashScopeKey();
      await notifier.refreshAllFromBackend();
      if (!mounted) return;
      setState(() {
        _hasPersonalKey = false;
        _maskedKey = res['dashscope_key_masked']?.toString();
        _saving = false;
      });
      showEchoSnackBar(context, message: '已清除个人 API Key。');
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showEchoSnackBar(context, message: '清除失败：$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final statusLabel = _loading
        ? '读取中…'
        : _hasPersonalKey
            ? '已配置个人 Key (${_maskedKey ?? 'sk-***'})'
            : _serverDefault
                ? '使用服务器默认'
                : '未配置 Key（填后开启 AI）';
    final statusTone = _hasPersonalKey
        ? EchoTagTone.sage
        : (_serverDefault ? EchoTagTone.slate : EchoTagTone.amber);

    return EchoSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.key_rounded, size: 17, color: pal.ink),
                  const SizedBox(width: 7),
                  Text(
                    'AI 模型与 API Key',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: pal.ink,
                    ),
                  ),
                ],
              ),
              EchoTag(label: statusLabel, tone: statusTone),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '填入你自己的阿里云百炼（DashScope）API Key，填一次即全局启用：拍照识图、AI 改公式、草稿纸逐步批改、PDF 扫描件转题库、以及 48kHz CosyVoice 语音与声音克隆（仅归当前账号使用）。',
            style: TextStyle(
              fontSize: 12.5,
              color: pal.inkSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _keyCtrl,
                  obscureText: _obscure,
                  enabled: !_saving,
                  decoration: InputDecoration(
                    hintText: _hasPersonalKey
                        ? '输入新 Key 可覆盖更新（sk-...）'
                        : '粘贴阿里云百炼 API Key（sk-...）',
                    isDense: true,
                    suffixIcon: IconButton(
                      tooltip: _obscure ? '显示' : '隐藏',
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              EchoPrimaryButton(
                label: '保存',
                height: 40,
                loading: _saving,
                onPressed: _saving ? null : _saveKey,
              ),
              if (_hasPersonalKey) ...[
                const SizedBox(width: 6),
                EchoSecondaryButton(
                  label: '清除',
                  height: 40,
                  onPressed: _saving ? null : _clearKey,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
