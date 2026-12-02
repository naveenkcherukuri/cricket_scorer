import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/screens/home_screen.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'scoring_screen_test.dart' show phoneSize, seededState, wrap;

/// The seeded match in progress, as if started [ago].
Future<AppState> startedAgo(Duration ago) async {
  final s = await seededState();
  final j = s.currentMatch!.toJson()
    ..['createdAt'] = DateTime.now().subtract(ago).toIso8601String();
  s.currentMatch = CricketMatch.fromJson(j);
  return s;
}

void main() {
  test('an unfinished match can be discarded after an hour', () async {
    final s = await seededState();
    final m = s.currentMatch!;
    expect(s.canDiscardStale(m), isFalse, reason: 'just started');
    expect(
      s.canDiscardStale(m, now: m.createdAt.add(const Duration(minutes: 59))),
      isFalse,
    );
    expect(
      s.canDiscardStale(m, now: m.createdAt.add(AppState.discardAfter)),
      isTrue,
    );
  });

  testWidgets('no Discard on a match under an hour old', (tester) async {
    phoneSize(tester);
    final s = await startedAgo(const Duration(minutes: 30));
    await tester.pumpWidget(wrap(s, const HomeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Resume scoring'), findsOneWidget);
    expect(find.text('Discard'), findsNothing);
  });

  testWidgets('Discard after an hour asks first, then drops the match', (
    tester,
  ) async {
    phoneSize(tester);
    final s = await startedAgo(const Duration(hours: 1, minutes: 20));
    final history = s.history.length;
    await tester.pumpWidget(wrap(s, const HomeScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.textContaining('started 1h 20m ago'), findsOneWidget);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(s.currentMatch, isNotNull);

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
    await tester.pumpAndSettle();
    expect(s.currentMatch, isNull);
    expect(s.history.length, history, reason: 'not saved to history');
    expect(find.text('Resume scoring'), findsNothing);
  });
}
