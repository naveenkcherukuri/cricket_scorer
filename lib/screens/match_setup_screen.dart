import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/match.dart';
import '../models/team.dart';
import '../services/app_state.dart';
import 'players_screen.dart';
import 'scoring_screen.dart';
import 'teams_screen.dart';
import '../ui/kit.dart';
import '../widgets/toss.dart';

class MatchSetupScreen extends StatefulWidget {
  const MatchSetupScreen({super.key});

  @override
  State<MatchSetupScreen> createState() => _MatchSetupScreenState();
}

class _MatchSetupScreenState extends State<MatchSetupScreen> {
  static const _presets = [5, 6, 7, 8, 10];

  /// Quick sides: split registered players into two ad-hoc teams that are
  /// not saved to the Teams list.
  bool? _quick;
  final List<String> _sideA = [];
  final List<String> _sideB = [];
  final _nameA = TextEditingController(text: 'Side A');
  final _nameB = TextEditingController(text: 'Side B');

  Team? _teamA;
  Team? _teamB;
  bool _teamABatsFirst = true;

  /// Recorded toss, if any. Cleared when the sides or the batting choice
  /// are changed by hand, since it would no longer match.
  TossOutcome? _toss;
  MatchType _type = MatchType.twoInnings;
  int? _oversPreset = 10;
  final _overs = TextEditingController();

  /// Focus of the small "other" overs box; focusing it switches to custom.
  final _oversFocus = FocusNode();
  final _target = TextEditingController(text: '50');

  int? get _oversValue => _oversPreset ?? int.tryParse(_overs.text.trim());

  /// Problems are shown as a neutral hint until the user starts choosing.
  bool _touched = false;

  @override
  void setState(VoidCallback fn) {
    _touched = true;
    super.setState(fn);
  }

  @override
  void dispose() {
    for (final c in [_nameA, _nameB, _overs, _target]) {
      c.dispose();
    }
    _oversFocus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ quick sides

  bool _picked(String id) => _sideA.contains(id) || _sideB.contains(id);

  void _pick(String id) {
    if (_picked(id)) return;
    (_sideA.length <= _sideB.length ? _sideA : _sideB).add(id);
  }

  void _unpick(String id) {
    _sideA.remove(id);
    _sideB.remove(id);
  }

  /// The player on both sides, if any.
  String? get _common => _sideA.where(_sideB.contains).firstOrNull;

  /// Side A → side B → both sides (if nobody else is) → side A.
  void _move(String id) {
    final inA = _sideA.contains(id);
    final inB = _sideB.contains(id);
    if (inA && inB) {
      _sideB.remove(id);
    } else if (inA) {
      _sideA.remove(id);
      _sideB.add(id);
    } else if (inB) {
      if (_common == null) {
        _sideA.add(id);
      } else {
        _sideB.remove(id);
        _sideA.add(id);
      }
    }
  }

  void _shuffle() {
    final pool = {..._sideA, ..._sideB}.toList()..shuffle(Random());
    _sideA.clear();
    _sideB.clear();
    for (var i = 0; i < pool.length; i++) {
      (i.isEven ? _sideA : _sideB).add(pool[i]);
    }
  }

  // -------------------------------------------------------------- validate

  String? _validate(bool quick) {
    if (quick) {
      final a = _nameA.text.trim();
      final b = _nameB.text.trim();
      if (_sideA.length + _sideB.length < Team.minPlayers * 2) {
        return 'Pick at least ${Team.minPlayers * 2} players';
      }
      if (_sideA.length < Team.minPlayers || _sideB.length < Team.minPlayers) {
        return 'Each side needs at least ${Team.minPlayers} players';
      }
      if (_sideA.length > Team.maxPlayers || _sideB.length > Team.maxPlayers) {
        return 'A side can have at most ${Team.maxPlayers} players';
      }
      if (a.isEmpty || b.isEmpty) return 'Give both sides a name';
      if (a.toLowerCase() == b.toLowerCase()) {
        return 'The two sides need different names';
      }
    } else {
      if (_teamA == null || _teamB == null) {
        return 'Pick both teams to continue';
      }
      if (_teamA == _teamB) return 'Pick two different teams';
      if (_teamA!.playerIds.length < Team.minPlayers ||
          _teamB!.playerIds.length < Team.minPlayers) {
        return 'Each team needs at least ${Team.minPlayers} players';
      }
      final shared = context.read<AppState>().commonPlayersProblem(
        _teamA!.playerIds,
        _teamB!.playerIds,
      );
      if (shared != null) return shared;
    }
    final overs = _oversValue;
    if (overs == null || overs < 1 || overs > 50) {
      return 'Overs must be between 1 and 50';
    }
    final target = int.tryParse(_target.text.trim());
    if (_type == MatchType.chaseTarget && (target == null || target < 1)) {
      return 'Enter a valid target';
    }
    if (_type == MatchType.chaseTarget && target! > overs * 36) {
      return 'A target of $target is not reachable in $overs overs';
    }
    return null;
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // Default to quick sides when there are no saved teams to choose from.
    final quick = _quick ??= state.teams.length < 2;
    // Drop stale references if a team or player was deleted meanwhile.
    if (_teamA != null && !state.teams.contains(_teamA)) _teamA = null;
    if (_teamB != null && !state.teams.contains(_teamB)) _teamB = null;
    _sideA.removeWhere((id) => state.playerById(id) == null);
    _sideB.removeWhere((id) => state.playerById(id) == null);

    final error = _validate(quick);
    final aName = quick ? _nameA.text.trim() : (_teamA?.name ?? 'Team A');
    final bName = quick ? _nameB.text.trim() : (_teamB?.name ?? 'Team B');

    final narrow = MediaQuery.sizeOf(context).width < 360;

    return Scaffold(
      appBar: AppBar(title: const Text('New match')),
      // Tap outside a text field to put the keyboard away (the number pad
      // has no Done key on some keyboards).
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.translucent,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: true,
                        icon: narrow ? null : const Icon(Icons.shuffle),
                        label: const Text('Quick sides'),
                      ),
                      ButtonSegment(
                        value: false,
                        icon: narrow ? null : const Icon(Icons.groups),
                        label: const Text('Saved teams'),
                      ),
                    ],
                    showSelectedIcon: !narrow,
                    selected: {quick},
                    onSelectionChanged: (s) => setState(() {
                      _quick = s.first;
                      _toss = null;
                    }),
                  ),
                  if (quick)
                    ..._quickSection(context, state)
                  else
                    ..._savedTeamsSection(context, state),
                  _section(context, 'Overs per side'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final o in _presets)
                        ChoiceChip(
                          label: Text('$o'),
                          selected: _oversPreset == o,
                          onSelected: (_) => setState(() {
                            _oversPreset = o;
                            _overs.clear();
                            _oversFocus.unfocus();
                          }),
                        ),
                      // Any other number, typed in place.
                      SizedBox(
                        width: 76,
                        child: TextField(
                          key: const Key('custom-overs'),
                          controller: _overs,
                          focusNode: _oversFocus,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          textAlign: TextAlign.center,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(2),
                          ],
                          onTap: () => setState(() => _oversPreset = null),
                          onChanged: (_) => setState(() => _oversPreset = null),
                          decoration: InputDecoration(
                            hintText: 'Other',
                            isDense: true,
                            filled: _oversPreset == null,
                            fillColor: scheme.secondaryContainer,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  _section(context, 'Match type'),
                  Card(
                    margin: EdgeInsets.zero,
                    child: RadioGroup<MatchType>(
                      groupValue: _type,
                      onChanged: (v) => setState(() => _type = v!),
                      child: Column(
                        children: [
                          for (final t in MatchType.values)
                            RadioListTile<MatchType>(
                              value: t,
                              title: Text(t.label),
                              subtitle: Text(_typeHint(t)),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (_type == MatchType.chaseTarget)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: TextField(
                        controller: _target,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(4),
                        ],
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Target runs',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        const SlashMark(height: 16),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _type == MatchType.twoInnings
                                ? 'Batting first'
                                : 'Batting side',
                            style: text.titleMedium,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _doToss(
                            aName.isEmpty ? 'Side A' : aName,
                            bName.isEmpty ? 'Side B' : bName,
                          ),
                          icon: const Icon(Icons.toll_outlined),
                          label: Text(_toss == null ? 'Toss' : 'Toss again'),
                        ),
                      ],
                    ),
                  ),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: true,
                        icon: const Icon(Icons.sports_cricket),
                        label: Text(
                          aName.isEmpty ? 'Side A' : aName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ButtonSegment(
                        value: false,
                        icon: const Icon(Icons.sports_cricket),
                        label: Text(
                          bName.isEmpty ? 'Side B' : bName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    selected: {_teamABatsFirst},
                    onSelectionChanged: (s) => setState(() {
                      _teamABatsFirst = s.first;
                      _toss = null;
                    }),
                  ),
                  if (_toss != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Icon(Icons.toll, size: 18, color: scheme.primary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${_toss!.sideAWon ? aName : bName} won the toss and chose to ${_toss!.choseBat ? 'bat' : 'bowl'}',
                              style: text.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            // Pinned below the list, inside the body, so it stays above the
            // keyboard (the body shrinks) and clear of the navigation bar.
            Material(
              color: scheme.surfaceContainer,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (error != null)
                        Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 16,
                              color: _touched
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                error,
                                style: TextStyle(
                                  color: _touched
                                      ? scheme.error
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        )
                      else
                        Text(
                          _summary(aName, bName),
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: error == null
                            ? () => _start(state, quick)
                            : null,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Start match'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _doToss(String aName, String bName) async {
    FocusScope.of(context).unfocus();
    final t = await showMatchTossSheet(context, sideA: aName, sideB: bName);
    if (t == null || !mounted) return;
    setState(() {
      _toss = t;
      // The winner bats if they chose to, otherwise the other side does.
      _teamABatsFirst = t.sideAWon == t.choseBat;
    });
  }

  // ---------------------------------------------------------- quick section

  List<Widget> _quickSection(BuildContext context, AppState state) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final picked = {..._sideA, ..._sideB}.length;
    final common = _common;
    return [
      _section(context, 'Who is playing?'),
      Text(
        'Tap players to include them; they are shared out evenly. '
        'Tap a name under a side to move it across. Tap once more and they '
        'play for both sides (one player at most).',
        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final p in state.players)
            FilterChip(
              label: Text(p.name, overflow: TextOverflow.ellipsis),
              selected: _picked(p.id),
              onSelected: (v) =>
                  setState(() => v ? _pick(p.id) : _unpick(p.id)),
            ),
          ActionChip(
            avatar: const Icon(Icons.person_add, size: 18),
            label: const Text('New player'),
            onPressed: () async {
              final id = await showAddPlayerDialog(context);
              if (id != null && mounted) setState(() => _pick(id));
            },
          ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: Text(
              '$picked selected',
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          TextButton.icon(
            onPressed: picked < 2 ? null : () => setState(_shuffle),
            icon: const Icon(Icons.shuffle, size: 18),
            label: const Text('Shuffle'),
          ),
          IconButton(
            tooltip: 'Clear',
            onPressed: picked == 0
                ? null
                : () => setState(() {
                    _sideA.clear();
                    _sideB.clear();
                  }),
            icon: const Icon(Icons.clear),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _SideCard(
              name: _nameA,
              ids: _sideA,
              common: common,
              nameOf: state.playerName,
              onMove: (id) => setState(() => _move(id)),
              onNameChanged: () => setState(() {}),
              moveIcon: Icons.arrow_forward,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _SideCard(
              name: _nameB,
              ids: _sideB,
              common: common,
              nameOf: state.playerName,
              onMove: (id) => setState(() => _move(id)),
              onNameChanged: () => setState(() {}),
              moveIcon: Icons.arrow_back,
            ),
          ),
        ],
      ),
      if (common != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              const CommonBadge(size: 11),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${state.playerName(common)} plays for both sides: bats and '
                  'bowls for each, never bowling while batting.',
                  style: text.bodySmall,
                ),
              ),
            ],
          ),
        ),
    ];
  }

  // ----------------------------------------------------- saved teams section

  List<Widget> _savedTeamsSection(BuildContext context, AppState state) {
    if (state.teams.length < 2) {
      return [
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.groups),
            title: const Text('You need two saved teams for this option'),
            subtitle: const Text(
              'Or use Quick sides to split players on the spot.',
            ),
            trailing: FilledButton.tonal(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const TeamsScreen()),
              ),
              child: const Text('Teams'),
            ),
          ),
        ),
      ];
    }
    return [
      _section(context, 'Teams'),
      _teamPicker(
        state,
        'Team A',
        _teamA,
        (t) => setState(() {
          _teamA = t;
          _toss = null;
        }),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: (_teamA == null && _teamB == null)
              ? null
              : () => setState(() {
                  final t = _teamA;
                  _teamA = _teamB;
                  _teamB = t;
                  _toss = null;
                }),
          icon: const Icon(Icons.swap_vert),
          label: const Text('Swap'),
        ),
      ),
      _teamPicker(
        state,
        'Team B',
        _teamB,
        (t) => setState(() {
          _teamB = t;
          _toss = null;
        }),
      ),
    ];
  }

  Widget _teamPicker(
    AppState state,
    String label,
    Team? value,
    ValueChanged<Team?> onChanged,
  ) {
    final names = value?.playerIds.map(state.playerName).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<Team>(
          // Keyed by the value so Swap (which changes it from outside) shows.
          key: ValueKey('$label-${value?.id}'),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: const Icon(Icons.groups),
            border: const OutlineInputBorder(),
          ),
          items: state.teams
              .map(
                (t) => DropdownMenuItem(
                  value: t,
                  child: Text(
                    '${t.name} (${t.playerIds.length})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: onChanged,
        ),
        if (value != null && _savedCommon(state) != null && label == 'Team B')
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Row(
              children: [
                const CommonBadge(size: 11),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${state.playerName(_savedCommon(state)!)} plays for both sides',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        if (names != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Text(
              names,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- helpers

  /// The one player both picked teams share, if exactly one.
  String? _savedCommon(AppState state) {
    final a = _teamA, b = _teamB;
    if (a == null || b == null || a.id == b.id) return null;
    final shared = a.playerIds.where(b.playerIds.contains).toList();
    return shared.length == 1 ? shared.single : null;
  }

  String _typeHint(MatchType t) => switch (t) {
    MatchType.twoInnings => 'Second side chases the first total + 1',
    MatchType.chaseTarget => 'One innings against a target you set',
    MatchType.singleInnings => 'One innings, just record the score',
  };

  String _summary(String aName, String bName) {
    final first = _teamABatsFirst ? aName : bName;
    final overs = _oversValue;
    return switch (_type) {
      MatchType.twoInnings => '$first bat first · $overs overs a side',
      MatchType.chaseTarget =>
        '$first chase ${_target.text.trim()} in $overs overs',
      MatchType.singleInnings => '$first bat $overs overs',
    };
  }

  Widget _section(BuildContext context, String title) => SectionHeader(title);

  void _start(AppState state, bool quick) {
    final Team teamA;
    final Team teamB;
    if (quick) {
      // Ad-hoc sides: real Team objects for the match snapshot, but not
      // added to the saved Teams list.
      teamA = Team(
        id: AppState.newId(),
        name: _nameA.text.trim(),
        playerIds: List.of(_sideA),
      );
      teamB = Team(
        id: AppState.newId(),
        name: _nameB.text.trim(),
        playerIds: List.of(_sideB),
      );
    } else {
      teamA = _teamA!;
      teamB = _teamB!;
    }
    final target = int.tryParse(_target.text.trim());
    state.startMatch(
      teamA: teamA,
      teamB: teamB,
      overs: _oversValue!,
      type: _type,
      battingFirstId: _teamABatsFirst ? teamA.id : teamB.id,
      chaseTarget: _type == MatchType.chaseTarget ? target : null,
      tossWinnerId: _toss == null
          ? null
          : (_toss!.sideAWon ? teamA.id : teamB.id),
      tossChoseBat: _toss?.choseBat,
    );
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const ScoringScreen()),
      (route) => route.isFirst,
    );
  }
}

/// One ad-hoc side: editable name plus its players. Tapping a player moves
/// them to the other side.
class _SideCard extends StatelessWidget {
  final TextEditingController name;
  final List<String> ids;

  /// The player on both sides, shown with a ↔ badge.
  final String? common;
  final String Function(String) nameOf;
  final ValueChanged<String> onMove;
  final VoidCallback onNameChanged;
  final IconData moveIcon;

  const _SideCard({
    required this.name,
    required this.ids,
    this.common,
    required this.nameOf,
    required this.onMove,
    required this.onNameChanged,
    required this.moveIcon,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final ok = ids.length >= Team.minPlayers && ids.length <= Team.maxPlayers;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => onNameChanged(),
              style: text.titleSmall,
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Side name',
                suffixIcon: Icon(Icons.edit, size: 16),
                border: UnderlineInputBorder(),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${ids.length} player${ids.length == 1 ? '' : 's'}'
              '${ok ? '' : ' (need ${Team.minPlayers}–${Team.maxPlayers})'}',
              style: text.bodySmall?.copyWith(
                color: ok ? scheme.primary : scheme.error,
              ),
            ),
            const SizedBox(height: 6),
            if (ids.isEmpty)
              Text(
                'Nobody yet',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final id in ids)
                    InputChip(
                      key: ValueKey('side-chip-$id-${moveIcon.codePoint}'),
                      avatar: id == common
                          ? const CommonBadge(size: 13, compact: true)
                          : null,
                      label: Text(nameOf(id), overflow: TextOverflow.ellipsis),
                      deleteIcon: Icon(moveIcon, size: 16),
                      deleteButtonTooltipMessage: id == common
                          ? 'Plays for both sides'
                          : 'Move to the other side',
                      onDeleted: () => onMove(id),
                      onPressed: () => onMove(id),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
