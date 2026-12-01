import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The floodlit arena: a dark ground with a red floodlight glow from the top
/// and faint diagonal jersey pinstripes. In light mode, a "day match" paper
/// with a soft red wash. Static and cheap (one painter, no animation).
class ArenaBackground extends StatelessWidget {
  final Widget child;
  const ArenaBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return CustomPaint(painter: _ArenaPainter(dark), child: child);
  }
}

class _ArenaPainter extends CustomPainter {
  final bool dark;
  _ArenaPainter(this.dark);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()..color = dark ? const Color(0xFF0B0B0D) : const Color(0xFFF7F4F1),
    );
    // Floodlight glow from above.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.6, -1.15),
          radius: 1.25,
          colors: dark
              ? const [Color(0x66C8102E), Color(0x1AC8102E), Color(0x00000000)]
              : const [Color(0x33C8102E), Color(0x0DC8102E), Color(0x00FFFFFF)],
          stops: const [0, .45, 1],
        ).createShader(rect),
    );
    // A second, warmer gold glow low on the other side.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-1.2, 1.1),
          radius: 1.0,
          colors: dark
              ? const [Color(0x1FD4AF37), Color(0x00000000)]
              : const [Color(0x14D4AF37), Color(0x00FFFFFF)],
        ).createShader(rect),
    );
    // Jersey pinstripes.
    final stripe = Paint()
      ..color = dark ? const Color(0x0AFFFFFF) : const Color(0x0A000000)
      ..strokeWidth = 1;
    const gap = 22.0;
    final reach = size.width + size.height;
    for (var x = -size.height; x < reach; x += gap) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height * math.tan(math.pi / 5), 0),
        stripe,
      );
    }
  }

  @override
  bool shouldRepaint(_ArenaPainter old) => old.dark != dark;
}

/// Page transitions with the arena painted behind every page, so pages can
/// use transparent scaffolds and share one consistent look.
class ArenaPageTransitions extends PageTransitionsBuilder {
  const ArenaPageTransitions();

  static const _base = FadeForwardsPageTransitionsBuilder();

  @override
  Duration get transitionDuration => _base.transitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      _base.delegatedTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _base.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    ArenaBackground(child: child),
  );
}
