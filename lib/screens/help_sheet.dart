import 'package:flutter/material.dart';

import '../theme.dart';
import '../ui/kit.dart';
import 'whats_new_sheet.dart';

/// Topics in the help sheet; [showHelpSheet] can open one straight away.
enum HelpTopic {
  start,
  scoring,
  extras,
  wickets,
  overs,
  finish,
  clubs,
  together,
  more,
}

class _Topic {
  final HelpTopic id;
  final IconData icon;
  final String title;
  final List<String> lines;
  const _Topic(this.id, this.icon, this.title, this.lines);
}

const _topics = [
  _Topic(HelpTopic.start, Icons.flag_outlined, 'Getting started', [
    'Add your players once under Players, then group them into Teams.',
    'New match: pick two teams (or make one-off sides), the overs and the format.',
    'Use Toss a coin to settle who bats; the result can go straight into the match.',
    'Choose the openers and the bowler, then score ball by ball.',
    'Odd numbers? One player can play for both sides: put them in both teams, or in Quick sides tap their name until it shows ↔. They bat and bowl for both, but never bowl while they are batting.',
  ]),
  _Topic(HelpTopic.scoring, Icons.sports_cricket, 'Scoring a ball', [
    'Tap 0–6 for runs off the bat. 4 and 6 are boundaries.',
    '"1 D" is a single where the batters don\'t cross (e.g. a dropped run-out chance).',
    'Tap the non-striker to change strike by hand.',
    'Tap the bowler card to change or retire the bowler.',
    'Undo takes back the last ball, even after an over or innings has ended.',
  ]),
  _Topic(HelpTopic.extras, Icons.add_circle_outline, 'Extras', [
    'A wide is one tap: just its 1 run. If the batters also ran, hold the Wide button to add those runs (or turn on "Ask for runs on a wide" in Settings).',
    'No ball adds a run and asks how many came off the bat. Both are bowled again.',
    'Byes and Leg byes are runs that didn\'t come off the bat. They count as balls and don\'t go against the bowler.',
    'All extras show in the scorecard total.',
  ]),
  _Topic(HelpTopic.wickets, Icons.close, 'Wickets and retiring', [
    'Tap Wicket and answer the questions in order (how out, then who comes in); each one folds away once answered, and you can tap it to change. For a catch, run out or stumping you can name the fielder (optional). It counts in their fielding stats.',
    'Run out asks which batter was out, and works off a wide or a no ball too.',
    'The Retire button (next to Undo) takes a batter off without a wicket: hurt, or retiring at a set score. They can come back later.',
    'Tap the other batter to change strike.',
  ]),
  _Topic(HelpTopic.overs, Icons.timelapse, 'Overs and innings', [
    'After six legal balls you choose the next bowler. The same bowler can\'t bowl two overs in a row.',
    'Bowler can\'t finish an over (injured, or going in to bat)? More ⋮ › Retire bowler and pick who bowls the rest. Neither of them can bowl the next over. Switch on "injured" to keep them out for the rest of the innings.',
    'Changed the bowler by mistake? Undo puts the old one back.',
    'An innings ends when the overs run out, the side is all out or the target is reached.',
    'More ⋮ › End innings closes it early (e.g. a declaration). Reopen innings brings it back.',
  ]),
  _Topic(HelpTopic.finish, Icons.emoji_events_outlined, 'Finishing a match', [
    'Save match & update stats files the match and updates everyone\'s career stats.',
    'Save & play again saves it and starts the next match straight away: same teams, same format, the winner batting first. If there\'s no winner, you choose.',
    'A tie in a two-innings match offers a super over: one over and two wickets each, and you choose who bats first. If that\'s tied too, play another.',
    'Super over figures don\'t count in career stats.',
    'Share scorecard sends a picture card (good for WhatsApp) or plain text.',
  ]),
  _Topic(HelpTopic.clubs, Icons.groups_2_outlined, 'Clubs and live scores', [
    'Sign in with Google to make a club, or join one with its invite code.',
    'Everyone in the club shares players, teams and matches. Viewers follow live scores, and the owner can make them scorers.',
    'Scoring works offline. Changes are sent when you\'re back online.',
    'If other scorers are in the club, scoring pauses while you\'re offline so two phones can\'t overwrite each other.',
    'The badge above the score shows who is scoring and how many are watching. Tap it to see names.',
    'Scoring alone saves data: balls are sent in small groups within a few seconds. As soon as someone opens the match, every ball goes out immediately.',
  ]),
  _Topic(HelpTopic.together, Icons.handshake_outlined, 'Scoring together', [
    'One person scores a match at a time; everyone else in the club watches it live.',
    'Want to score? Open the live match (from Home or its match centre) and tap Ask to score. The scorer sees "… wants to score" and taps Hand over or Decline.',
    'Once handed over, you score and they follow as a viewer. Anyone in the club can ask, even viewers; they can score that match but not start new ones.',
    'Whoever started the match, and the club owner, can tap Take back scoring at any time, without asking.',
    'Scorer\'s phone died or they closed the app? About a minute after you ask, if they are still away, Take over now appears.',
    'Taking back from a scorer who is offline loses any balls on their phone that had not synced yet, so do it only when needed.',
  ]),
  _Topic(HelpTopic.more, Icons.tips_and_updates_outlined, 'More tips', [
    'Player stats and Match history have records, leaderboards and team results.',
    'Backup saves your data to a file you can restore on another phone.',
    'Settings: night or day theme, crowd sounds and vibration.',
    'Handing the phone to someone else to score? Just lock it. While the scoring screen is open, it shows over the lock screen and stays on, and only scoring works until the phone is unlocked (Settings › Score over the lock screen).',
  ]),
];

/// Tips and guides in a bottom sheet, opened from the help icon.
Future<void> showHelpSheet(BuildContext context, {HelpTopic? open}) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _HelpSheet(open: open),
    );

class _HelpSheet extends StatelessWidget {
  final HelpTopic? open;
  const _HelpSheet({this.open});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          const SectionHeader(
            'Help & tips',
            padding: EdgeInsets.fromLTRB(2, 0, 2, 8),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(
                Icons.new_releases_outlined,
                color: Palette.gold,
              ),
              title: Text("What's new", style: text.titleMedium),
              subtitle: const Text('See what changed in each version'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showWhatsNewSheet(context),
            ),
          ),
          for (final t in _topics)
            Card(
              clipBehavior: Clip.antiAlias,
              margin: const EdgeInsets.only(bottom: 8),
              child: Theme(
                // No divider lines when a tile opens.
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: PageStorageKey(t.id),
                  initiallyExpanded: t.id == open,
                  leading: Icon(t.icon, color: scheme.primary),
                  title: Text(t.title, style: text.titleMedium),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final l in t.lines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 7, right: 10),
                              child: Container(
                                width: 5,
                                height: 5,
                                color: scheme.primary,
                              ),
                            ),
                            Expanded(child: Text(l, style: text.bodyMedium)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
