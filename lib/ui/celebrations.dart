import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/match.dart';
import '../theme.dart';
import 'kit.dart';
import 'feedback.dart';

enum _Burst { four, six, wicket }

/// What a newly recorded ball deserves: a burst (four, six, wicket) and/or
/// a milestone banner. Pure, so it can be tested.
@visibleForTesting
({String? burst, String? banner}) celebrationFor(
  CricketMatch m,
  Innings inn,
  Ball b,
) {
  if (b.retired) return (burst: null, banner: null);
  String? burst;
  if (b.wicket != null) {
    burst = 'wicket';
  } else if (b.isSix) {
    burst = 'six';
  } else if (b.isFour) {
    burst = 'four';
  }
  String? banner;
  final bat = inn.batterFigures[b.strikerId];
  if (bat != null && b.batRuns > 0) {
    final before = bat.runs - b.batRuns;
    for (final (n, label) in [(100, 'HUNDRED'), (50, 'FIFTY')]) {
      if (before < n && bat.runs >= n) {
        banner = '$label · ${m.playerName(b.strikerId)}';
        break;
      }
    }
  }
  if (banner == null && b.isBowlerWicket) {
    final w = inn.bowlerFigures[b.bowlerId]?.wickets ?? 0;
    if (w == 3 || w == 5) {
      banner = '$w WICKETS · ${m.playerName(b.bowlerId)}';
    }
  }
  return (burst: burst, banner: banner);
}

/// Plays a short celebration over [child] when a ball is added to [innings]
/// (not on undo or on opening the screen). Never takes taps.
class Celebrations extends StatefulWidget {
  final CricketMatch match;
  final Innings innings;
  final Widget child;
  const Celebrations({
    super.key,
    required this.match,
    required this.innings,
    required this.child,
  });

  @override
  State<Celebrations> createState() => _CelebrationsState();
}

class _CelebrationsState extends State<Celebrations>
    with TickerProviderStateMixin {
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );
  late final AnimationController _banner = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  _Burst? _kind;
  String? _bannerText;
  // Read when the screen opens (not lazily on the next update, which would
  // already include the new ball and skip the first celebration).
  late String _key;
  late int _count;
  int _seed = 0;

  @override
  void initState() {
    super.initState();
    _key = _keyOf(widget);
    _count = widget.innings.balls.length;
  }

  static String _keyOf(Celebrations w) =>
      '${w.match.id}:${w.match.innings.indexOf(w.innings)}:${w.innings.battingTeamId}';

  @override
  void didUpdateWidget(Celebrations old) {
    super.didUpdateWidget(old);
    final key = _keyOf(widget);
    final count = widget.innings.balls.length;
    if (key == _key && count == _count + 1) {
      final b = widget.innings.balls.last;
      // Sound plays whether or not animations are reduced.
      final c = celebrationFor(widget.match, widget.innings, b);
      switch (c.burst) {
        case 'four':
          Fx.play(FxSound.four);
        case 'six':
          Fx.play(FxSound.six);
        case 'wicket':
          Fx.play(FxSound.wicket);
      }
      if (!reduceMotion(context)) _play(b);
    }
    _key = key;
    _count = count;
  }

  void _play(Ball b) {
    final c = celebrationFor(widget.match, widget.innings, b);
    if (c.burst != null) {
      _kind = _Burst.values.byName(c.burst!);
      _seed++;
      if (_kind != _Burst.four) Fx.heavy();
      // Each has its own length: the four races, the six soars and bursts.
      _burst.duration = Duration(
        milliseconds: switch (_kind!) {
          _Burst.four => 1050,
          _Burst.six => 1600,
          _Burst.wicket => 950,
        },
      );
      _burst.forward(from: 0);
    }
    if (c.banner != null) {
      _bannerText = c.banner;
      _banner.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _burst.dispose();
    _banner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // The screen shakes on a wicket.
        AnimatedBuilder(
          animation: _burst,
          builder: (_, child) {
            if (_kind != _Burst.wicket || !_burst.isAnimating) return child!;
            final t = _burst.value;
            final dx = t < .45
                ? math.sin(t * math.pi * 14) * 7 * (1 - t / .45)
                : 0.0;
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: widget.child,
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _burst,
              builder: (_, _) => _burst.isAnimating && _kind != null
                  ? _BurstLayer(kind: _kind!, t: _burst.value, seed: _seed)
                  : const SizedBox.shrink(),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          top: 8,
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _banner,
              builder: (_, _) {
                if (!_banner.isAnimating || _bannerText == null) {
                  return const SizedBox.shrink();
                }
                final t = _banner.value;
                final inT = Curves.easeOutBack.transform((t / .15).clamp(0, 1));
                final outT = ((t - .85) / .15).clamp(0.0, 1.0);
                return Opacity(
                  opacity: 1 - outT,
                  child: Transform.translate(
                    offset: Offset(0, -80 * (1 - inT) - 40 * outT),
                    child: _MilestoneBanner(text: _bannerText!),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _BurstLayer extends StatelessWidget {
  final _Burst kind;
  final double t;
  final int seed;
  const _BurstLayer({required this.kind, required this.t, required this.seed});

  static TextStyle _display(double size) =>
      TextStyle(fontFamily: kDisplayFont, fontSize: size, letterSpacing: 4);

  @override
  Widget build(BuildContext context) {
    final painter = switch (kind) {
      _Burst.four => _FourPainter(t),
      _Burst.six => _SixPainter(t, seed),
      _Burst.wicket => _WicketPainter(t),
    };
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: painter),
        Center(child: _label()),
      ],
    );
  }

  Widget _label() {
    switch (kind) {
      case _Burst.four:
        // Slides in from the left leaning forward, pauses, races off right.
        final inT = Curves.easeOutCubic.transform((t / .3).clamp(0.0, 1.0));
        final outT = Curves.easeInCubic.transform(
          ((t - .72) / .28).clamp(0.0, 1.0),
        );
        final dx = -1.2 * (1 - inT) + 1.4 * outT;
        final lean = -0.35 * (1 - inT) - 0.35 * outT;
        return FractionalTranslation(
          translation: Offset(dx, 0),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.skewX(lean),
            child: _Glow(
              child: GoldFoilText(
                'FOUR',
                shimmer: false,
                onDark: true,
                style: _display(120),
              ),
            ),
          ),
        );
      case _Burst.six:
        // Waits for the ball to burst, then slams down with a bounce.
        final u = ((t - .38) / .3).clamp(0.0, 1.0);
        final fade = t < .82 ? 1.0 : (1 - (t - .82) / .18).clamp(0.0, 1.0);
        if (u == 0) return const SizedBox.shrink();
        final scale = 2.4 - 1.4 * Curves.elasticOut.transform(u);
        return Opacity(
          opacity: fade * u.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: scale,
            child: _Glow(
              child: GoldFoilText(
                'SIX',
                shimmer: false,
                onDark: true,
                style: _display(160),
              ),
            ),
          ),
        );
      case _Burst.wicket:
        final scaleIn = Curves.easeOutBack.transform((t / .35).clamp(0.0, 1.0));
        final fade = t < .7 ? 1.0 : (1 - (t - .7) / .3).clamp(0.0, 1.0);
        return Opacity(
          opacity: fade,
          child: Transform.scale(
            scale: 0.5 + 0.5 * scaleIn,
            child: Text(
              'OUT!',
              style: _display(120).copyWith(
                color: Colors.white,
                shadows: const [
                  Shadow(color: Palette.redBright, blurRadius: 30),
                  Shadow(color: Palette.redBright, blurRadius: 60),
                ],
              ),
            ),
          ),
        );
    }
  }
}

/// A soft round dark halo behind celebration text so gold reads over any
/// screen (a box shadow would show as a hard rectangle).
class _Glow extends StatelessWidget {
  final Widget child;
  const _Glow({required this.child});

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        left: -60,
        right: -60,
        top: -40,
        bottom: -40,
        child: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: [Color(0x99000000), Color(0x00000000)],
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

/// FOUR: a gold comet races round the edge of the screen, like the ball
/// running along the boundary rope.
class _FourPainter extends CustomPainter {
  final double t;
  _FourPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final fade = t < .75 ? 1.0 : (1 - (t - .75) / .25).clamp(0.0, 1.0);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black.withValues(alpha: .28 * fade),
    );
    final rope = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(10),
          const Radius.circular(28),
        ),
      );
    final metric = rope.computeMetrics().first;
    final len = metric.length;
    // Start at the bottom middle and run all the way round.
    final start = len * .62;
    final head =
        Curves.easeInOutCubic.transform((t / .85).clamp(0.0, 1.0)) * len;
    Path segment(double from, double to) {
      final a = (start + from) % len, b = (start + to) % len;
      if (a <= b) return metric.extractPath(a, b);
      return metric.extractPath(a, len)
        ..addPath(metric.extractPath(0, b), Offset.zero);
    }

    final trail = segment(0, head);
    canvas.drawPath(
      trail,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..color = Palette.gold.withValues(alpha: .35 * fade)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawPath(
      trail,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = Palette.goldLight.withValues(alpha: fade),
    );
    // The comet head (the ball).
    final pos = metric.getTangentForOffset((start + head) % len)?.position;
    if (pos != null && t < .9) {
      canvas.drawCircle(
        pos,
        16,
        Paint()
          ..color = Palette.goldLight.withValues(alpha: .5 * fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
      canvas.drawCircle(
        pos,
        7,
        Paint()..color = Colors.white.withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(_FourPainter old) => old.t != t;
}

/// SIX: the ball arcs up and out of the ground, then bursts into fireworks.
class _SixPainter extends CustomPainter {
  final double t;
  final int seed;
  _SixPainter(this.t, this.seed);

  static const _flight = .4; // share of the time the ball is in the air

  Offset _ball(Size s, double u) {
    // Quadratic arc from the bottom left, peaking above, ending up high.
    final p0 = Offset(s.width * .18, s.height * .98);
    final p1 = Offset(s.width * .55, -s.height * .15);
    final p2 = Offset(s.width * .62, s.height * .22);
    final a = 1 - u;
    return p0 * (a * a) + p1 * (2 * a * u) + p2 * (u * u);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final fade = t < .8 ? 1.0 : (1 - (t - .8) / .2).clamp(0.0, 1.0);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black.withValues(alpha: .4 * fade),
    );
    final flight = (t / _flight).clamp(0.0, 1.0);
    if (t < _flight) {
      // Ball and its fading trail.
      final u = Curves.easeOut.transform(flight);
      for (var k = 0; k < 14; k++) {
        final back = (u - k * .025).clamp(0.0, 1.0);
        canvas.drawCircle(
          _ball(size, back),
          8.0 - k * .45,
          Paint()
            ..color = Palette.goldLight.withValues(alpha: (1 - k / 14) * .8),
        );
      }
      canvas.drawCircle(_ball(size, u), 9, Paint()..color = Colors.white);
      return;
    }
    // Fireworks: a big burst where the ball ends, two smaller ones after.
    final origin = _ball(size, 1);
    final bursts = [
      (origin, 0.0, 1.0),
      (origin + Offset(-size.width * .28, size.height * .12), .1, .7),
      (origin + Offset(size.width * .22, size.height * .2), .18, .6),
    ];
    final r = math.Random(seed);
    for (final (center, delay, scale) in bursts) {
      final local = ((t - _flight - delay) / (1 - _flight - delay)).clamp(
        0.0,
        1.0,
      );
      if (local <= 0) continue;
      final spread = Curves.easeOutCubic.transform(local);
      final maxR = size.shortestSide * .38 * scale;
      // Flash at the moment of bursting.
      if (local < .2) {
        canvas.drawCircle(
          center,
          maxR * .35 * (1 - local / .2),
          Paint()
            ..color = Colors.white.withValues(alpha: .7 * (1 - local / .2))
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
        );
      }
      const sparks = 28;
      for (var i = 0; i < sparks; i++) {
        final a = i * 2 * math.pi / sparks + r.nextDouble() * .2;
        final speed = .7 + r.nextDouble() * .3;
        final d = maxR * speed * spread;
        // A little gravity pulls the sparks down as they fade.
        final p =
            center +
            Offset(math.cos(a) * d, math.sin(a) * d + 60 * local * local);
        final tail =
            center +
            Offset(
              math.cos(a) * d * .82,
              math.sin(a) * d * .82 + 60 * local * local,
            );
        final color =
            (i % 3 == 0
                    ? Palette.redBright
                    : (i.isEven ? Palette.gold : Palette.goldLight))
                .withValues(alpha: (1 - local) * fade);
        canvas.drawLine(
          tail,
          p,
          Paint()
            ..color = color
            ..strokeWidth = 3 * scale
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SixPainter old) => old.t != t;
}

/// WICKET: a red vignette pulse (the screen also shakes).
class _WicketPainter extends CustomPainter {
  final double t;
  _WicketPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final a = (t < .2 ? t / .2 : (1 - (t - .2) / .8)).clamp(0.0, 1.0);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.transparent,
            Palette.red.withValues(alpha: .55 * a),
          ],
          stops: const [.45, 1],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_WicketPainter old) => old.t != t;
}

class _MilestoneBanner extends StatelessWidget {
  final String text;
  const _MilestoneBanner({required this.text});

  @override
  Widget build(BuildContext context) {
    final parts = text.split(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: ShapeDecoration(
        shape: chamfer(14),
        gradient: Palette.goldFill,
        shadows: const [
          BoxShadow(
            color: Color(0x88000000),
            blurRadius: 20,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.emoji_events, color: Colors.black, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: parts.first,
                    style: const TextStyle(
                      fontFamily: kDisplayFont,
                      fontSize: 30,
                      color: Colors.black,
                      letterSpacing: 1.5,
                    ),
                  ),
                  if (parts.length > 1)
                    TextSpan(
                      text: '   ${parts[1]}',
                      style: const TextStyle(
                        fontFamily: kBodyFont,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: Colors.black,
                      ),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
