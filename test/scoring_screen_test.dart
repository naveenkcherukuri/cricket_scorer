import 'package:cricket_scorer/ui/feedback.dart';
import 'package:cricket_scorer/ui/kit.dart';
import 'package:cricket_scorer/theme.dart';
import 'package:cricket_scorer/cloud/cloud_service.dart';
import 'package:cricket_scorer/main.dart';
import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/screens/scoring_screen.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:cricket_scorer/services/match_command.dart';
import 'package:cricket_scorer/services/score_controller.dart';
import 'package:cricket_scorer/services/scoring_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> seededState() async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await s.load();
  for (final n in ['Ann', 'Bob', 'Cid', 'Dev', 'Eve', 'Fay']) {
    s.addPlayer(n);
  }
  String id(String n) => s.players.firstWhere((p) => p.name == n).id;
  s.saveTeam(name: 'Lions', playerIds: [id('Ann'), id('Bob'), id('Cid')]);
  s.saveTeam(name: 'Tigers', playerIds: [id('Dev'), id('Eve'), id('Fay')]);
  final m = s.startMatch(
    teamA: s.teams[0],
    teamB: s.teams[1],
    overs: 2,
    type: MatchType.twoInnings,
    battingFirstId: s.teams[0].id,
  );
  m.currentInnings!
    ..setOpeners(id('Ann'), id('Bob'))
    ..setBowler(id('Dev'));
  s.commit();
  return s;
}

/// Lay the screen out at a typical phone size (360×780 logical px).
void phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Widget wrap(
  AppState s,
  Widget child, {
  Brightness brightness = Brightness.dark,
}) {
  // Test taps come milliseconds apart; don't treat them as double taps.
  padDebounce = Duration.zero;
  motionEnabled = false;
  Fx.audioAvailable = false;
  return _wrap(s, child, brightness);
}

Widget _wrap(AppState s, Widget child, Brightness brightness) => MultiProvider(
  providers: [
    ChangeNotifierProvider.value(value: s),
    ChangeNotifierProvider(create: (_) => ScoreController(s)),
    ChangeNotifierProvider(create: (_) => CloudService.disabled(s)),
  ],
  child: MaterialApp(theme: buildTheme(brightness), home: child),
);

/// The scoreboard's runs/wickets, e.g. "4/0".
String score(WidgetTester tester) =>
    tester.widget<RollingNumber>(find.byKey(const Key('score'))).text;

/// Name shown on the highlighted (striker) batter row.
String striker(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('striker-name'))).data!;

void main() {
  testWidgets('home screen renders and shows the resumable match', (
    tester,
  ) async {
    final s = await seededState();
    await tester.pumpWidget(wrap(s, const CricketScorerApp()));
    // CricketScorerApp creates its own provider; just make sure it boots.
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Cricket Scorer'), findsOneWidget);
    expect(find.text('Match in progress'), findsOneWidget);
    expect(find.text('Resume scoring'), findsOneWidget);
  });

  testWidgets('scoring pad updates score, handles wicket and undo', (
    tester,
  ) async {
    final s = await seededState();
    phoneSize(tester);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();

    expect(score(tester), '0/0');
    expect(striker(tester), 'Ann');

    await tester.tap(find.widgetWithText(FilledButton, '4'));
    await tester.pumpAndSettle();
    expect(score(tester), '4/0');
    expect(find.text('Last ball: FOUR by Ann'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '1'));
    await tester.pumpAndSettle();
    expect(score(tester), '5/0');
    expect(striker(tester), 'Bob', reason: 'single rotates strike');

    // Wide: one tap, just the 1 run, no sheet (the default).
    await tester.tap(find.text('Wide'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(score(tester), '6/0');
    expect(find.text('Wd'), findsOneWidget);

    // Wicket: bowled (the striker is out); Cid, the only one left, comes in.
    await tester.tap(find.text('Wicket'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ButtonStyleButton>(
            find.byKey(const ValueKey('wicket-confirm')),
          )
          .onPressed,
      isNull,
      reason: 'nothing picked yet',
    );
    await tester.tap(find.byKey(const ValueKey('how-bowled')));
    await tester.pumpAndSettle();
    expect(find.text('Last wicket — innings will end.'), findsNothing);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(score(tester), '6/1');
    expect(striker(tester), 'Cid');
    expect(find.text('Last ball: WICKET! Bob b Dev'), findsOneWidget);

    // Undo the wicket: asks first, then says what was undone.
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(
      find.text('This takes back the wicket of Bob (Bowled).'),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Undo'),
      ),
    );
    await tester.pumpAndSettle();
    expect(score(tester), '6/0');
    expect(striker(tester), 'Bob');
    expect(find.text('Undid wicket of Bob (Bowled)'), findsOneWidget);
    // No Swap button (tap a batter to change strike); its slot retires a
    // batter instead.
    expect(find.text('Swap'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Retire'));
    await tester.pumpAndSettle();
    expect(find.text('Retired hurt'), findsOneWidget);
  });

  testWidgets('tapping the non-striker changes strike', (tester) async {
    final s = await seededState();
    phoneSize(tester);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    expect(striker(tester), 'Ann');

    await tester.tap(find.text('Bob'));
    await tester.pumpAndSettle();
    expect(striker(tester), 'Bob');

    // Tapping the current striker does nothing.
    await tester.tap(find.text('Bob'));
    await tester.pumpAndSettle();
    expect(striker(tester), 'Bob');
  });

  testWidgets('end of over asks for a new bowler and excludes the last one', (
    tester,
  ) async {
    final s = await seededState();
    phoneSize(tester);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.widgetWithText(FilledButton, '0'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Next bowler'), findsOneWidget);
    // Scrolled below the picker on a phone, but built.
    expect(find.text('Over 1 complete', skipOffstage: false), findsOneWidget);
    expect(find.text('Dev bowled the last over'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('Eve'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Eve'));
    await tester.pumpAndSettle();
    expect(find.text('Next bowler'), findsNothing);
    expect(find.text('Eve'), findsOneWidget);
    expect(
      s.currentMatch!.currentInnings!.bowlerId,
      s.players.firstWhere((p) => p.name == 'Eve').id,
    );
  });

  testWidgets('End innings lives in the app bar menu and can be reopened', (
    tester,
  ) async {
    final s = await seededState();
    phoneSize(tester);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '2'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('End innings early'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('End innings'));
    await tester.pumpAndSettle();
    expect(find.text('Innings over'), findsOneWidget);

    // Reopening keeps the two runs that were scored.
    await tester.tap(find.text('Reopen innings'));
    await tester.pumpAndSettle();
    expect(score(tester), '2/0');
  });

  testWidgets('caught: the catcher is optional and shows in the last ball', (
    tester,
  ) async {
    final s = await seededState();
    phoneSize(tester);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Wicket'));
    await tester.pumpAndSettle();
    expect(find.text('Caught by'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Caught'));
    await tester.pumpAndSettle();
    // The next step, the optional catcher, opens by itself.
    expect(find.text('Caught by'), findsOneWidget);
    expect(find.text('optional'), findsOneWidget);
    expect(find.text('Dev (bowler)'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Eve'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Last ball: WICKET! Ann c Eve b Dev'), findsOneWidget);
  });

  testWidgets('scoring pauses with a reason while blocked', (tester) async {
    final s = await seededState();
    phoneSize(tester);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    s.scoringBlockedReason = 'No internet. Your club has more than one scorer';
    s.applyCloud();
    await tester.pumpAndSettle();
    expect(find.textContaining('No internet'), findsWidgets);
    // Taps on the paused pad do nothing.
    await tester.tap(
      find.widgetWithText(FilledButton, '4'),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(score(tester), '0/0');
    // Back online: scoring works again.
    s.scoringBlockedReason = null;
    s.applyCloud();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '4'));
    await tester.pumpAndSettle();
    expect(score(tester), '4/0');
  });

  testWidgets('the very first refusal on the screen is shown', (tester) async {
    phoneSize(tester);
    final s = await seededState();
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    final ctl = Provider.of<ScoreController>(
      tester.element(find.byType(ScoringScreen)),
      listen: false,
    );
    ctl.dispatch(MatchCommand.startNextInnings()); // refused: innings live
    await tester.pumpAndSettle();
    expect(find.text('Cannot start the next innings yet'), findsOneWidget);
  });

  group('wides', () {
    tearDown(ScoringPrefs.instance.reset);

    testWidgets('long-press asks for the runs the batters took', (
      tester,
    ) async {
      final s = await seededState();
      phoneSize(tester);
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Wide'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '2').last);
      await tester.pumpAndSettle();
      expect(score(tester), '3/0');
      expect(s.currentMatch!.currentInnings!.legalBalls, 0);
    });

    testWidgets('with the setting on, every wide asks', (tester) async {
      ScoringPrefs.instance.askWideRuns = true;
      final s = await seededState();
      phoneSize(tester);
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      expect(find.text('hold: runs'), findsNothing);
      await tester.tap(find.text('Wide'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
    });
  });

  testWidgets('a skipped catcher does not skip the run-out fielder', (
    tester,
  ) async {
    final s = await seededState();
    phoneSize(tester);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wicket'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('how-caught')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('skip-fielder-caught')));
    await tester.pumpAndSettle();
    expect(find.text('Not recorded'), findsOneWidget);
    // Change to run out: the fielder question is asked afresh.
    await tester.tap(find.byKey(const ValueKey('step-how')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('how-runOut')));
    await tester.pumpAndSettle();
    expect(find.text('Not recorded'), findsNothing);
  });

  testWidgets('the Wide hint follows the setting', (tester) async {
    final s = await seededState();
    phoneSize(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: ScoringPrefs.instance,
        child: wrap(s, const ScoringScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('hold: runs'), findsOneWidget);
    await ScoringPrefs.instance.setAskWideRuns(true);
    await tester.pumpAndSettle();
    expect(find.text('hold: runs'), findsNothing);
    ScoringPrefs.instance.reset();
  });
}
