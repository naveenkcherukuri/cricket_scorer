import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'feedback.dart';

/// Off in widget tests, whose `pumpAndSettle` would wait forever on
/// repeating animations (the live dot, the welcome badge).
@visibleForTesting
bool motionEnabled = true;

/// Whether to skip decorative motion: the user asked the system to reduce
/// motion (or motion is off for tests).
bool reduceMotion(BuildContext context) =>
    !motionEnabled || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

/// The signature "Slash": three angled stripes, red–gold–red.
class SlashMark extends StatelessWidget {
  final double height;
  const SlashMark({super.key, this.height = 18});

  @override
  Widget build(BuildContext context) {
    final w = height * 0.32;
    Widget bar(Color c) => Transform(
      transform: Matrix4.skewX(-0.45),
      alignment: Alignment.center,
      child: Container(width: w, height: height, color: c),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        bar(Palette.redBright),
        SizedBox(width: w * 0.45),
        bar(Palette.gold),
        SizedBox(width: w * 0.45),
        bar(Palette.redBright),
      ],
    );
  }
}

/// A section title: Slash + Bebas heading, optional trailing action.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  const SectionHeader(
    this.title, {
    super.key,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(2, 18, 2, 8),
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Row(
      children: [
        const SlashMark(height: 16),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Text filled with the gold "foil" gradient; [shimmer] sweeps a highlight
/// across it once when it appears.
class GoldFoilText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final bool shimmer;
  final TextAlign? textAlign;

  /// Sitting on a dark surface (hero panels, celebrations) whatever the
  /// theme; by default the theme's brightness decides.
  final bool? onDark;
  const GoldFoilText(
    this.text, {
    super.key,
    this.style,
    this.shimmer = true,
    this.textAlign,
    this.onDark,
  });

  @override
  State<GoldFoilText> createState() => _GoldFoilTextState();
}

class _GoldFoilTextState extends State<GoldFoilText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.shimmer && !reduceMotion(context) && !_c.isAnimating) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = Curves.easeInOut.transform(_c.value);
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment(-1.5 + 3 * t, -0.3),
            end: Alignment(-0.5 + 3 * t, 0.3),
            // Deeper gold on the light "day" theme so it stays readable.
            colors:
                widget.onDark ?? Theme.of(context).brightness == Brightness.dark
                ? const [
                    Palette.goldDeep,
                    Palette.gold,
                    Color(0xFFFFF6CC),
                    Palette.gold,
                    Palette.goldDeep,
                  ]
                : const [
                    Color(0xFF7A5C00),
                    Color(0xFF9C7A10),
                    Color(0xFFD4AF37),
                    Color(0xFF9C7A10),
                    Color(0xFF7A5C00),
                  ],
            stops: const [0, .35, .5, .65, 1],
            tileMode: TileMode.clamp,
          ).createShader(r),
          child: child,
        );
      },
      child: Text(
        widget.text,
        style: widget.style,
        textAlign: widget.textAlign,
      ),
    );
  }
}

/// Shrinks a little while pressed, with a light haptic tick: tactile
/// feedback for cards and custom buttons. Pass [onTap] null to disable.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.96,
    this.haptic = true,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: () => _set(false),
      onTap: enabled
          ? () {
              if (widget.haptic) Fx.select();
              widget.onTap!();
            }
          : null,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Press feedback for widgets that handle taps themselves (e.g. buttons):
/// shrinks slightly while a finger is down, without joining the gesture.
class PressScale extends StatefulWidget {
  final Widget child;
  final double scale;
  const PressScale({super.key, required this.child, this.scale = 0.94});

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _set(true),
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _down ? widget.scale : 1,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

/// Fades and slides its child in once, after [index] × 45 ms: stagger list
/// items by giving each its position.
class Entrance extends StatefulWidget {
  final Widget child;
  final int index;
  final Offset from;
  const Entrance({
    super.key,
    required this.child,
    this.index = 0,
    this.from = const Offset(0, 0.08),
  });

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (reduceMotion(context)) {
      _c.value = 1;
      return;
    }
    Future.delayed(Duration(milliseconds: 45 * math.min(widget.index, 12)), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _t,
    child: SlideTransition(
      position: Tween(begin: widget.from, end: Offset.zero).animate(_t),
      child: widget.child,
    ),
  );
}

/// A number whose digits roll up (or down) when it changes, like a stadium
/// scoreboard. [text] may hold non-digits ("123/4"); each character animates
/// independently, so only the changed digits move.
class RollingNumber extends StatefulWidget {
  final String text;
  final TextStyle? style;
  const RollingNumber(this.text, {super.key, this.style});

  @override
  State<RollingNumber> createState() => _RollingNumberState();
}

class _RollingNumberState extends State<RollingNumber> {
  bool _up = true;

  @override
  void didUpdateWidget(RollingNumber old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      final a = int.tryParse(old.text.split('/').first) ?? 0;
      final b = int.tryParse(widget.text.split('/').first) ?? 0;
      _up = b >= a;
    }
  }

  @override
  Widget build(BuildContext context) {
    final chars = widget.text.characters.toList();
    final reduce = reduceMotion(context);
    // Keys count from the right, so "9" → "10" keeps the units digit's slot.
    Key keyFor(int i) => ValueKey('${chars.length - 1 - i}:${chars[i]}');
    return Semantics(
      label: widget.text,
      excludeSemantics: true,
      // Digits roll in their own layer, not repainting the panel behind.
      child: RepaintBoundary(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < chars.length; i++)
              ClipRect(
                child: AnimatedSwitcher(
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 320),
                  switchInCurve: Curves.easeOutBack,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, anim) {
                    final incoming = child.key == keyFor(i);
                    final dir = _up ? 1.0 : -1.0;
                    return SlideTransition(
                      position: Tween<Offset>(
                        begin: Offset(0, incoming ? dir : -dir),
                        end: Offset.zero,
                      ).animate(anim),
                      child: FadeTransition(opacity: anim, child: child),
                    );
                  },
                  child: Text(chars[i], key: keyFor(i), style: widget.style),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A pulsing red dot for live matches.
class LiveDot extends StatefulWidget {
  final double size;
  const LiveDot({super.key, this.size = 10});

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!reduceMotion(context) && !_c.isAnimating) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    // Its own layer: the pulse repaints forever and must not drag the
    // (blurred, gradient) panel it sits on along with it.
    return RepaintBoundary(
      child: SizedBox(
        width: s * 2.2,
        height: s * 2.2,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: s * (1 + 1.2 * _c.value),
                height: s * (1 + 1.2 * _c.value),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Palette.redBright.withValues(
                    alpha: 0.5 * (1 - _c.value),
                  ),
                ),
              ),
              Container(
                width: s,
                height: s,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Palette.redBright,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A panel with a red→black gradient, gold hairline and chamfered corners:
/// the "hero" surface for scoreboards and headline cards.
class HeroPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Gradient? gradient;
  const HeroPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: ShapeDecoration(
        shape: chamfer(
          20,
          BorderSide(color: Palette.gold.withValues(alpha: dark ? .55 : .8)),
        ),
        gradient:
            gradient ??
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? const [
                      Color(0xFF8E0E1D),
                      Color(0xFF3A060C),
                      Color(0xFF111114),
                    ]
                  : const [
                      Color(0xFFD7182F),
                      Color(0xFF9E0B1F),
                      Color(0xFF2A0A0E),
                    ],
              stops: const [0, .55, 1],
            ),
        shadows: [
          BoxShadow(
            color: Palette.red.withValues(alpha: dark ? .35 : .25),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _HeroStripes(),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Faint diagonal stripes across the hero panel's right side.
class _HeroStripes extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0x12FFFFFF);
    final w = size.width;
    for (var i = 0; i < 3; i++) {
      final x = w * 0.62 + i * 26;
      final path = Path()
        ..moveTo(x, size.height)
        ..lineTo(x + 14, size.height)
        ..lineTo(x + 14 + size.height * 0.6, 0)
        ..lineTo(x + size.height * 0.6, 0)
        ..close();
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_HeroStripes old) => false;
}

/// A simple stumps-and-bails illustration for empty states.
class StumpsArt extends StatelessWidget {
  final double size;
  const StumpsArt({super.key, this.size = 72});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(size, size), painter: _StumpsPainter());
}

class _StumpsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final stump = Paint()..color = Palette.gold;
    final bail = Paint()..color = Palette.redBright;
    final w = s.width * 0.09;
    for (final x in [0.3, 0.5, 0.7]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(s.width * x, s.height * 0.58),
            width: w,
            height: s.height * 0.7,
          ),
          Radius.circular(w / 2),
        ),
        stump,
      );
    }
    for (final x in [0.4, 0.6]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(s.width * x, s.height * 0.2),
            width: s.width * 0.2,
            height: w * 0.8,
          ),
          Radius.circular(w),
        ),
        bail,
      );
    }
    canvas.drawCircle(
      Offset(s.width * 0.86, s.height * 0.86),
      s.width * 0.09,
      bail,
    );
  }

  @override
  bool shouldRepaint(_StumpsPainter old) => false;
}

/// Empty-state block: illustration, title and a line of help.
class EmptyState extends StatelessWidget {
  final String title;
  final String message;
  final Widget? action;
  const EmptyState({
    super.key,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Entrance(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const StumpsArt(),
              const SizedBox(height: 16),
              Text(
                title,
                style: text.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                message,
                style: text.bodyMedium,
                textAlign: TextAlign.center,
              ),
              if (action != null) ...[const SizedBox(height: 18), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// A player's initials on a small chamfered badge (red, or gold when
/// [highlight]).
class PlayerBadge extends StatelessWidget {
  final String name;
  final double size;
  final bool highlight;
  const PlayerBadge(
    this.name, {
    super.key,
    this.size = 44,
    this.highlight = false,
  });

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return '?';
    final first = parts.first.characters.first;
    final second = parts.length > 1 ? parts.last.characters.first : '';
    return (first + second).toUpperCase();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      shape: chamfer(size * .22),
      gradient: highlight ? Palette.goldFill : Palette.redGlow,
    ),
    child: Text(
      initials(name),
      style: TextStyle(
        fontFamily: kDisplayFont,
        fontSize: size * .5,
        letterSpacing: 1,
        color: highlight ? Colors.black : Colors.white,
      ),
    ),
  );
}

/// A small labelled number ("RUNS 230") for player cards.
class StatChip extends StatelessWidget {
  final String label;
  final String value;
  const StatChip(this.label, this.value, {super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: ShapeDecoration(
        shape: chamfer(5),
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$label ', style: text.labelSmall),
            TextSpan(
              text: value,
              style: text.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Marks a player who plays for both sides in a match: a gold "↔ BOTH"
/// pill, or with [compact] just the gold ↔ disc (for chips and tight
/// spots).
class CommonBadge extends StatelessWidget {
  final double size;
  final bool compact;
  const CommonBadge({super.key, this.size = 12, this.compact = false});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Plays for both sides',
    child: Semantics(
      label: 'plays for both sides',
      excludeSemantics: true,
      child: compact
          ? Container(
              width: size + 6,
              height: size + 6,
              decoration: const BoxDecoration(
                color: Palette.gold,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(Icons.swap_horiz, size: size, color: Colors.black),
            )
          : Container(
              padding: EdgeInsets.fromLTRB(4, 1, size * .5, 1),
              decoration: ShapeDecoration(
                shape: chamfer(size * .35),
                color: Palette.gold,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.swap_horiz, size: size + 2, color: Colors.black),
                  const SizedBox(width: 2),
                  Text(
                    'BOTH',
                    style: TextStyle(
                      fontFamily: kDisplayFont,
                      fontSize: size + 2,
                      height: 1.1,
                      letterSpacing: .8,
                      color: Colors.black,
                    ),
                  ),
                ],
              ),
            ),
    ),
  );
}

/// A player's name, with the "↔ BOTH" pill after it when [common].
class PlayerNameText extends StatelessWidget {
  final String name;
  final bool common;
  final TextStyle? style;
  final double badgeSize;
  const PlayerNameText(
    this.name, {
    super.key,
    required this.common,
    this.style,
    this.badgeSize = 10,
  });

  @override
  Widget build(BuildContext context) {
    final t = Text(name, style: style, overflow: TextOverflow.ellipsis);
    if (!common) return t;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: t),
        const SizedBox(width: 6),
        CommonBadge(size: badgeSize),
      ],
    );
  }
}
