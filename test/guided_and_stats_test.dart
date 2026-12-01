import 'package:cricket_scorer/screens/stats_screen.dart';
import 'package:cricket_scorer/ui/guided_steps.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'scoring_screen_test.dart' show phoneSize, seededState, wrap;

/// Two required questions and one optional, as a parent would hold them.
class _Flow extends StatefulWidget {
  const _Flow();
  @override
  State<_Flow> createState() => _FlowState();
}

class _FlowState extends State<_Flow> {
  String? a, b, c;
  bool showB = true;

  GuidedStep _step(
    String id,
    String? v,
    ValueChanged<String> set, {
    bool optional = false,
  }) => GuidedStep(
    id: id,
    title: 'Q $id',
    summary: v,
    optional: optional,
    builder: (_) => Wrap(
      children: [
        for (final o in ['x', 'y'])
          TextButton(
            key: ValueKey('$id-$o'),
            onPressed: () => setState(() => set(o)),
            child: Text('$id:$o'),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final steps = [
      _step('a', a, (v) => a = v),
      if (showB) _step('b', b, (v) => b = v),
      _step('c', c, (v) => c = v, optional: true),
    ];
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            GuidedSteps(steps: steps),
            Text(GuidedSteps.complete(steps) ? 'READY' : 'WAIT'),
          ],
        ),
      ),
    );
  }
}

void main() {
  testWidgets('steps open one at a time and move on when answered', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: _Flow()));
    await tester.pumpAndSettle();
    expect(find.text('a:x'), findsOneWidget, reason: 'first opens itself');
    expect(find.text('b:x'), findsNothing);
    expect(find.text('WAIT'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('a-x')));
    await tester.pumpAndSettle();
    expect(find.text('a:x'), findsNothing, reason: 'answered: collapsed');
    expect(find.text('x'), findsOneWidget, reason: 'its summary');
    expect(find.text('b:x'), findsOneWidget, reason: 'next one opened');

    await tester.tap(find.byKey(const ValueKey('b-y')));
    await tester.pumpAndSettle();
    expect(find.text('READY'), findsOneWidget, reason: 'c is optional');
    expect(find.text('c:x'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('skip-c')));
    await tester.pumpAndSettle();
    expect(find.text('Skipped'), findsOneWidget);

    // Reopen and pick the same answer: it still folds away.
    await tester.tap(find.byKey(const ValueKey('step-b')));
    await tester.pumpAndSettle();
    expect(find.text('b:y'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('b-y')));
    await tester.pumpAndSettle();
    expect(find.text('b:y'), findsNothing);

    // Tap a summary to change it.
    await tester.tap(find.byKey(const ValueKey('step-a')));
    await tester.pumpAndSettle();
    expect(find.text('a:y'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('a-y')));
    await tester.pumpAndSettle();
    expect(find.text('a:y'), findsNothing);
  });

  testWidgets('stats: sort chips re-rank players; unplayed are grouped', (
    tester,
  ) async {
    phoneSize(tester);
    final s = await seededState();
    String id(String n) => s.players.firstWhere((p) => p.name == n).id;
    s.playerById(id('Ann'))!.stats
      ..innings = 2
      ..runs = 40
      ..balls = 40
      ..highest = 30;
    s.playerById(id('Bob'))!.stats
      ..innings = 1
      ..runs = 20
      ..balls = 10
      ..highest = 20
      ..notOuts = 0;
    await tester.pumpWidget(wrap(s, const StatsScreen()));
    await tester.pumpAndSettle();
    double top(String n) =>
        tester.getTopLeft(find.byKey(ValueKey('player-card-${id(n)}'))).dy;
    expect(top('Ann'), lessThan(top('Bob')), reason: 'most runs first');
    await tester.tap(find.byKey(const ValueKey('sort-Strike rate')));
    await tester.pumpAndSettle();
    expect(top('Bob'), lessThan(top('Ann')), reason: 'SR 200 beats 100');
    expect(find.text('Not batted yet (4)'), findsOneWidget);
  });
}
