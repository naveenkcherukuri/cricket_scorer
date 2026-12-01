import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui/feedback.dart';

enum CoinFace { heads, tails }

extension CoinFaceLabel on CoinFace {
  String get label => this == CoinFace.heads ? 'Heads' : 'Tails';
}

/// Random source for the toss; replaceable so tests are deterministic.
@visibleForTesting
math.Random tossRandom = math.Random();

/// A coin that spins in the air and lands on a random [CoinFace]. Start it
/// with [TossCoinState.flip] through a [GlobalKey].
class TossCoin extends StatefulWidget {
  final double size;

  /// Called once the coin has landed.
  final ValueChanged<CoinFace>? onLanded;

  const TossCoin({super.key, this.size = 140, this.onLanded});

  @override
  State<TossCoin> createState() => TossCoinState();
}

class TossCoinState extends State<TossCoin>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  CoinFace _result = CoinFace.heads;

  /// Total half-turns for the current flip; even lands heads up.
  int _halfTurns = 0;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<CoinFace> flip() async {
    if (_c.isAnimating) return _result;
    _result = tossRandom.nextBool() ? CoinFace.heads : CoinFace.tails;
    // 8–9 half-turns: plenty of spin, landing on the chosen face.
    _halfTurns = 8 + (_result == CoinFace.tails ? 1 : 0);
    Fx.medium();
    await _c.forward(from: 0);
    Fx.heavy();
    widget.onLanded?.call(_result);
    return _result;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_c.value);
        final angle = t * _halfTurns * math.pi;
        // Up and back down while it spins.
        final lift = math.sin(_c.value * math.pi) * widget.size * 0.6;
        // Which side faces the viewer: flips every half-turn, so the coin
        // lands tails up after an odd number of half-turns.
        final back = ((angle + math.pi / 2) ~/ math.pi).isOdd;
        final face = back ? CoinFace.tails : CoinFace.heads;
        return Transform.translate(
          offset: Offset(0, -lift),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.002)
              ..rotateX(angle),
            child: _Face(
              face: face,
              size: widget.size,
              // The back of the coin is upside down after the rotation.
              mirrored: back,
              scheme: scheme,
            ),
          ),
        );
      },
    );
  }
}

class _Face extends StatelessWidget {
  final CoinFace face;
  final double size;
  final bool mirrored;
  final ColorScheme scheme;
  const _Face({
    required this.face,
    required this.size,
    required this.mirrored,
    required this.scheme,
  });

  @override
  Widget build(BuildContext context) {
    final heads = face == CoinFace.heads;
    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          heads ? Icons.sports_cricket : Icons.emoji_events,
          size: size * 0.32,
          color: const Color(0xFF5D4300),
        ),
        Text(
          heads ? 'HEADS' : 'TAILS',
          style: TextStyle(
            fontSize: size * 0.13,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.5,
            color: const Color(0xFF5D4300),
          ),
        ),
      ],
    );
    if (mirrored) {
      content = Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()..rotateX(math.pi),
        child: content,
      );
    }
    return Semantics(
      label: 'Coin showing ${face.label}',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: heads
                ? const [Color(0xFFFFE082), Color(0xFFF9A825)]
                : const [Color(0xFFFFECB3), Color(0xFFFFB300)],
          ),
          border: Border.all(color: const Color(0xFFB8860B), width: 4),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: content,
      ),
    );
  }
}

/// Home-page toss: call heads or tails (or just flip) and see the result.
Future<void> showTossSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => const _QuickTossSheet(),
);

class _QuickTossSheet extends StatefulWidget {
  const _QuickTossSheet();

  @override
  State<_QuickTossSheet> createState() => _QuickTossSheetState();
}

class _QuickTossSheetState extends State<_QuickTossSheet> {
  final _coin = GlobalKey<TossCoinState>();
  CoinFace? _call;
  CoinFace? _result;
  bool _flipping = false;

  Future<void> _flip(CoinFace? call) async {
    if (_flipping) return;
    setState(() {
      _call = call;
      _result = null;
      _flipping = true;
    });
    final r = await _coin.currentState!.flip();
    if (mounted) {
      setState(() {
        _result = r;
        _flipping = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final r = _result;
    final String headline;
    String? sub;
    if (_flipping) {
      headline = _call == null ? 'Flipping…' : 'Called ${_call!.label}…';
    } else if (r == null) {
      headline = 'Call it in the air';
      sub = 'Tap Heads or Tails for the caller, or just flip.';
    } else {
      headline = '${r.label}!';
      if (_call != null) {
        sub = _call == r
            ? 'Called ${_call!.label} — the caller wins the toss'
            : 'Called ${_call!.label} — the caller loses the toss';
      }
    }
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Toss', style: text.titleLarge),
          // Room for the coin to rise while it spins.
          const SizedBox(height: 96),
          TossCoin(key: _coin),
          const SizedBox(height: 20),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              headline,
              key: ValueKey(headline),
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 40,
            child: sub == null
                ? null
                : Text(
                    sub,
                    textAlign: TextAlign.center,
                    style: text.bodyMedium?.copyWith(
                      color: _call != null && r != null
                          ? (_call == r ? scheme.primary : scheme.error)
                          : scheme.onSurfaceVariant,
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final f in CoinFace.values) ...[
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: _flipping ? null : () => _flip(f),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                    ),
                    child: Text('Call ${f.label}'),
                  ),
                ),
                if (f == CoinFace.heads) const SizedBox(width: 12),
              ],
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _flipping ? null : () => _flip(null),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
              icon: const Icon(Icons.refresh),
              label: Text(r == null ? 'Just flip' : 'Flip again'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Toss outcome recorded for a match: who won it and what they chose.
class TossOutcome {
  final bool sideAWon;
  final bool choseBat;
  const TossOutcome(this.sideAWon, this.choseBat);
}

/// Setup toss: flip, then record which side won and whether they bat or
/// bowl. Returns null if dismissed.
Future<TossOutcome?> showMatchTossSheet(
  BuildContext context, {
  required String sideA,
  required String sideB,
}) => showModalBottomSheet<TossOutcome>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => _MatchTossSheet(sideA: sideA, sideB: sideB),
);

class _MatchTossSheet extends StatefulWidget {
  final String sideA;
  final String sideB;
  const _MatchTossSheet({required this.sideA, required this.sideB});

  @override
  State<_MatchTossSheet> createState() => _MatchTossSheetState();
}

class _MatchTossSheetState extends State<_MatchTossSheet> {
  final _coin = GlobalKey<TossCoinState>();
  CoinFace? _result;
  bool _flipping = false;
  bool? _aWon;
  bool? _bat;

  Future<void> _flip() async {
    if (_flipping) return;
    setState(() {
      _flipping = true;
      _result = null;
    });
    final r = await _coin.currentState!.flip();
    if (mounted) {
      setState(() {
        _result = r;
        _flipping = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ready = _aWon != null && _bat != null;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Toss', style: text.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 72),
          Center(child: TossCoin(key: _coin, size: 110)),
          const SizedBox(height: 12),
          Text(
            _flipping
                ? 'Flipping…'
                : _result == null
                ? 'Flip the coin, or skip it if you tossed a real one'
                : '${_result!.label}!',
            textAlign: TextAlign.center,
            style: _result == null
                ? text.bodyMedium
                : text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _flipping ? null : _flip,
            icon: const Icon(Icons.refresh),
            label: Text(_result == null ? 'Flip coin' : 'Flip again'),
          ),
          const SizedBox(height: 16),
          Text('Who won the toss?', style: text.labelLarge),
          const SizedBox(height: 6),
          SegmentedButton<bool>(
            emptySelectionAllowed: true,
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: true,
                label: Text(widget.sideA, overflow: TextOverflow.ellipsis),
              ),
              ButtonSegment(
                value: false,
                label: Text(widget.sideB, overflow: TextOverflow.ellipsis),
              ),
            ],
            selected: {?_aWon},
            onSelectionChanged: (v) =>
                setState(() => _aWon = v.isEmpty ? null : v.first),
          ),
          const SizedBox(height: 12),
          Text('They chose to', style: text.labelLarge),
          const SizedBox(height: 6),
          SegmentedButton<bool>(
            emptySelectionAllowed: true,
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: true,
                icon: Icon(Icons.sports_cricket),
                label: Text('Bat'),
              ),
              ButtonSegment(
                value: false,
                icon: Icon(Icons.sports_baseball),
                label: Text('Bowl'),
              ),
            ],
            selected: {?_bat},
            onSelectionChanged: (v) =>
                setState(() => _bat = v.isEmpty ? null : v.first),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: ready
                ? () => Navigator.pop(context, TossOutcome(_aWon!, _bat!))
                : null,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            icon: const Icon(Icons.check),
            label: const Text('Use this toss'),
          ),
        ],
      ),
    );
  }
}
