import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/screens/scoring_screen.dart';
import 'package:cricket_scorer/screens/teams_screen.dart';
import 'package:cricket_scorer/theme.dart';
import 'package:cricket_scorer/ui/celebrations.dart';
import 'package:cricket_scorer/ui/feedback.dart';
import 'package:cricket_scorer/ui/kit.dart';
import 'package:cricket_scorer/widgets/scorecard_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'retire_superover_test.dart' show newMatch;
import 'scoring_screen_test.dart' show seededState, phoneSize, wrap;

void main() {
  group('theme setting', () {
    test('defaults to dark and remembers the choice', () async {
      SharedPreferences.setMockInitialValues({});
      final c = ThemeController();
      await c.load();
      expect(c.mode, ThemeMode.dark);
      await c.set(ThemeMode.light);
      final again = ThemeController();
      await again.load();
      expect(again.mode, ThemeMode.light);
    });
  });

  group('celebrations', () {
    Innings started(CricketMatch m) {
      final inn = m.startNextInnings();
      inn
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      return inn;
    }

    test('fours, sixes and wickets get a burst', () {
      final m = newMatch(overs: 5);
      final inn = started(m);
      inn.record(runs: 4);
      expect(celebrationFor(m, inn, inn.balls.last).burst, 'four');
      inn.record(runs: 6);
      expect(celebrationFor(m, inn, inn.balls.last).burst, 'six');
      inn.record(runs: 1);
      expect(celebrationFor(m, inn, inn.balls.last).burst, isNull);
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: inn.strikerId,
        newBatterId: 'a2',
      );
      expect(celebrationFor(m, inn, inn.balls.last).burst, 'wicket');
    });

    test('a fifty gets a banner, once', () {
      final m = newMatch(overs: 20);
      final inn = started(m);
      String? last;
      var banners = 0;
      for (var i = 0; i < 9; i++) {
        inn.record(runs: 6); // a0 keeps strike on sixes
        if (inn.needsBowler) {
          inn
            ..swapStrike() // keep a0 facing
            ..setBowler(inn.previousOverBowlerId == 'b0' ? 'b1' : 'b0');
        }
        final c = celebrationFor(m, inn, inn.balls.last);
        if (c.banner != null) {
          banners++;
          last = c.banner;
        }
      }
      expect(banners, 1);
      expect(last, 'FIFTY · a0');
    });

    test('a third wicket for the bowler gets a banner', () {
      final m = newMatch(overs: 5);
      final inn = started(m);
      for (final next in ['a2', 'a3']) {
        inn.record(
          wicket: WicketType.bowled,
          outBatterId: inn.strikerId,
          newBatterId: next,
        );
      }
      inn.record(wicket: WicketType.bowled, outBatterId: inn.strikerId);
      expect(celebrationFor(m, inn, inn.balls.last).banner, '3 WICKETS · b0');
    });
  });

  testWidgets('rolling number shows the new value', (tester) async {
    motionEnabled = false;
    Widget at(String v) => MaterialApp(home: RollingNumber(v));
    await tester.pumpWidget(at('9/1'));
    await tester.pumpWidget(at('10/1'));
    await tester.pumpAndSettle();
    final shown = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .join();
    expect(shown, '10/1');
  });

  testWidgets('team editor: name and Save are at the bottom', (tester) async {
    phoneSize(tester);
    final s = await seededState();
    await tester.pumpWidget(wrap(s, const EditTeamScreen()));
    await tester.pumpAndSettle();
    final name = tester.getRect(find.widgetWithText(TextField, 'Team name'));
    final save = tester.getRect(find.widgetWithText(FilledButton, 'Save team'));
    expect(name.top, greaterThan(400), reason: 'within thumb reach');
    expect(save.top, greaterThan(name.top));

    // Picking players fills the squad strip; three make a valid team.
    for (final n in ['Ann', 'Bob', 'Cid']) {
      await tester.tap(find.bySemanticsLabel(n).first);
      await tester.pumpAndSettle();
    }
    expect(find.text('3 selected (need 3–12)'), findsOneWidget);
    expect(find.text('Save team · 3 players'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Team name'), 'Owls');
    await tester.tap(find.text('Save team · 3 players'));
    await tester.pumpAndSettle();
    expect(s.teams.any((t) => t.name == 'Owls'), isTrue);
  });

  test('sound and vibration settings are remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final fx = Fx.instance;
    await fx.load();
    expect(fx.sound, isTrue);
    expect(fx.haptics, isTrue);
    await fx.setSound(false);
    await fx.setHaptics(false);
    fx
      ..sound = true
      ..haptics = true;
    await fx.load();
    expect(fx.sound, isFalse);
    expect(fx.haptics, isFalse);
    await fx.setSound(true);
    await fx.setHaptics(true);
  });

  testWidgets('share sheet shows the card with image and text options', (
    tester,
  ) async {
    phoneSize(tester);
    final s = await seededState();
    final m = s.currentMatch!;
    m.currentInnings!.record(runs: 6);
    await tester.pumpWidget(
      wrap(
        s,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showShareScorecardSheet(context, m),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(ScorecardCard), findsOneWidget);
    expect(find.text('Share image'), findsOneWidget);
    expect(find.text('Share as text'), findsOneWidget);
    expect(find.text('LIVE SCORE'), findsOneWidget);
  });

  testWidgets('scoring with animations on: no layout errors', (tester) async {
    phoneSize(tester);
    final s = await seededState();
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    motionEnabled = true; // wrap() turned it off
    addTearDown(() => motionEnabled = false);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    motionEnabled = true;
    // Animations repeat (live dot), so pump time instead of settling.
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    for (final r in ['4', '6', '1', '0', '0', '0']) {
      await tester.tap(find.widgetWithText(FilledButton, r));
      await settle();
    }
    expect(find.text('Next bowler'), findsOneWidget, reason: 'over ended');
    await tester.ensureVisible(find.textContaining('Eve'));
    await tester.tap(find.textContaining('Eve'));
    await settle();
    await tester.tap(find.text('Wicket'));
    await settle();
    await tester.tap(find.text('Confirm'));
    await settle();
    expect(tester.takeException(), isNull);
  });
}
