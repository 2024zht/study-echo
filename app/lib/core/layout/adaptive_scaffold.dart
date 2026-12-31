import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';

/// Three-breakpoint window size classes aligned with PRD F06.
enum WindowSizeClass { compact, medium, expanded }

WindowSizeClass resolveWindowSizeClass(double width) {
  if (width < 600) return WindowSizeClass.compact;
  if (width < 840) return WindowSizeClass.medium;
  return WindowSizeClass.expanded;
}

class AdaptiveDestination {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String semanticLabel;

  const AdaptiveDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.semanticLabel,
  });
}

/// Editorial translucent bottom bar (compact) and warm-paper sidebar (medium/expanded).
class AdaptiveScaffold extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onQuickAddPressed;
  final Widget body;
  final bool railExtended;
  final VoidCallback? onToggleRail;

  const AdaptiveScaffold({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onQuickAddPressed,
    required this.body,
    this.railExtended = false,
    this.onToggleRail,
  });

  static const List<AdaptiveDestination> destinations = [
    AdaptiveDestination(
      label: '今日',
      icon: Icons.wb_sunny_outlined,
      selectedIcon: Icons.wb_sunny_rounded,
      semanticLabel: '今日复习',
    ),
    AdaptiveDestination(
      label: '资料库',
      icon: Icons.layers_outlined,
      selectedIcon: Icons.layers_rounded,
      semanticLabel: '资料库与错题本',
    ),
    AdaptiveDestination(
      label: '听单',
      icon: Icons.headphones_outlined,
      selectedIcon: Icons.headphones_rounded,
      semanticLabel: '睡前听单',
    ),
    AdaptiveDestination(
      label: '教材',
      icon: Icons.auto_stories_outlined,
      selectedIcon: Icons.auto_stories_rounded,
      semanticLabel: 'PDF教材阅读与圈画',
    ),
    AdaptiveDestination(
      label: '我的',
      icon: Icons.tune_outlined,
      selectedIcon: Icons.tune_rounded,
      semanticLabel: '同步设备与隐私设置',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final sizeClass = resolveWindowSizeClass(width);
    final pal = EchoPalette.of(context);

    if (sizeClass == WindowSizeClass.compact) {
      return Scaffold(
        backgroundColor: pal.canvas,
        body: SafeArea(bottom: false, child: body),
        bottomNavigationBar: EchoFrostedBar(
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  _CompactNavItem(
                    dest: destinations[0],
                    selected: selectedIndex == 0,
                    onTap: () => onDestinationSelected(0),
                  ),
                  _CompactNavItem(
                    dest: destinations[1],
                    selected: selectedIndex == 1,
                    onTap: () => onDestinationSelected(1),
                  ),
                  // Center integrated solid-ink Quick Add trigger (never overlaps content!)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Semantics(
                      label: '快速添加学习素材',
                      button: true,
                      child: EchoPressable(
                        onTap: onQuickAddPressed,
                        pressedScale: 0.93,
                        child: Container(
                          width: 44,
                          height: 36,
                          decoration: BoxDecoration(
                            color: pal.ctaBg,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(Icons.add_rounded, color: pal.ctaFg, size: 22),
                        ),
                      ),
                    ),
                  ),
                  _CompactNavItem(
                    dest: destinations[2],
                    selected: selectedIndex == 2,
                    onTap: () => onDestinationSelected(2),
                  ),
                  _CompactNavItem(
                    dest: destinations[3],
                    selected: selectedIndex == 3,
                    onTap: () => onDestinationSelected(3),
                  ),
                  _CompactNavItem(
                    dest: destinations[4],
                    selected: selectedIndex == 4,
                    onTap: () => onDestinationSelected(4),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final extended = sizeClass == WindowSizeClass.expanded || railExtended;
    return Scaffold(
      backgroundColor: pal.canvas,
      body: SafeArea(
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: extended ? 216 : 74,
              decoration: BoxDecoration(
                color: pal.sidebar,
                border: Border(right: BorderSide(color: pal.border)),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: extended ? 14 : 10,
                  vertical: 16,
                ),
                child: Column(
                  crossAxisAlignment: extended
                      ? CrossAxisAlignment.stretch
                      : CrossAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: extended
                          ? MainAxisAlignment.spaceBetween
                          : MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const EchoBrandMark(size: 32),
                            if (extended) ...[
                              const SizedBox(width: 10),
                              Text(
                                '知响',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  color: pal.ink,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (sizeClass == WindowSizeClass.medium &&
                            onToggleRail != null &&
                            extended)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '收起侧栏',
                            icon: Icon(Icons.chevron_left, color: pal.inkSecondary),
                            onPressed: onToggleRail,
                          ),
                      ],
                    ),
                    if (sizeClass == WindowSizeClass.medium &&
                        onToggleRail != null &&
                        !extended) ...[
                      const SizedBox(height: 8),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '展开侧栏',
                        icon: Icon(Icons.chevron_right, color: pal.inkSecondary),
                        onPressed: onToggleRail,
                      ),
                    ],
                    const SizedBox(height: 18),
                    extended
                        ? EchoPrimaryButton(
                            label: '快速添加',
                            icon: Icons.add_rounded,
                            onPressed: onQuickAddPressed,
                            fullWidth: true,
                            height: 42,
                          )
                        : EchoPressable(
                            onTap: onQuickAddPressed,
                            child: Container(
                              width: 44,
                              height: 42,
                              decoration: BoxDecoration(
                                color: pal.ctaBg,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(Icons.add_rounded, color: pal.ctaFg),
                            ),
                          ),
                    const SizedBox(height: 20),
                    for (var i = 0; i < destinations.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: _SidebarNavItem(
                          dest: destinations[i],
                          selected: selectedIndex == i,
                          extended: extended,
                          onTap: () => onDestinationSelected(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

class _CompactNavItem extends StatelessWidget {
  final AdaptiveDestination dest;
  final bool selected;
  final VoidCallback onTap;

  const _CompactNavItem({
    required this.dest,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return Expanded(
      child: EchoPressable(
        onTap: onTap,
        pressedScale: 0.94,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? dest.selectedIcon : dest.icon,
                size: 21,
                color: selected ? pal.ink : pal.inkMuted,
                semanticLabel: dest.semanticLabel,
              ),
              const SizedBox(height: 3),
              Text(
                dest.label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? pal.ink : pal.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatelessWidget {
  final AdaptiveDestination dest;
  final bool selected;
  final bool extended;
  final VoidCallback onTap;

  const _SidebarNavItem({
    required this.dest,
    required this.selected,
    required this.extended,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return EchoPressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.symmetric(
          horizontal: extended ? 12 : 0,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: selected ? pal.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: selected ? Border.all(color: pal.border) : null,
        ),
        child: Row(
          mainAxisAlignment:
              extended ? MainAxisAlignment.start : MainAxisAlignment.center,
          children: [
            Icon(
              selected ? dest.selectedIcon : dest.icon,
              size: 19,
              color: selected ? pal.ink : pal.inkSecondary,
            ),
            if (extended) ...[
              const SizedBox(width: 11),
              Text(
                dest.label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? pal.ink : pal.inkSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
