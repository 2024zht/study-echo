import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/network/fsrs_api.dart';
import 'package:studyecho_app/core/ui/echo_math_text.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';
import 'package:studyecho_app/data/state/study_providers.dart';

class _FsrsGoalData {
  final String examName;
  final String? examTargetDate;
  final int? daysRemaining;
  final bool sprintMode;
  final bool sprintActive;
  final int dailyReviewCap;

  const _FsrsGoalData({
    this.examName = '考研冲刺',
    this.examTargetDate,
    this.daysRemaining,
    this.sprintMode = true,
    this.sprintActive = false,
    this.dailyReviewCap = 30,
  });

  factory _FsrsGoalData.fromJson(Map<String, dynamic> json) {
    return _FsrsGoalData(
      examName: json['exam_name']?.toString() ?? '考研冲刺',
      examTargetDate: json['exam_target_date']?.toString(),
      daysRemaining: (json['days_remaining'] as num?)?.toInt(),
      sprintMode: json['sprint_mode'] != false,
      sprintActive: json['sprint_active'] == true,
      dailyReviewCap: (json['daily_review_cap'] as num?)?.toInt() ?? 30,
    );
  }
}

class _FsrsDueCard {
  final String studyItemId;
  final String? title;
  final String stem;
  final String? subject;
  final String itemType;
  final String? confirmedAnswer;
  final String? explanation;
  final double retrievabilityPct;
  final double stability;
  final double difficulty;
  final String state;
  final int reps;
  final int lapses;
  final Map<String, int> previewDays;

  const _FsrsDueCard({
    required this.studyItemId,
    this.title,
    required this.stem,
    this.subject,
    required this.itemType,
    this.confirmedAnswer,
    this.explanation,
    required this.retrievabilityPct,
    required this.stability,
    required this.difficulty,
    required this.state,
    required this.reps,
    required this.lapses,
    required this.previewDays,
  });

  factory _FsrsDueCard.fromJson(Map<String, dynamic> json) {
    final rawPreview = json['preview_days'] as Map? ?? const {};
    final parsedPreview = <String, int>{};
    rawPreview.forEach((k, v) {
      parsedPreview[k.toString()] = (v as num?)?.toInt() ?? 0;
    });
    return _FsrsDueCard(
      studyItemId: json['study_item_id']?.toString() ?? '',
      title: json['title']?.toString(),
      stem: json['stem']?.toString() ?? '',
      subject: json['subject']?.toString(),
      itemType: json['item_type']?.toString() ?? 'question',
      confirmedAnswer: json['confirmed_answer']?.toString(),
      explanation: json['explanation']?.toString(),
      retrievabilityPct: (json['retrievability_pct'] as num?)?.toDouble() ?? 0,
      stability: (json['stability'] as num?)?.toDouble() ?? 0,
      difficulty: (json['difficulty'] as num?)?.toDouble() ?? 0,
      state: json['state']?.toString() ?? 'new',
      reps: (json['reps'] as num?)?.toInt() ?? 0,
      lapses: (json['lapses'] as num?)?.toInt() ?? 0,
      previewDays: parsedPreview,
    );
  }
}

class _FsrsForecastDay {
  final String date;
  final int dayOffset;
  final int count;

  const _FsrsForecastDay({
    required this.date,
    required this.dayOffset,
    required this.count,
  });

  factory _FsrsForecastDay.fromJson(Map<String, dynamic> json) {
    return _FsrsForecastDay(
      date: json['date']?.toString() ?? '',
      dayOffset: (json['day_offset'] as num?)?.toInt() ?? 0,
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }
}

class _FsrsDashboardData {
  final _FsrsGoalData goal;
  final int dueCount;
  final int totalCards;
  final int reviewedTodayCount;
  final List<_FsrsDueCard> dueCards;
  final List<_FsrsForecastDay> forecast7d;

  const _FsrsDashboardData({
    required this.goal,
    required this.dueCount,
    required this.totalCards,
    required this.reviewedTodayCount,
    required this.dueCards,
    required this.forecast7d,
  });

  factory _FsrsDashboardData.fromJson(Map<String, dynamic> json) {
    final goalMap = json['goal'] is Map
        ? Map<String, dynamic>.from(json['goal'] as Map)
        : const <String, dynamic>{};
    final cards = (json['due_cards'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => _FsrsDueCard.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final forecast = (json['forecast_7d'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => _FsrsForecastDay.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return _FsrsDashboardData(
      goal: _FsrsGoalData.fromJson(goalMap),
      dueCount: (json['due_count'] as num?)?.toInt() ?? cards.length,
      totalCards: (json['total_cards'] as num?)?.toInt() ?? 0,
      reviewedTodayCount: (json['reviewed_today_count'] as num?)?.toInt() ?? 0,
      dueCards: cards,
      forecast7d: forecast,
    );
  }
}

String _formatIntervalLabel(int days, {bool isAgain = false}) {
  if (isAgain || days <= 0) return isAgain ? '10分钟' : '今天';
  if (days < 30) return '$days天';
  if (days < 365) {
    final months = (days / 30).toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
    return '$months月';
  }
  final years = (days / 365).toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
  return '$years年';
}

/// FSRS-5 Scientific Spaced Repetition + Exam Countdown Sprint Panel for TodayScreen.
class FsrsSprintPanel extends ConsumerStatefulWidget {
  const FsrsSprintPanel({super.key});

  @override
  ConsumerState<FsrsSprintPanel> createState() => _FsrsSprintPanelState();
}

class _FsrsSprintPanelState extends ConsumerState<FsrsSprintPanel> {
  _FsrsDashboardData? _dashboard;
  bool _loading = false;
  String? _error;
  bool _wasOnline = false;
  int _lastSyncedItemCount = -1;

  @override
  void initState() {
    super.initState();
    Future.microtask(_maybeLoadDashboard);
  }

  Future<void> _maybeLoadDashboard({bool force = false}) async {
    if (!mounted) return;
    final store = ref.read(studyStoreProvider);
    if (!store.isOnlineSession) {
      if (_dashboard != null || _error != null) {
        setState(() {
          _dashboard = null;
          _error = null;
          _loading = false;
        });
      }
      return;
    }
    if (_loading && !force) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(studyStoreProvider.notifier).apiClient;
      final raw = await api.getFsrsDashboard();
      if (!mounted) return;
      setState(() {
        _dashboard = _FsrsDashboardData.fromJson(raw);
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '暂时无法拉取 FSRS 调度数据';
      });
    }
  }

  Future<void> _openGoalDialog() async {
    final current = _dashboard?.goal ?? const _FsrsGoalData();
    final nameCtrl = TextEditingController(text: current.examName);
    final capCtrl = TextEditingController(text: '${current.dailyReviewCap}');
    DateTime? pickedDate = current.examTargetDate != null
        ? DateTime.tryParse(current.examTargetDate!)
        : null;
    bool sprintMode = current.sprintMode;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final pal = EchoPalette.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final dateLabel = pickedDate != null
                ? '${pickedDate!.year}-${pickedDate!.month.toString().padLeft(2, '0')}-${pickedDate!.day.toString().padLeft(2, '0')}'
                : '未设置日期';
            return AlertDialog(
              backgroundColor: pal.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: pal.border),
              ),
              title: Text(
                '考试倒计时与冲刺目标',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: pal.ink,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '目标考试名称',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: pal.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        hintText: '例如：2027 考研冲刺 / 期末考试',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '目标考试日期',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: pal.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: EchoSurface(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            radius: 10,
                            onTap: () async {
                              final now = DateTime.now();
                              final init = pickedDate ??
                                  now.add(const Duration(days: 45));
                              final chosen = await showDatePicker(
                                context: ctx,
                                initialDate: init.isBefore(now) ? now : init,
                                firstDate: now,
                                lastDate: DateTime(now.year + 5, 12, 31),
                              );
                              if (chosen != null) {
                                setDialogState(() => pickedDate = chosen);
                              }
                            },
                            child: Row(
                              children: [
                                Icon(
                                  Icons.calendar_today_outlined,
                                  size: 16,
                                  color: pal.inkSecondary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  dateLabel,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: pickedDate != null
                                        ? pal.ink
                                        : pal.inkMuted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (pickedDate != null) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () =>
                                setDialogState(() => pickedDate = null),
                            child: const Text('清除'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '每日科学复习上限',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: pal.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: capCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: '30',
                        suffixText: '张 / 天',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: sprintMode,
                      onChanged: (v) => setDialogState(() => sprintMode = v),
                      title: Text(
                        '考前 60 天冲刺压缩',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: pal.ink,
                        ),
                      ),
                      subtitle: Text(
                        '自动压缩长复习间隔，确保考前至少再练 2 轮且绝不排期至考试当天之后',
                        style: TextStyle(
                          fontSize: 12,
                          color: pal.inkSecondary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('取消'),
                ),
                EchoPrimaryButton(
                  label: '保存目标',
                  height: 36,
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved != true || !mounted) {
      nameCtrl.dispose();
      capCtrl.dispose();
      return;
    }

    final examName = nameCtrl.text.trim().isEmpty
        ? '考研冲刺'
        : nameCtrl.text.trim();
    final cap = (int.tryParse(capCtrl.text.trim()) ?? 30).clamp(1, 500);
    final formattedDate = pickedDate != null
        ? '${pickedDate!.year}-${pickedDate!.month.toString().padLeft(2, '0')}-${pickedDate!.day.toString().padLeft(2, '0')}'
        : null;
    nameCtrl.dispose();
    capCtrl.dispose();

    try {
      final api = ref.read(studyStoreProvider.notifier).apiClient;
      await api.updateFsrsGoal(
        examName: examName,
        examTargetDate: formattedDate,
        clearTargetDate: pickedDate == null,
        dailyReviewCap: cap,
        sprintMode: sprintMode,
      );
      await _maybeLoadDashboard(force: true);
      if (mounted) {
        showEchoSnackBar(context, message: '已更新考试目标与 FSRS 冲刺配置。');
      }
    } catch (_) {
      if (mounted) {
        showEchoSnackBar(context, message: '保存目标失败，请检查网络连接。');
      }
    }
  }

  Future<void> _openReviewModal() async {
    final dash = _dashboard;
    if (dash == null || dash.dueCards.isEmpty) return;
    final api = ref.read(studyStoreProvider.notifier).apiClient;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _FsrsReviewSheet(
        cards: dash.dueCards,
        goal: dash.goal,
        onSubmitRating: (itemId, rating) => api.submitFsrsReview(itemId, rating),
      ),
    );
    await _maybeLoadDashboard(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(studyStoreProvider);
    final pal = EchoPalette.of(context);

    // Refresh when online session turns on or item/mistake pool changes
    final poolSignature = state.items.length * 1000 + state.mistakes.length;
    if (state.isOnlineSession &&
        (!_wasOnline || poolSignature != _lastSyncedItemCount)) {
      _wasOnline = true;
      _lastSyncedItemCount = poolSignature;
      Future.microtask(() => _maybeLoadDashboard());
    } else if (!state.isOnlineSession && _wasOnline) {
      _wasOnline = false;
      _lastSyncedItemCount = -1;
    }

    // Graceful offline hint
    if (!state.isOnlineSession) {
      return EchoSurface(
        color: pal.surfaceMuted.withValues(alpha: 0.65),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: pal.border),
              ),
              child: Icon(
                Icons.psychology_alt_outlined,
                size: 18,
                color: pal.inkSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'FSRS 科学记忆调度',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: pal.ink,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const EchoTag(label: '离线提示', tone: EchoTagTone.neutral),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '登录在线账号后自动开启 FSRS-5 间隔记忆与考前冲刺压缩。',
                    style: TextStyle(
                      fontSize: 12,
                      color: pal.inkSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final dash = _dashboard;
    final goal = dash?.goal ?? const _FsrsGoalData();
    final hasFutureExam =
        goal.examTargetDate != null && (goal.daysRemaining ?? 0) > 0;
    final examArrived =
        goal.examTargetDate != null && (goal.daysRemaining ?? 1) <= 0;

    return EchoSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Exam Countdown Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: goal.sprintActive
                  ? pal.terracottaBg.withValues(alpha: 0.55)
                  : (hasFutureExam
                      ? pal.amberBg.withValues(alpha: 0.55)
                      : pal.surfaceMuted),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: goal.sprintActive
                    ? pal.terracottaFg.withValues(alpha: 0.22)
                    : (hasFutureExam
                        ? pal.amberFg.withValues(alpha: 0.22)
                        : pal.border),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  goal.sprintActive
                      ? Icons.local_fire_department_outlined
                      : Icons.flag_outlined,
                  size: 18,
                  color: goal.sprintActive
                      ? pal.terracottaFg
                      : (hasFutureExam ? pal.amberFg : pal.inkSecondary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (hasFutureExam) ...[
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '距离 ${goal.examName} 还有 ${goal.daysRemaining} 天',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: pal.ink,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            EchoTag(
                              label: goal.sprintActive
                                  ? '冲刺压缩已开启'
                                  : (goal.sprintMode ? '冲刺待触发' : '标准间隔'),
                              tone: goal.sprintActive
                                  ? EchoTagTone.terracotta
                                  : (goal.sprintMode
                                      ? EchoTagTone.amber
                                      : EchoTagTone.slate),
                            ),
                          ],
                        ),
                      ] else if (examArrived) ...[
                        Text(
                          '${goal.examName} 已到来 · 沉着应考',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: pal.ink,
                          ),
                        ),
                      ] else ...[
                        Text(
                          '设置目标考试倒计时',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: pal.ink,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '开启 60 天内冲刺压缩，确保考前高频稳固记忆',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: pal.inkSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                EchoSecondaryButton(
                  label: '设置目标',
                  height: 32,
                  onPressed: _openGoalDialog,
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Main FSRS Due Header + Actions
          if (_loading && dash == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: pal.inkSecondary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '正在计算 FSRS-5 记忆留存曲线…',
                    style: TextStyle(fontSize: 13, color: pal.inkSecondary),
                  ),
                ],
              ),
            )
          else if (_error != null && dash == null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    _error!,
                    style: TextStyle(fontSize: 13, color: pal.terracottaFg),
                  ),
                ),
                EchoSecondaryButton(
                  label: '重试',
                  height: 32,
                  onPressed: () => _maybeLoadDashboard(force: true),
                ),
              ],
            )
          else if (dash != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'FSRS 今日到期复习 (${dash.dueCount} 条)',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: pal.ink,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (_loading)
                            SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: pal.inkMuted,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '已纳管 ${dash.totalCards} 张记忆卡 · 今日已完成 ${dash.reviewedTodayCount} 次回忆',
                        style: TextStyle(
                          fontSize: 12,
                          color: pal.inkSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (dash.dueCount > 0)
                  EchoPrimaryButton(
                    label: '开始科学复习',
                    icon: Icons.play_arrow_rounded,
                    height: 38,
                    onPressed: _openReviewModal,
                  )
                else
                  EchoTag(
                    label: dash.totalCards > 0 ? '今日已清零' : '暂无纳管卡片',
                    tone: dash.totalCards > 0
                        ? EchoTagTone.sage
                        : EchoTagTone.neutral,
                    icon: dash.totalCards > 0
                        ? Icons.check_circle_outline_rounded
                        : Icons.layers_outlined,
                  ),
              ],
            ),

            // Compact 7-day forecast strip
            if (dash.forecast7d.isNotEmpty && dash.totalCards > 0) ...[
              const SizedBox(height: 14),
              _ForecastStrip(days: dash.forecast7d),
            ],
          ],
        ],
      ),
    );
  }
}

class _ForecastStrip extends StatelessWidget {
  final List<_FsrsForecastDay> days;

  const _ForecastStrip({required this.days});

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final maxCount = days.fold<int>(1, (acc, d) => d.count > acc ? d.count : acc);

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: pal.surfaceMuted.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '未来 7 天复习负荷预测',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: pal.inkMuted,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final d in days)
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${d.count}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: d.dayOffset == 0
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: d.count > 0 ? pal.ink : pal.inkMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: 14,
                        height: d.count == 0
                            ? 3
                            : (6 + (d.count / maxCount) * 20),
                        decoration: BoxDecoration(
                          color: d.dayOffset == 0
                              ? (d.count > 0 ? pal.terracottaFg : pal.sageFg)
                              : (d.count > 0 ? pal.slateFg : pal.border),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        d.dayOffset == 0 ? '今天' : '+${d.dayOffset}天',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: d.dayOffset == 0 ? pal.ink : pal.inkMuted,
                          fontWeight: d.dayOffset == 0
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Interactive FSRS-5 Flashcard Review Bottom Sheet.
class _FsrsReviewSheet extends StatefulWidget {
  final List<_FsrsDueCard> cards;
  final _FsrsGoalData goal;
  final Future<Map<String, dynamic>> Function(String itemId, int rating)
      onSubmitRating;

  const _FsrsReviewSheet({
    required this.cards,
    required this.goal,
    required this.onSubmitRating,
  });

  @override
  State<_FsrsReviewSheet> createState() => _FsrsReviewSheetState();
}

class _FsrsReviewSheetState extends State<_FsrsReviewSheet> {
  int _index = 0;
  bool _revealed = false;
  bool _submitting = false;
  int _completedCount = 0;
  int _againCount = 0;
  String? _lastFeedback;

  bool get _isDone => _index >= widget.cards.length;

  Future<void> _rate(int rating) async {
    if (_submitting || _isDone) return;
    final card = widget.cards[_index];
    setState(() {
      _submitting = true;
      _lastFeedback = null;
    });
    try {
      final res = await widget.onSubmitRating(card.studyItemId, rating);
      if (!mounted) return;
      final nextDays = (res['scheduled_days'] as num?)?.toInt() ?? 0;
      final compressed = res['sprint_compressed'] == true;
      final nextLabel = _formatIntervalLabel(nextDays, isAgain: rating == 1);
      setState(() {
        _submitting = false;
        _completedCount += 1;
        if (rating == 1) _againCount += 1;
        _lastFeedback = compressed
            ? '已按考前冲刺压缩排期：$nextLabel后再练'
            : '已排期：$nextLabel后再练';
        _index += 1;
        _revealed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _lastFeedback = '提交失败，请重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final total = widget.cards.length;
    final progress = total == 0 ? 1.0 : (_index / total).clamp(0.0, 1.0);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      decoration: BoxDecoration(
        color: pal.canvas,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(top: BorderSide(color: pal.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: pal.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Modal Header
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 12, 10),
            child: Row(
              children: [
                Text(
                  'FSRS 科学复习',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: pal.ink,
                  ),
                ),
                const SizedBox(width: 8),
                EchoTag(
                  label: _isDone ? '$total / $total' : '${_index + 1} / $total',
                  tone: EchoTagTone.neutral,
                ),
                if (widget.goal.sprintActive) ...[
                  const SizedBox(width: 6),
                  EchoTag(
                    label: '冲刺 ${widget.goal.daysRemaining}天',
                    tone: EchoTagTone.terracotta,
                  ),
                ],
                const Spacer(),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: pal.inkSecondary),
                ),
              ],
            ),
          ),

          // Hairline progress bar
          LinearProgressIndicator(
            value: _isDone ? 1.0 : progress,
            minHeight: 2.5,
            backgroundColor: pal.surfaceMuted,
            valueColor: AlwaysStoppedAnimation<Color>(pal.ink),
          ),

          if (_lastFeedback != null && !_isDone)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
              color: pal.surfaceMuted,
              child: Text(
                _lastFeedback!,
                style: TextStyle(
                  fontSize: 12,
                  color: pal.inkSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),

          Flexible(
            child: _isDone
                ? _buildDoneView(context, pal)
                : _buildCardView(context, pal, widget.cards[_index]),
          ),
        ],
      ),
    );
  }

  Widget _buildDoneView(BuildContext context, EchoPalette pal) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: pal.sageBg,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(Icons.check_rounded, size: 30, color: pal.sageFg),
          ),
          const SizedBox(height: 16),
          Text(
            '本轮科学复习已完成',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: pal.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '共完成 $_completedCount 张卡片'
            '${_againCount > 0 ? '，其中 $_againCount 张标记为「重来」将在 10 分钟后再次巩固' : '，记忆稳定度已全部更新'}。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              color: pal.inkSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 24),
          EchoPrimaryButton(
            label: '返回今日清单',
            fullWidth: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildCardView(
    BuildContext context,
    EchoPalette pal,
    _FsrsDueCard card,
  ) {
    final isNew = card.state == 'new';
    final rPct = card.retrievabilityPct.round();
    final rTone = isNew
        ? EchoTagTone.slate
        : (rPct >= 85
            ? EchoTagTone.sage
            : (rPct >= 60 ? EchoTagTone.amber : EchoTagTone.terracotta));
    final rLabel = isNew ? '新卡片' : '记忆留存 $rPct%';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Subject + Type + Retrievability R% pill
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (card.subject != null && card.subject!.trim().isNotEmpty)
                EchoTag(label: card.subject!, tone: EchoTagTone.slate),
              EchoTag(
                label: card.itemType == 'knowledge_card' ? '知识卡' : '错题卡片',
                tone: EchoTagTone.neutral,
              ),
              EchoTag(
                label: rLabel,
                tone: rTone,
                icon: isNew
                    ? Icons.auto_awesome_outlined
                    : Icons.memory_rounded,
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Stem Flashcard
          EchoSurface(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (card.title != null && card.title!.trim().isNotEmpty) ...[
                  Text(
                    card.title!,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: pal.ink,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                EchoMathText(
                  card.stem,
                  style: TextStyle(
                    fontSize: 15,
                    color: pal.ink,
                    height: 1.65,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          if (!_revealed) ...[
            EchoPrimaryButton(
              label: '显示答案 / 解析',
              icon: Icons.visibility_outlined,
              fullWidth: true,
              height: 48,
              onPressed: () => setState(() => _revealed = true),
            ),
          ] else ...[
            // Answer & Explanation Card
            EchoSurface(
              color: pal.sageBg.withValues(alpha: 0.45),
              borderColor: pal.sageFg.withValues(alpha: 0.22),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '参考答案',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: pal.sageFg,
                    ),
                  ),
                  const SizedBox(height: 6),
                  EchoMathText(
                    normalizeAnswerForMath(
                      (card.confirmedAnswer != null &&
                              card.confirmedAnswer!.trim().isNotEmpty)
                          ? card.confirmedAnswer!
                          : '暂无标准答案，请结合解析自行评估回忆质量',
                    ),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: pal.ink,
                      height: 1.55,
                    ),
                  ),
                  if (card.explanation != null &&
                      card.explanation!.trim().isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Divider(
                        height: 1,
                        color: pal.sageFg.withValues(alpha: 0.16),
                      ),
                    ),
                    Text(
                      '解析要点',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: pal.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    EchoMathText(
                      card.explanation!,
                      style: TextStyle(
                        fontSize: 14,
                        color: pal.ink,
                        height: 1.6,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 10),

            // Subtle DSR stats
            Text(
              '稳定度 S=${card.stability.toStringAsFixed(1)}天 · 难度 D=${card.difficulty.toStringAsFixed(1)} · 已练 ${card.reps} 次 · 遗忘 ${card.lapses} 次',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                color: pal.inkMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),

            const SizedBox(height: 14),

            // 4 Tactile FSRS Rating Buttons with Predicted Interval Labels
            Row(
              children: [
                Expanded(
                  child: _FsrsRatingButton(
                    label: '重来',
                    intervalLabel: _formatIntervalLabel(
                      card.previewDays['1'] ?? 0,
                      isAgain: true,
                    ),
                    bgColor: pal.terracottaBg,
                    fgColor: pal.terracottaFg,
                    enabled: !_submitting,
                    onTap: () => _rate(1),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _FsrsRatingButton(
                    label: '困难',
                    intervalLabel: _formatIntervalLabel(
                      card.previewDays['2'] ?? 1,
                    ),
                    bgColor: pal.amberBg,
                    fgColor: pal.amberFg,
                    enabled: !_submitting,
                    onTap: () => _rate(2),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _FsrsRatingButton(
                    label: '良好',
                    intervalLabel: _formatIntervalLabel(
                      card.previewDays['3'] ?? 3,
                    ),
                    bgColor: pal.sageBg,
                    fgColor: pal.sageFg,
                    enabled: !_submitting,
                    onTap: () => _rate(3),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _FsrsRatingButton(
                    label: '简单',
                    intervalLabel: _formatIntervalLabel(
                      card.previewDays['4'] ?? 9,
                    ),
                    bgColor: pal.slateBg,
                    fgColor: pal.slateFg,
                    enabled: !_submitting,
                    onTap: () => _rate(4),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FsrsRatingButton extends StatelessWidget {
  final String label;
  final String intervalLabel;
  final Color bgColor;
  final Color fgColor;
  final bool enabled;
  final VoidCallback onTap;

  const _FsrsRatingButton({
    required this.label,
    required this.intervalLabel,
    required this.bgColor,
    required this.fgColor,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return EchoPressable(
      onTap: enabled ? onTap : null,
      child: AnimatedOpacity(
        opacity: enabled ? 1.0 : 0.5,
        duration: const Duration(milliseconds: 120),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: fgColor.withValues(alpha: 0.25)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: fgColor,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                intervalLabel,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: fgColor.withValues(alpha: 0.85),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
