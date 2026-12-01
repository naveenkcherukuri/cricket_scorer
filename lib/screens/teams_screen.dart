import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/player.dart';
import '../models/team.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../services/app_state.dart';
import 'players_screen.dart';

class TeamsScreen extends StatelessWidget {
  const TeamsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Teams')),
      floatingActionButton: state.readOnly
          ? null
          : FloatingActionButton.extended(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const EditTeamScreen()),
              ),
              icon: const Icon(Icons.group_add),
              label: const Text('New team'),
            ),
      body: state.teams.isEmpty
          ? const EmptyState(
              title: 'No teams yet',
              message:
                  'Save teams you play often (${Team.minPlayers}–${Team.maxPlayers} players each). '
                  'For a one-off game, use Quick sides when you start a match instead.',
            )
          : ListView.builder(
              // Clear the FAB and the system navigation bar.
              padding: EdgeInsets.fromLTRB(
                16,
                10,
                16,
                88 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: state.teams.length,
              itemBuilder: (context, i) {
                final t = state.teams[i];
                final names = t.playerIds.map(state.playerName).toList();
                return Entrance(
                  index: i,
                  child: _TeamCard(
                    name: t.name,
                    names: names,
                    onTap: state.readOnly
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EditTeamScreen(team: t),
                            ),
                          ),
                    trailing: state.readOnly
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: 'Delete team',
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: Text('Delete ${t.name}?'),
                                  content: const Text(
                                    'Players stay registered and saved matches are kept.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Theme.of(ctx)
                                            .colorScheme
                                            .error,
                                        foregroundColor: Theme.of(ctx)
                                            .colorScheme
                                            .onError,
                                      ),
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok == true) state.deleteTeam(t);
                            },
                          ),
                  ),
                );
              },
            ),
    );
  }
}

/// A saved team: name, player count and the first few players' badges.
class _TeamCard extends StatelessWidget {
  final String name;
  final List<String> names;
  final VoidCallback? onTap;
  final Widget? trailing;
  const _TeamCard({
    required this.name,
    required this.names,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final shown = names.take(5).toList();
    return Semantics(
      button: onTap != null,
      label: '$name, ${names.length} players',
      child: Pressable(
        onTap: onTap,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              style: text.titleLarge,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatChip('PLAYERS', '${names.length}'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // Overlapping badges of the first few players.
                      SizedBox(
                        height: 32,
                        child: Stack(
                          children: [
                            for (final (i, n) in shown.indexed)
                              Positioned(
                                left: i * 24.0,
                                child: PlayerBadge(n, size: 32),
                              ),
                            if (names.length > shown.length)
                              Positioned(
                                left: shown.length * 24.0 + 6,
                                top: 7,
                                child: Text(
                                  '+${names.length - shown.length}',
                                  style: text.labelLarge,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        names.join(', '),
                        style: text.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class EditTeamScreen extends StatefulWidget {
  final Team? team;
  const EditTeamScreen({super.key, this.team});

  @override
  State<EditTeamScreen> createState() => _EditTeamScreenState();
}

class _EditTeamScreenState extends State<EditTeamScreen> {
  late final TextEditingController _name;
  late final List<String> _selected;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.team?.name ?? '');
    _selected = List.of(widget.team?.playerIds ?? const []);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _name.text.trim() != (widget.team?.name ?? '') ||
      _selected.join(',') != (widget.team?.playerIds ?? const []).join(',');

  void _save(AppState state) {
    final err = state.saveTeam(
      existing: widget.team,
      name: _name.text,
      playerIds: _selected,
    );
    if (err != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(err)));
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your changes to this team have not been saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  void _toggle(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else if (_selected.length >= Team.maxPlayers) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Maximum ${Team.maxPlayers} players')),
          );
      } else {
        _selected.add(id);
      }
    });
  }

  Future<void> _newPlayer() async {
    final id = await showAddPlayerDialog(context);
    if (id == null || !mounted) return;
    if (_selected.length < Team.maxPlayers) {
      setState(() => _selected.add(id));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Player added to the registry, but the team already has ${Team.maxPlayers} players',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final players = state.players
        .where((p) => p.name.toLowerCase().contains(_filter.toLowerCase()))
        .toList();
    final count = _selected.length;
    final countOk = count >= Team.minPlayers && count <= Team.maxPlayers;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.team == null ? 'New team' : 'Edit team'),
        ),
        body: Column(
          children: [
            // Search + new player.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search players',
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _filter = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _newPlayer,
                    icon: const Icon(Icons.person_add),
                    label: const Text('New'),
                  ),
                ],
              ),
            ),
            // The squad so far: tap a name to take them out.
            _SquadStrip(
              ids: _selected,
              nameOf: state.playerName,
              countOk: countOk,
              onRemove: _toggle,
            ),
            Expanded(
              child: state.players.isEmpty
                  ? EmptyState(
                      title: 'No players yet',
                      message:
                          'Add your first player to start building the team.',
                      action: FilledButton.icon(
                        onPressed: _newPlayer,
                        icon: const Icon(Icons.person_add),
                        label: const Text('New player'),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      itemCount: players.length,
                      itemBuilder: (context, i) {
                        final p = players[i];
                        final checked = _selected.contains(p.id);
                        return Entrance(
                          index: i,
                          child: _SelectablePlayerCard(
                            key: ValueKey(p.id),
                            name: p.name,
                            stats: p.stats,
                            selected: checked,
                            onTap: () => _toggle(p.id),
                          ),
                        );
                      },
                    ),
            ),
            // Name and Save within thumb reach; above the keyboard while
            // typing (the body shrinks) and clear of the navigation bar.
            Material(
              color: scheme.surfaceContainerLow,
              child: Container(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: Palette.gold.withValues(alpha: .4)),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.done,
                          maxLength: 40,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _save(state),
                          decoration: const InputDecoration(
                            labelText: 'Team name',
                            prefixIcon: Icon(Icons.shield_outlined),
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 52),
                          ),
                          onPressed: () => _save(state),
                          icon: const Icon(Icons.check),
                          label: Text(
                            countOk
                                ? 'Save team · $count players'
                                : 'Save team',
                          ),
                        ),
                        if (!countOk)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'Pick ${Team.minPlayers}–${Team.maxPlayers} players ($count so far)',
                              style: text.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The chosen players as removable chips, with the count against the limit.
class _SquadStrip extends StatelessWidget {
  final List<String> ids;
  final String Function(String) nameOf;
  final bool countOk;
  final ValueChanged<String> onRemove;
  const _SquadStrip({
    required this.ids,
    required this.nameOf,
    required this.countOk,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SlashMark(height: 13),
              const SizedBox(width: 8),
              Text('Squad', style: text.titleMedium),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${ids.length} selected (need ${Team.minPlayers}–${Team.maxPlayers})',
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelMedium?.copyWith(
                    color: countOk ? Palette.gold : scheme.error,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: ids.length / Team.maxPlayers,
              minHeight: 4,
              color: countOk ? Palette.gold : scheme.error,
            ),
          ),
          if (ids.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.zero,
                itemCount: ids.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) => InputChip(
                  label: Text(nameOf(ids[i])),
                  onDeleted: () => onRemove(ids[i]),
                  deleteButtonTooltipMessage: 'Remove from team',
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A player you can tap to put in or take out of the team.
class _SelectablePlayerCard extends StatelessWidget {
  final String name;
  final PlayerStats stats;
  final bool selected;
  final VoidCallback onTap;
  const _SelectablePlayerCard({
    super.key,
    required this.name,
    required this.stats,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Semantics(
      button: true,
      checked: selected,
      label: name,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: ShapeDecoration(
            shape: chamfer(
              12,
              BorderSide(
                color: selected
                    ? Palette.gold
                    : (dark
                          ? const Color(0xFF2C292B)
                          : const Color(0xFFE6DEDA)),
                width: selected ? 1.5 : 1,
              ),
            ),
            color: selected
                ? (dark ? const Color(0xFF2A2312) : const Color(0xFFFFF6DC))
                : (dark ? const Color(0xF0151518) : Colors.white),
          ),
          child: Row(
            children: [
              PlayerBadge(name, size: 42, highlight: selected),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: text.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        StatChip('M', '${stats.matches}'),
                        StatChip('RUNS', '${stats.runs}'),
                        StatChip('WKTS', '${stats.wickets}'),
                      ],
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: a, child: c),
                child: Icon(
                  selected ? Icons.check_circle : Icons.add_circle_outline,
                  key: ValueKey(selected),
                  color: selected ? Palette.gold : scheme.onSurfaceVariant,
                  size: 28,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
