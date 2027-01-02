import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Semantic color tokens for "Warm Paper & Ink" (light) and "Calm Midnight" (dark).
class EchoPalette {
  final Color canvas;
  final Color surface;
  final Color surfaceMuted;
  final Color sidebar;
  final Color border;
  final Color ink;
  final Color inkSecondary;
  final Color inkMuted;
  final Color ctaBg;
  final Color ctaFg;

  // Muted semantic spot pastels
  final Color amberBg;
  final Color amberFg;
  final Color terracottaBg;
  final Color terracottaFg;
  final Color sageBg;
  final Color sageFg;
  final Color slateBg;
  final Color slateFg;

  // Calm bedtime hero card tokens
  final Color playerCardBg;
  final Color playerCardBorder;

  const EchoPalette({
    required this.canvas,
    required this.surface,
    required this.surfaceMuted,
    required this.sidebar,
    required this.border,
    required this.ink,
    required this.inkSecondary,
    required this.inkMuted,
    required this.ctaBg,
    required this.ctaFg,
    required this.amberBg,
    required this.amberFg,
    required this.terracottaBg,
    required this.terracottaFg,
    required this.sageBg,
    required this.sageFg,
    required this.slateBg,
    required this.slateFg,
    required this.playerCardBg,
    required this.playerCardBorder,
  });

  static const light = EchoPalette(
    canvas: Color(0xFFF7F6F2),
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF0EEE8),
    sidebar: Color(0xFFF2F0EA),
    border: Color(0xFFE6E3DB),
    ink: Color(0xFF191918),
    inkSecondary: Color(0xFF6B6963),
    inkMuted: Color(0xFF9C9990),
    ctaBg: Color(0xFF191918),
    ctaFg: Color(0xFFFFFFFF),
    amberBg: Color(0xFFFBF2D8),
    amberFg: Color(0xFF8A5A00),
    terracottaBg: Color(0xFFFCEAE8),
    terracottaFg: Color(0xFFA63228),
    sageBg: Color(0xFFE8F3EC),
    sageFg: Color(0xFF25603B),
    slateBg: Color(0xFFE6F0F8),
    slateFg: Color(0xFF1E557D),
    playerCardBg: Color(0xFF1C1E24),
    playerCardBorder: Color(0xFF2D313B),
  );

  static const dark = EchoPalette(
    canvas: Color(0xFF121211),
    surface: Color(0xFF1B1B19),
    surfaceMuted: Color(0xFF242320),
    sidebar: Color(0xFF161614),
    border: Color(0xFF2C2B27),
    ink: Color(0xFFF2F0EA),
    inkSecondary: Color(0xFFA19E95),
    inkMuted: Color(0xFF6E6C65),
    ctaBg: Color(0xFFF2F0EA),
    ctaFg: Color(0xFF121211),
    amberBg: Color(0xFF332814),
    amberFg: Color(0xFFF2C97D),
    terracottaBg: Color(0xFF381E1C),
    terracottaFg: Color(0xFFF09A92),
    sageBg: Color(0xFF1B2E22),
    sageFg: Color(0xFF8CD3A4),
    slateBg: Color(0xFF1A2A38),
    slateFg: Color(0xFF8FC4EB),
    playerCardBg: Color(0xFF191C23),
    playerCardBorder: Color(0xFF2B303C),
  );

  static EchoPalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

enum EchoTagTone { neutral, amber, terracotta, sage, slate }

/// Instant pointer-down micro-scale feedback inspired by Apple fluid interfaces.
class EchoPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final BorderRadius? borderRadius;

  const EchoPressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.975,
    this.borderRadius,
  });

  @override
  State<EchoPressable> createState() => _EchoPressableState();
}

class _EchoPressableState extends State<EchoPressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Crisp editorial flat surface with 1px hairline border and zero heavy shadow.
class EchoSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;

  const EchoSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.borderColor,
    this.radius = 14,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? pal.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? pal.border, width: 1),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return EchoPressable(onTap: onTap, child: box);
  }
}

/// Refined washed-out pastel badge for subjects, review states, and counts.
class EchoTag extends StatelessWidget {
  final String label;
  final EchoTagTone tone;
  final IconData? icon;

  const EchoTag({
    super.key,
    required this.label,
    this.tone = EchoTagTone.neutral,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final (Color bg, Color fg) = switch (tone) {
      EchoTagTone.amber => (pal.amberBg, pal.amberFg),
      EchoTagTone.terracotta => (pal.terracottaBg, pal.terracottaFg),
      EchoTagTone.sage => (pal.sageBg, pal.sageFg),
      EchoTagTone.slate => (pal.slateBg, pal.slateFg),
      EchoTagTone.neutral => (pal.surfaceMuted, pal.inkSecondary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12.5, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}

/// Solid ink primary CTA button with tactile press feedback.
class EchoPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool loading;
  final bool fullWidth;
  final double height;

  const EchoPrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.loading = false,
    this.fullWidth = false,
    this.height = 46,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final disabled = onPressed == null || loading;
    final content = AnimatedOpacity(
      opacity: disabled ? 0.45 : 1.0,
      duration: const Duration(milliseconds: 140),
      child: Container(
        height: height,
        width: fullWidth ? double.infinity : null,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: pal.ctaBg,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading)
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: pal.ctaFg,
                ),
              )
            else if (icon != null) ...[
              Icon(icon, size: 17, color: pal.ctaFg),
              const SizedBox(width: 7),
            ],
            if (!loading)
              Text(
                label,
                style: TextStyle(
                  color: pal.ctaFg,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.1,
                ),
              ),
          ],
        ),
      ),
    );
    return EchoPressable(
      onTap: disabled ? null : onPressed,
      child: content,
    );
  }
}

/// Hairline-bordered secondary button.
class EchoSecondaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final double height;

  const EchoSecondaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.height = 42,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    final disabled = onPressed == null;
    return EchoPressable(
      onTap: onPressed,
      child: AnimatedOpacity(
        opacity: disabled ? 0.45 : 1.0,
        duration: const Duration(milliseconds: 140),
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: pal.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: pal.ink),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: pal.ink,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Apple-style smooth pill segmented control replacing cluttered chips and default TabBars.
class EchoSegmentedControl<T> extends StatelessWidget {
  final List<(T, String)> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool compact;

  const EchoSegmentedControl({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: pal.surfaceMuted,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          for (final (value, label) in items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: EdgeInsets.symmetric(
                    vertical: compact ? 7 : 9,
                    horizontal: 6,
                  ),
                  decoration: BoxDecoration(
                    color: value == selected ? pal.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(8.5),
                    border: value == selected
                        ? Border.all(color: pal.border.withValues(alpha: 0.7))
                        : null,
                    boxShadow: value == selected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 12.5 : 13.5,
                      fontWeight:
                          value == selected ? FontWeight.w600 : FontWeight.w500,
                      color: value == selected ? pal.ink : pal.inkSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Editorial section overline with tabular count pill.
class EchoSectionHeader extends StatelessWidget {
  final String title;
  final int? count;
  final Widget? trailing;

  const EchoSectionHeader({
    super.key,
    required this.title,
    this.count,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: pal.inkSecondary,
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: pal.surfaceMuted,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: pal.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

/// Minimalist geometric emblem combining a book spine and sound-echo waves.
class EchoBrandMark extends StatelessWidget {
  final double size;

  const EchoBrandMark({super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: pal.ctaBg,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: CustomPaint(
        painter: _BrandWavePainter(color: pal.ctaFg),
      ),
    );
  }
}

class _BrandWavePainter extends CustomPainter {
  final Color color;

  _BrandWavePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.width * 0.085
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final cx = size.width * 0.34;
    final cy = size.height * 0.5;
    // Vertical acoustic spine
    canvas.drawLine(
      Offset(cx, size.height * 0.26),
      Offset(cx, size.height * 0.74),
      paint,
    );
    // Two calm echo arcs
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: size.width * 0.19),
      -0.85,
      1.7,
      false,
      paint,
    );
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: size.width * 0.34),
      -0.72,
      1.44,
      false,
      paint..color = color.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(covariant _BrandWavePainter old) => old.color != color;
}

/// Frosted glass container for floating navigation chrome.
class EchoFrostedBar extends StatelessWidget {
  final Widget child;

  const EchoFrostedBar({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            color: pal.canvas.withValues(alpha: 0.88),
            border: Border(top: BorderSide(color: pal.border, width: 1)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Minimal empty state card with calm ink icon and clear 1-line guidance.
class EchoEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const EchoEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return EchoSurface(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: pal.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: pal.inkSecondary),
          ),
          const SizedBox(width: 14),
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
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: pal.inkSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Displays a floating SnackBar that ALWAYS auto-dismisses after [duration]
/// (default 3 seconds), even when an [action] button is attached.
void showEchoSnackBar(
  BuildContext context, {
  required String message,
  SnackBarAction? action,
  Duration duration = const Duration(seconds: 3),
}) {
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  final controller = messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      action: action,
      duration: duration,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
  Timer(duration, () {
    try {
      controller.close();
    } catch (_) {}
  });
}
