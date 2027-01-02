import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/layout/adaptive_scaffold.dart';
import 'package:studyecho_app/core/platform/share_intent_service.dart';
import 'package:studyecho_app/core/theme/app_theme.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';
import 'package:studyecho_app/features/auth/auth_screen.dart';
import 'package:studyecho_app/features/capture/quick_add_sheet.dart';
import 'package:studyecho_app/features/library/library_screen.dart';
import 'package:studyecho_app/features/playlist/playlist_screen.dart';
import 'package:studyecho_app/features/reader/reader_screen.dart';
import 'package:studyecho_app/features/settings/settings_screen.dart';
import 'package:studyecho_app/features/today/today_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: StudyEchoApp()));
}

class StudyEchoApp extends ConsumerWidget {
  const StudyEchoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(studyStoreProvider);
    return MaterialApp(
      title: '知响 StudyEcho',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: store.isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: store.isAuthenticated ? const _MainShell() : const AuthScreen(),
    );
  }
}

class _MainShell extends ConsumerStatefulWidget {
  const _MainShell();

  @override
  ConsumerState<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<_MainShell> {
  final ShareIntentService _shareService = ShareIntentService();
  int _selectedIndex = 0;
  bool _railExtended = false;

  @override
  void initState() {
    super.initState();
    _shareService.listen(_handleIncomingShare);
    unawaited(_checkInitialShare());
  }

  Future<void> _checkInitialShare() async {
    final payload = await _shareService.fetchInitial();
    if (payload != null && mounted) {
      _handleIncomingShare(payload);
    }
  }

  void _handleIncomingShare(SharedIncomingPayload payload) {
    if (!mounted) return;
    if (payload.type == 'image' && payload.path != null) {
      unawaited(
        ingestLocalImagePath(
          context: context,
          ref: ref,
          sourcePath: payload.path!,
        ),
      );
    } else if (payload.type == 'text' && payload.text != null) {
      final raw = payload.text!.trim();
      final isLink = raw.startsWith('http://') || raw.startsWith('https://');
      showEchoSnackBar(
        context,
        message: isLink
            ? '已接收分享链接，请补充题目截图后再执行识别（未标记为已识别）。'
            : '已接收分享文字，可在快速添加中补充编辑。',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      TodayScreen(
        onOpenItemForPractice: (itemId) {
          ref.read(practiceSessionProvider.notifier).selectItem(itemId);
          setState(() => _selectedIndex = 1);
        },
        onOpenPlaylist: () => setState(() => _selectedIndex = 2),
        onOpenProofing: (item) => showProofingDialog(context, ref, item),
      ),
      const LibraryScreen(),
      const PlaylistScreen(),
      const ReaderScreen(),
      const SettingsScreen(),
    ];

    final ocrStatus = ref.watch(
      studyStoreProvider.select((s) => s.activeOcrStatus),
    );
    final pal = EchoPalette.of(context);

    return AdaptiveScaffold(
      selectedIndex: _selectedIndex,
      railExtended: _railExtended,
      onToggleRail: () => setState(() => _railExtended = !_railExtended),
      onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
      onQuickAddPressed: () => showQuickAddSheet(context, ref),
      body: Column(
        children: [
          if (ocrStatus != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                color: pal.slateBg,
                border: Border(bottom: BorderSide(color: pal.border)),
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
                      ocrStatus,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: pal.slateFg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _selectedIndex,
              children: pages,
            ),
          ),
        ],
      ),
    );
  }
}
