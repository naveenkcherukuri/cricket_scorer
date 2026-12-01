import 'package:cricket_scorer/ui/feedback.dart';
import 'package:cricket_scorer/ui/kit.dart';
import 'package:cricket_scorer/theme.dart';
import 'package:cricket_scorer/cloud/cloud_service.dart';
import 'package:cricket_scorer/screens/match_setup_screen.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:cricket_scorer/services/score_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> playersOnly() async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await s.load();
  for (final n in ['Ann', 'Bob', 'Cid', 'Dev', 'Eve', 'Fay', 'Gus']) {
    s.addPlayer(n);
  }
  return s;
}

Widget wrap(AppState s) {
  motionEnabled = false;
  Fx.audioAvailable = false;
  return _wrap(s);
}

Widget _wrap(AppState s) => MultiProvider(
  providers: [
    ChangeNotifierProvider.value(value: s),
    ChangeNotifierProvider(create: (_) => ScoreController(s)),
    ChangeNotifierProvider(create: (_) => CloudService.disabled(s)),
  ],
  child: MaterialApp(
    theme: buildTheme(Brightness.dark),
    home: const MatchSetupScreen(),
  ),
);

/// Scrolls the setup list until [f] is built and on screen, then settles.
Future<void> reveal(WidgetTester tester, Finder f, {bool up = false}) async {
  await tester.scrollUntilVisible(
    f,
    up ? -150 : 150,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'quick sides: pick players, split evenly, start without saved teams',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final s = await playersOnly();
      await tester.pumpWidget(wrap(s));
      await tester.pumpAndSettle();

      // No saved teams, so Quick sides is the default and Start is disabled.
      expect(find.text('Who is playing?'), findsOneWidget);
      expect(find.text('Pick at least 6 players'), findsOneWidget);
      final start = find.widgetWithText(FilledButton, 'Start match');
      expect(tester.widget<FilledButton>(start).onPressed, isNull);

      for (final n in ['Ann', 'Bob', 'Cid', 'Dev', 'Eve', 'Fay']) {
        await tester.tap(find.widgetWithText(FilterChip, n));
        await tester.pump();
      }
      await reveal(tester, find.text('6 selected'));
      expect(find.text('6 selected'), findsOneWidget);
      await reveal(tester, find.byType(InputChip).first);
      expect(find.text('3 players'), findsNWidgets(2));

      // Move Ann across: 2 vs 4 is invalid; tap again and she plays for
      // both sides; once more and she is back where she started.
      Future<void> tapChip(String name) async {
        final chip = find.widgetWithText(InputChip, name);
        await reveal(tester, chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }

      await tapChip('Ann');
      expect(find.text('2 players (need 3–12)'), findsOneWidget);
      expect(find.text('4 players'), findsOneWidget);
      await tapChip('Ann');
      expect(find.text('3 players'), findsOneWidget);
      expect(find.text('4 players'), findsOneWidget);
      expect(
        find.byType(CommonBadge),
        findsNWidgets(3),
      ); // both chips + the note
      await tester.tap(find.widgetWithText(InputChip, 'Ann').last);
      await tester.pumpAndSettle();
      expect(find.text('3 players'), findsNWidgets(2));
      expect(find.byType(CommonBadge), findsNothing);

      // Shuffle keeps the sides even.
      await reveal(tester, find.text('Shuffle'), up: true);
      await tester.tap(find.text('Shuffle'));
      await tester.pumpAndSettle();
      expect(find.text('3 players'), findsNWidgets(2));

      // Start: the match uses ad-hoc sides and no team is saved.
      expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
      await tester.tap(start);
      await tester.pumpAndSettle();
      final m = s.currentMatch!;
      expect(m.teamName(m.teamAId), 'Side A');
      expect(m.teamName(m.teamBId), 'Side B');
      expect(m.teamPlayers[m.teamAId]!.length, 3);
      expect(m.teamPlayers[m.teamBId]!.length, 3);
      expect(s.teams, isEmpty);
      expect(find.text('Start innings'), findsOneWidget);
    },
  );

  testWidgets('start button stays visible while typing custom overs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final s = await playersOnly();
    await tester.pumpWidget(wrap(s));
    await tester.pumpAndSettle();

    final other = find.byKey(const Key('custom-overs'));
    await reveal(tester, other);
    await tester.tap(other);
    await tester.pumpAndSettle();
    await tester.enterText(other, '12');
    await tester.pumpAndSettle();

    // Pinned in the bottom bar, so it is laid out regardless of scroll.
    final start = find.widgetWithText(FilledButton, 'Start match');
    expect(start, findsOneWidget);
    final rect = tester.getRect(start);
    expect(rect.bottom, lessThanOrEqualTo(780));

    // Typing another number replaces the preset.
    final ten = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '10'),
    );
    expect(ten.selected, isFalse);
    expect(tester.widget<TextField>(other).controller!.text, '12');
  });
}
