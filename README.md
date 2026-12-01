# Cricket Scorer

A simple, offline cricket scoring app built with Flutter (Dart), so one codebase
runs on both Android and iOS.

## Features

- **Player registry** – register players once by unique name (case-insensitive)
  and reuse them in any team. Career stats accumulate across matches.
- **Teams** – any size from 3 to 12 players, picked from the registry
  (new players can be added inline while building a team).
- **Match setup** – either pick two saved teams, or use **Quick sides**: tap
  the players who turned up (add new ones on the spot), let the app share them
  out evenly, shuffle or move names across, and name the sides. Quick sides
  are not saved to the Teams list. Then choose overs per side, which side bats
  first and the match type:
  - Two innings (both teams bat, second side chases first total + 1)
  - Chase a set target (single innings against a target you enter)
  - Single innings, no target
- **Scoring** – pick striker, non-striker and opening bowler from chips, then
  tap 0/1/2/3/4/6, 1 D (declared single), Wide, No ball or Wicket. Extras and
  wickets open a bottom sheet with big tappable options. The live view shows
  an animated score, overs and chase progress bars, the current partnership,
  a one-line description of the last ball and a colour-coded "this over"
  strip. Tap the non-striker to change strike; End innings early is under the
  app bar menu. The app applies the rules automatically:
  - batters cross on odd runs; a declared single ("1 D") adds a run to the
    batter without the batters crossing
  - ends change and a new bowler is required after every 6 legal balls;
    the previous over's bowler is excluded
  - wides and no-balls don't count as balls; the 1-run penalty goes to extras,
    runs off the bat on a no-ball go to the batter
  - wickets: bowled, caught, LBW, stumped, run out (either end, with runs
    completed, off a legal ball / wide / no-ball) and hit wicket; the new
    batter takes the dismissed batter's end
  - single batting is allowed: when the last partner falls, the remaining
    batter carries on alone, so all out means every batter is dismissed
  - innings ends on all out, overs complete or target reached; matches end
    and produce a result line
  - Undo any ball, manual Swap strike, End innings early (and reopen it)
  - **Retired hurt** (app bar menu → *Retire batter*): not a wicket and no
    ball is bowled; a fresh batter comes in at that end, or the partner bats
    on alone. The batter is shown "retired hurt" (not out) and can come back
    later — they are offered as *returning* whenever a wicket falls or
    another batter retires. Works between overs too, and Undo reverses it.
  - **Super over**: when a two-innings match is tied, *Play super over*
    starts one. ICC style: the side that batted second bats first, one over
    and two wickets each, and the other side chases. A tied super over can
    be followed by another. The result reads e.g. "Match tied (Tigers won
    the Super Over)". Super-over figures do not count in career stats or
    records. *Cancel super over* takes it back before the first ball.
- **Match centre** (Scorecard button, history, home) – Cricbuzz-style tabs
  for a live or saved match, following the live match as it is scored:
  - *Summary*: live status or result, every innings score, top performers,
    match info and line-ups
  - *Scorecard*: batting and bowling cards with dismissals (incl. retired
    hurt), extras, total, fall of wickets and partnerships
  - *Commentary*: ball-by-ball, newest first, with over-end summaries
  - *Stats*: run rate, fours, sixes, dot balls, boundary share, extras; a
    runs-per-over chart with wickets marked (tap a bar for the over, plus an
    over-by-over table); a run worm comparing both innings; partnerships
- **Stats** – Batting and Bowling career tables, *Records* (most runs and
  wickets, highest scores, best bowling, most sixes/fours, best strike rate
  and economy with minimums) and *Teams* (played/won/lost/tied by team
  name). Player pages add 50s/100s, 3W/5W hauls, recent form and a match log
  that opens each match centre. History shows scorecard-style result cards.
- **Clubs** (sign in with Google) – share players, teams and matches with a
  club. Members follow live matches from their own phones; the owner makes
  members scorers or viewers, shares a 6-character invite code, can hand the
  club to another member or delete it. Works offline (Firestore cache) and
  syncs when back online; when a club has more than one scorer, scoring
  pauses offline so two phones can't score out of step, and the server only
  accepts each match update in order. Without signing in, everything stays
  on the phone.
- **Share the scorecard** as a red/black/gold image card (1080 px, made for
  WhatsApp) or as text.
- **Sound & vibration** – a crowd roar for fours and sixes and a sting for
  wickets, plus haptics; each can be switched off in Settings.
- **Backup & restore** – export players, teams and match history as a JSON
  file via the share sheet, and import it on any phone. Import merges:
  players and teams by name, matches by id. Career stats are always
  recalculated from the matches in history, so importing twice or on a phone
  that already has some of the data never double counts. Deleting a match
  from history removes its stats too.
- **Scorecards** for live and completed matches, **match history**, and
  **player stats** (batting and bowling tables with averages, strike rate,
  economy and best figures).
- Everything is saved locally after every tap, so a closed app resumes where
  it left off.

## Project layout

```
lib/
  main.dart                    app entry, Firebase, theme, provider wiring
  theme.dart                   "Floodlit" red/black/gold theme, light/dark setting
  models/                      Player, Team, Ball/Innings (rules engine), CricketMatch
  services/app_state.dart      players/teams/matches; local JSON persistence or club mode
  services/match_command.dart  every scoring action as data
  services/score_controller.dart applies scoring actions, reports refusals
  cloud/                       Google sign-in, clubs, Firestore sync (ClubMirror/ClubSync)
  screens/                     welcome, home, club, players, teams, setup, scoring,
                               match centre, stats, history, backup, settings
  ui/                          arena background, kit widgets, celebrations, sound/haptics
  widgets/                     charts, toss coin, scorecard image card, tips
firestore.rules                club security rules (tests in firestore_tests/)
tool/                          generators for the app icon and sounds
test/                          engine, state, sync and widget tests
```

## Running

1. Install Flutter (https://docs.flutter.dev/get-started/install) and the
   Android SDK (Android Studio) and/or Xcode for iOS.
2. Firebase config is kept out of the repo:
   - `cp .env.example .env` and fill in the values from Firebase console →
     Project settings → your Android app.
   - Download `google-services.json` from the same page into `android/app/`
     (`android/app/google-services.json.example` shows its shape).
   Both files are gitignored. Without `.env` the app still runs, offline only.
3. In this folder:

```bash
flutter pub get
flutter test                                    # rules engine, persistence and scoring UI tests
flutter run --dart-define-from-file=.env        # on a connected device / emulator
flutter build apk --dart-define-from-file=.env  # Android release APK
```
