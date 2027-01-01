import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';

/// Alibaba Cloud DashScope CosyVoice v2 Preset Voices + Instant Voice Cloning Studio.
class VoiceStudioPage extends ConsumerStatefulWidget {
  const VoiceStudioPage({super.key});

  @override
  ConsumerState<VoiceStudioPage> createState() => _VoiceStudioPageState();
}

class _VoiceStudioPageState extends ConsumerState<VoiceStudioPage> {
  final _apiKeyCtrl = TextEditingController();
  final _cloneNameCtrl = TextEditingController(text: '我的专属学习声线');
  final _audioUrlCtrl = TextEditingController();
  final AudioPlayer _previewPlayer = AudioPlayer();

  bool _loading = true;
  bool _savingKey = false;
  bool _showKeyEditor = false;
  bool _cloning = false;
  bool _consentChecked = false;
  String? _selectedAudioPath;
  String? _previewingVoiceId;

  bool _dashscopeConfigured = false;
  String? _maskedKey;
  String _activeVoiceId = 'longxiaochun_v2';
  List<Map<String, dynamic>> _presets = [];
  List<Map<String, dynamic>> _cloned = [];

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadVoices);
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _cloneNameCtrl.dispose();
    _audioUrlCtrl.dispose();
    _previewPlayer.dispose();
    super.dispose();
  }

  Future<void> _loadVoices() async {
    final store = ref.read(studyStoreProvider);
    if (!store.isOnlineSession) {
      if (mounted) {
        setState(() => _loading = false);
      }
      return;
    }
    setState(() => _loading = true);
    try {
      final res =
          await ref.read(studyStoreProvider.notifier).apiClient.listVoices();
      if (!mounted) return;
      setState(() {
        _presets = (res['presets'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _cloned = (res['cloned'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _activeVoiceId = res['active_voice_id']?.toString() ?? 'longxiaochun_v2';
        _dashscopeConfigured = res['dashscope_configured'] == true;
        _maskedKey = res['dashscope_key_masked']?.toString();
        _showKeyEditor = !_dashscopeConfigured;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('加载音色列表失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveApiKey() async {
    final key = _apiKeyCtrl.text.trim();
    if (key.length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入有效的阿里云百炼 DashScope API Key（以 sk- 开头）。')),
      );
      return;
    }
    setState(() => _savingKey = true);
    try {
      final notifier = ref.read(studyStoreProvider.notifier);
      final res = await notifier.apiClient.saveDashScopeKey(key);
      _apiKeyCtrl.clear();
      await notifier.refreshAllFromBackend();
      if (mounted) {
        setState(() {
          _dashscopeConfigured = true;
          _maskedKey = res['dashscope_key_masked']?.toString();
          _showKeyEditor = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message']?.toString() ?? '阿里云 API Key 已保存'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存 API Key 失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingKey = false);
    }
  }

  Future<void> _selectVoice(String voiceId, String voiceName) async {
    try {
      final notifier = ref.read(studyStoreProvider.notifier);
      await notifier.apiClient.selectActiveVoice(voiceId);
      setState(() => _activeVoiceId = voiceId);
      await notifier.refreshAllFromBackend();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已切换知识点播报音色为：$voiceName')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('切换音色失败：$e')),
        );
      }
    }
  }

  Future<void> _previewVoice(String voiceId) async {
    setState(() => _previewingVoiceId = voiceId);
    try {
      final bytes = await ref
          .read(studyStoreProvider.notifier)
          .apiClient
          .fetchVoicePreviewBytes(voiceId);
      if (bytes.isEmpty) return;
      final dir = await getTemporaryDirectory();
      final isWav = bytes.length >= 4 &&
          bytes[0] == 0x52 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x46;
      final tmp = File(
        p.join(
          dir.path,
          'voice_preview_${voiceId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.${isWav ? 'wav' : 'mp3'}',
        ),
      );
      await tmp.writeAsBytes(bytes, flush: true);
      await _previewPlayer.setFilePath(tmp.path);
      await _previewPlayer.play();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('试听失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _previewingVoiceId = null);
    }
  }

  Future<void> _pickAudioFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['wav', 'mp3', 'm4a', 'aac', 'ogg'],
    );
    if (files.isNotEmpty && files.first.path != null) {
      setState(() => _selectedAudioPath = files.first.path);
    }
  }

  Future<void> _runClone() async {
    if (!_consentChecked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先勾选声纹使用授权确认。')),
      );
      return;
    }
    if (_selectedAudioPath == null && _audioUrlCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请选择一段 5–15 秒的本地录音文件，或填写公网音频 URL。')),
      );
      return;
    }
    setState(() => _cloning = true);
    try {
      final notifier = ref.read(studyStoreProvider.notifier);
      final res = await notifier.apiClient.cloneVoice(
        name: _cloneNameCtrl.text.trim().isEmpty
            ? '我的克隆音色'
            : _cloneNameCtrl.text.trim(),
        consentConfirmed: true,
        filePath: _selectedAudioPath,
        audioUrl: _audioUrlCtrl.text.trim().isEmpty
            ? null
            : _audioUrlCtrl.text.trim(),
      );
      await _loadVoices();
      await notifier.refreshAllFromBackend();
      if (mounted) {
        setState(() {
          _selectedAudioPath = null;
          _audioUrlCtrl.clear();
        });
        final voice = Map<String, dynamic>.from(res['voice'] as Map);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('声音复刻成功！「${voice['name']}」已自动设为当前播报音色。'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('声音复刻失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _cloning = false);
    }
  }

  Future<void> _deleteCloned(String profileId, String name) async {
    try {
      final notifier = ref.read(studyStoreProvider.notifier);
      await notifier.apiClient.deleteClonedVoice(profileId);
      await _loadVoices();
      await notifier.refreshAllFromBackend();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已删除克隆音色「$name」及参考音频。')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('删除失败：$e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final store = ref.watch(studyStoreProvider);

    return Scaffold(
      backgroundColor: pal.canvas,
      appBar: AppBar(
        backgroundColor: pal.surface,
        surfaceTintColor: Colors.transparent,
        title: const Text('语音音色与声音克隆'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: pal.border),
        ),
      ),
      body: !store.isOnlineSession
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: EchoEmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: '请先登录在线账号',
                  subtitle: '阿里云 CosyVoice v2 音色合成与声音复刻需要连接后端服务。',
                ),
              ),
            )
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
                  children: [
                    // 1. Alibaba Cloud DashScope API Key Card
                    EchoSurface(
                      padding: const EdgeInsets.all(16),
                      borderColor: _dashscopeConfigured
                          ? pal.sageFg.withValues(alpha: 0.4)
                          : pal.amberFg.withValues(alpha: 0.45),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                _dashscopeConfigured
                                    ? Icons.verified_rounded
                                    : Icons.key_rounded,
                                size: 20,
                                color: _dashscopeConfigured
                                    ? pal.sageFg
                                    : pal.amberFg,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '阿里云百炼 · CosyVoice v2',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: pal.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _dashscopeConfigured
                                          ? '已配置 API Key（$_maskedKey），合成与声音复刻均已就绪'
                                          : '填入阿里云百炼 DASHSCOPE_API_KEY 即可启用真人级语音与声音复刻',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: pal.inkSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              EchoSecondaryButton(
                                label: _showKeyEditor ? '收起' : '配置 Key',
                                height: 32,
                                onPressed: () => setState(
                                  () => _showKeyEditor = !_showKeyEditor,
                                ),
                              ),
                            ],
                          ),
                          if (_showKeyEditor) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: _apiKeyCtrl,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: '阿里云百炼 API Key (DASHSCOPE_API_KEY)',
                                hintText: 'sk-xxxxxxxxxxxxxxxxxxxxxxxx',
                                helperText:
                                    '可在阿里云百炼控制台 → API-KEY 管理创建，仅保存在您的本地后端',
                              ),
                            ),
                            const SizedBox(height: 10),
                            EchoPrimaryButton(
                              label: '保存并启用阿里云 CosyVoice v2',
                              loading: _savingKey,
                              height: 38,
                              fullWidth: true,
                              onPressed: _saveApiKey,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // 2. Built-in CosyVoice v2 Initial Preset Voices
                    EchoSectionHeader(
                      title: '初始内置音色（阿里云 CosyVoice v2）',
                      count: _presets.length,
                    ),
                    const SizedBox(height: 8),
                    for (final v in _presets)
                      _buildVoiceTile(pal, v, isCloned: false),
                    const SizedBox(height: 20),

                    // 3. User's Cloned Voices
                    EchoSectionHeader(
                      title: '我的专属克隆音色',
                      count: _cloned.length,
                    ),
                    const SizedBox(height: 8),
                    if (_cloned.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          '还没有克隆音色。用下方卡片上传 5–15 秒清晰人声，3–10 秒即可生成您的专属背书声线。',
                          style: TextStyle(fontSize: 13, color: pal.inkSecondary),
                        ),
                      )
                    else
                      for (final v in _cloned)
                        _buildVoiceTile(pal, v, isCloned: true),

                    const SizedBox(height: 12),
                    // 4. Create New Cloned Voice Card
                    EchoSurface(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.record_voice_over_outlined,
                                  size: 19, color: pal.ink),
                              const SizedBox(width: 8),
                              Text(
                                '新建声音克隆（CosyVoice v2 声音复刻）',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: pal.ink,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: pal.amberBg.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              '推荐朗读示例（用手机录音机在安静环境录 8–15 秒，保存为 wav / mp3 / m4a）：\n“实事求是、群众路线、独立自主，是毛泽东思想活的灵魂。今晚我们在安静的节奏里，把每一个核心考点记牢。”',
                              style: TextStyle(
                                fontSize: 12,
                                color: pal.ink,
                                height: 1.5,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _cloneNameCtrl,
                            decoration: const InputDecoration(
                              labelText: '专属音色名称',
                              hintText: '例如：我自己的声音 / 睡前伴读声线',
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: EchoSecondaryButton(
                                  label: _selectedAudioPath != null
                                      ? '已选：${p.basename(_selectedAudioPath!)}'
                                      : '选择 5–15 秒人声录音文件',
                                  icon: Icons.audio_file_outlined,
                                  height: 40,
                                  onPressed: _pickAudioFile,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _audioUrlCtrl,
                            decoration: const InputDecoration(
                              labelText: '或粘贴公网音频直链（可选，如 OSS 链接）',
                              hintText: 'https://.../sample.wav',
                            ),
                          ),
                          const SizedBox(height: 8),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: _consentChecked,
                            onChanged: (v) =>
                                setState(() => _consentChecked = v == true),
                            title: Text(
                              '我确认已获得该声音的合法使用授权，仅用于本人学习播报，不用于冒充他人。',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: pal.inkSecondary,
                                height: 1.4,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          EchoPrimaryButton(
                            label: '开始声音复刻（阿里云 CosyVoice v2）',
                            icon: Icons.auto_awesome_rounded,
                            loading: _cloning,
                            fullWidth: true,
                            height: 44,
                            onPressed: _cloning ? null : _runClone,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildVoiceTile(
    EchoPalette pal,
    Map<String, dynamic> v, {
    required bool isCloned,
  }) {
    final id = v['id']?.toString() ?? '';
    final name = v['name']?.toString() ?? id;
    final style = v['style']?.toString() ?? '';
    final scene = v['scene']?.toString() ?? '';
    final selected = id == _activeVoiceId;
    final previewing = _previewingVoiceId == id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: EchoSurface(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        borderColor: selected ? pal.ink : null,
        onTap: () => _selectVoice(id, name),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 20,
              color: selected ? pal.ink : pal.inkMuted,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: pal.ink,
                        ),
                      ),
                      const SizedBox(width: 6),
                      EchoTag(
                        label: isCloned ? '克隆专属' : (v['gender']?.toString() ?? '预设'),
                        tone: isCloned ? EchoTagTone.sage : EchoTagTone.slate,
                      ),
                      if (selected) ...[
                        const SizedBox(width: 6),
                        const EchoTag(label: '当前使用', tone: EchoTagTone.amber),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$style · $scene',
                    style: TextStyle(fontSize: 12, color: pal.inkSecondary),
                  ),
                ],
              ),
            ),
            EchoSecondaryButton(
              label: previewing ? '合成中…' : '试听',
              icon: Icons.volume_up_outlined,
              height: 32,
              onPressed: previewing ? null : () => _previewVoice(id),
            ),
            if (isCloned) ...[
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '删除克隆音色',
                onPressed: () => _deleteCloned(
                  v['profile_id']?.toString() ?? id,
                  name,
                ),
                icon: Icon(Icons.delete_outline,
                    size: 18, color: pal.inkMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
