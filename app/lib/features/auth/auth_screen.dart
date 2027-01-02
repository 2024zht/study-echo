import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';

const _envApiBaseUrl = String.fromEnvironment('API_BASE_URL');

String defaultBackendBaseUrl() {
  if (_envApiBaseUrl.trim().isNotEmpty) {
    return _envApiBaseUrl.trim();
  }
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:8008/api/v1';
  }
  return 'http://127.0.0.1:8008/api/v1';
}

/// Editorial minimal Login / Register screen with collapsible server endpoint configuration.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _serverCtrl = TextEditingController(text: defaultBackendBaseUrl());
  final _emailCtrl = TextEditingController(
    text: kDebugMode ? 'na@gmail.com' : '',
  );
  final _passwordCtrl = TextEditingController();
  final _nameCtrl = TextEditingController(text: '小林');

  bool _isRegister = false;
  bool _showServerConfig = false;
  bool _loading = false;
  bool _autoRestoring = true;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    Future.microtask(_runAutoRestore);
  }

  Future<void> _runAutoRestore() async {
    final ok = await ref
        .read(studyStoreProvider.notifier)
        .restoreOrAutoLogin(defaultServerBaseUrl: defaultBackendBaseUrl());
    if (mounted && !ok) {
      setState(() => _autoRestoring = false);
    }
  }

  Future<void> _quickLoginTestAccount() async {
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      await ref.read(studyStoreProvider.notifier).devQuickLoginOnline(
            serverBaseUrl: _serverCtrl.text.trim(),
            email: 'na@gmail.com',
          );
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = '快捷登录失败：$e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _serverCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    final server = _serverCtrl.text.trim();
    if (email.isEmpty || password.length < 6) {
      setState(() => _errorText = '请输入有效邮箱与至少 6 位密码');
      return;
    }

    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      final notifier = ref.read(studyStoreProvider.notifier);
      if (_isRegister) {
        await notifier.registerOnline(
          serverBaseUrl: server,
          email: email,
          password: password,
          displayName: _nameCtrl.text.trim().isEmpty
              ? email.split('@').first
              : _nameCtrl.text.trim(),
        );
      } else {
        await notifier.loginOnline(
          serverBaseUrl: server,
          email: email,
          password: password,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = '连接或认证失败：$e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    if (_autoRestoring) {
      return Scaffold(
        backgroundColor: pal.canvas,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EchoBrandMark(size: 48),
              const SizedBox(height: 16),
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
              const SizedBox(height: 12),
              Text(
                '正在连接账号并同步资料…',
                style: TextStyle(fontSize: 13, color: pal.inkSecondary),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: pal.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: EchoBrandMark(size: 48),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    '知响 StudyEcho',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '白天随手收集，睡前安静听题，次日独立验真。',
                    style: TextStyle(
                      fontSize: 14.5,
                      color: pal.inkSecondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 28),
                  EchoSurface(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        EchoSegmentedControl<bool>(
                          items: const [(false, '登录'), (true, '注册新账号')],
                          selected: _isRegister,
                          onChanged: (v) => setState(() {
                            _isRegister = v;
                            _errorText = null;
                          }),
                        ),
                        const SizedBox(height: 18),
                        if (_isRegister) ...[
                          TextField(
                            controller: _nameCtrl,
                            decoration: const InputDecoration(
                              labelText: '昵称',
                              hintText: '例如：小林',
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        TextField(
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: '邮箱',
                            hintText: 'name@example.com',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _passwordCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: '密码',
                            hintText: '至少 6 位字符',
                          ),
                        ),
                        const SizedBox(height: 10),
                        // Collapsible server URL keeps the welcome surface clean
                        GestureDetector(
                          onTap: () => setState(
                            () => _showServerConfig = !_showServerConfig,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Icon(
                                  _showServerConfig
                                      ? Icons.keyboard_arrow_down
                                      : Icons.keyboard_arrow_right,
                                  size: 16,
                                  color: pal.inkMuted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '同步服务器设置',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: pal.inkSecondary,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  _serverCtrl.text
                                      .replaceFirst('http://', '')
                                      .replaceFirst('/api/v1', ''),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: pal.inkMuted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_showServerConfig) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: _serverCtrl,
                            decoration: const InputDecoration(
                              labelText: '后端 API 地址',
                              helperText: '模拟器默认 10.0.2.2:8008，真机填局域网 IP',
                            ),
                          ),
                        ],
                        if (_errorText != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: pal.terracottaBg,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              _errorText!,
                              style: TextStyle(
                                color: pal.terracottaFg,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        EchoPrimaryButton(
                          label: _isRegister ? '创建账号并开启同步' : '登录并同步',
                          onPressed: _submit,
                          loading: _loading,
                          fullWidth: true,
                        ),
                        if (kDebugMode && !_isRegister) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: EchoSecondaryButton(
                              label: '一键登录测试账号（test）',
                              icon: Icons.bolt_rounded,
                              onPressed:
                                  _loading ? null : _quickLoginTestAccount,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: EchoPressable(
                      onTap: _loading
                          ? null
                          : () => ref
                              .read(studyStoreProvider.notifier)
                              .enterOfflineDemoMode(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(
                          '先离线体验全部功能 →',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: pal.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
