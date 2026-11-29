import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Shared layout constants from UI.md.
abstract final class FolioSpacing {
  /// Screen horizontal padding.
  static const double screen = 20;

  /// Vertical gap between stacked cards.
  static const double cardGap = 12;

  /// Maximum readable content width on tablets.
  static const double maxContentWidth = 680;

  /// Bottom breathing room so the pill FAB never covers the last card.
  static const double listBottom = 120;
}

/// Wraps content in the tactile index-card shell: card surface, 1px hairline
/// border, 16px radius and zero elevation.
class FolioCard extends StatelessWidget {
  const FolioCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.onTap,
    this.color,
    this.borderColor,
    this.radius = AppTheme.cardRadius,
    this.pressScale = 0.995,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final double pressScale;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return PressableScale(
      onTap: onTap,
      scale: pressScale,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: color ?? colors.surfaceCard,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: borderColor ?? colors.borderHairline),
        ),
        child: child,
      ),
    );
  }
}

/// Tactile press feedback (slight inward scale) with no ink splash.
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.98,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) {
      setState(() => _pressed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: enabled ? (_) => _setPressed(true) : null,
      onTapUp: enabled ? (_) => _setPressed(false) : null,
      onTapCancel: enabled ? () => _setPressed(false) : null,
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

enum PillTone { tint, neutral, accent }

/// Rounded tag / badge built from the two-colour tonal system.
class PillTag extends StatelessWidget {
  const PillTag({
    super.key,
    required this.label,
    this.tone = PillTone.tint,
    this.icon,
    this.dot = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    this.style,
  });

  final String label;
  final PillTone tone;
  final IconData? icon;
  final bool dot;
  final EdgeInsetsGeometry padding;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final (Color background, Color foreground, Color? border) = switch (tone) {
      PillTone.tint => (
        colors.accentTint,
        colors.accentOnTint,
        colors.accentPrimary.withValues(alpha: 0.28),
      ),
      PillTone.neutral => (
        colors.surfaceElevated,
        colors.inkSecondary,
        colors.borderHairline,
      ),
      PillTone.accent => (colors.accentPrimary, colors.onAccent, null),
    };

    final TextStyle textStyle =
        (style ?? Theme.of(context).textTheme.labelMedium)?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
        ) ??
        TextStyle(color: foreground);

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        border: border == null ? null : Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (dot) ...<Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: tone == PillTone.accent
                    ? colors.onAccent
                    : colors.accentPrimary,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          if (icon != null) ...<Widget>[
            Icon(
              icon,
              size: 14,
              color: tone == PillTone.accent
                  ? colors.onAccent
                  : (tone == PillTone.tint
                        ? colors.accentPrimary
                        : colors.inkSecondary),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: textStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// Fully rounded sage progress track with an animated fill.
class TonalProgressBar extends StatelessWidget {
  const TonalProgressBar({
    super.key,
    required this.value,
    this.height = 6,
    this.trackColor,
    this.fillColor,
    this.borderColor,
  });

  final double value;
  final double height;
  final Color? trackColor;
  final Color? fillColor;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final double target = value.clamp(0.0, 1.0);
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: trackColor ?? colors.surfaceElevated,
        borderRadius: BorderRadius.circular(height),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      clipBehavior: Clip.antiAlias,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: target),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
        builder: (BuildContext context, double animated, Widget? child) {
          return FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: animated,
            child: Container(
              decoration: BoxDecoration(
                color: fillColor ?? colors.accentPrimary,
                borderRadius: BorderRadius.circular(height),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 1px structural rule.
class HairlineDivider extends StatelessWidget {
  const HairlineDivider({super.key, this.indent = 0, this.endIndent = 0});

  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      margin: EdgeInsetsDirectional.only(start: indent, end: endIndent),
      color: context.colors.borderHairline,
    );
  }
}

/// Small uppercase eyebrow label used above titles.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.label, {super.key, this.color, this.letterSpacing = 1.4});

  final String label;
  final Color? color;
  final double letterSpacing;

  @override
  Widget build(BuildContext context) {
    final TextStyle? base = Theme.of(context).textTheme.labelSmall;
    return Text(
      label.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: base?.copyWith(
        color: color ?? context.colors.inkSecondary,
        letterSpacing: letterSpacing,
      ),
    );
  }
}

/// Square icon button on the elevated surface, used in card headers.
class FolioIconButton extends StatelessWidget {
  const FolioIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.size = 32,
    this.iconSize = 18,
    this.radius = AppTheme.controlRadius,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final double radius;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Widget button = PressableScale(
      onTap: onPressed,
      scale: 0.94,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colors.surfaceElevated,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: colors.borderHairline),
        ),
        child: Icon(icon, size: iconSize, color: colors.inkSecondary),
      ),
    );
    if (tooltip == null) {
      return button;
    }
    return Tooltip(message: tooltip!, child: button);
  }
}
