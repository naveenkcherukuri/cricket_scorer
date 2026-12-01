import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/player.dart';
import '../models/team.dart';
import '../services/app_state.dart';
import 'stats_screen.dart';
import '../ui/kit.dart';

class PlayersScreen extends StatefulWidget {
  const PlayersScreen({super.key});

  @override
  State<PlayersScreen> createState() => _PlayersScreenState();
}

class _PlayersScreenState extends State<PlayersScreen> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final players = state.players
        .where((p) => p.name.toLowerCase().contains(_filter.toLowerCase()))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Players')),
      floatingActionButton: state.readOnly
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showAddPlayerDialog(context),
              icon: const Icon(Icons.person_add),
              label: const Text('Add player'),
            ),
      body: state.players.isEmpty
          ? const EmptyState(
              title: 'No players yet',
              message: 'Add players once and reuse them in any team.',
            )
          : Column(
              children: [
                // Stays visible while a search is active, so a filter can
                // always be cleared.
                if (state.players.length > 5 || _filter.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search players',
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _filter = v),
                    ),
                  ),
                Expanded(
                  child: players.isEmpty
                      ? const Center(child: Text('No players match'))
                      : ListView.builder(
                          // Clear the FAB and the system navigation bar.
                          padding: EdgeInsets.fromLTRB(
                            16,
                            8,
                            16,
                            88 + MediaQuery.paddingOf(context).bottom,
                          ),
                          itemCount: players.length,
                          itemBuilder: (context, i) => Entrance(
                            index: i,
                            child: _tile(context, state, players[i]),
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _tile(BuildContext context, AppState state, Player p) {
    final text = Theme.of(context).textTheme;
    final st = p.stats;
    void open() => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PlayerDetailScreen(player: p)),
    );
    return Semantics(
      button: true,
      label:
          '${p.name}, ${st.matches} matches, ${st.runs} runs, ${st.wickets} wickets',
      child: Pressable(
        onTap: open,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                PlayerBadge(p.name, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        style: text.titleSmall?.copyWith(fontSize: 16),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          StatChip('M', '${st.matches}'),
                          StatChip('RUNS', '${st.runs}'),
                          StatChip('WKTS', '${st.wickets}'),
                          if (st.highest > 0) StatChip('HS', '${st.highest}'),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!state.readOnly)
                  PopupMenuButton<String>(
                    tooltip: 'Player options',
                    onSelected: (v) {
                      if (v == 'rename') _rename(context, state, p);
                      if (v == 'delete') _delete(context, state, p);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'rename', child: Text('Rename')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  )
                else
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Icon(Icons.chevron_right),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _rename(BuildContext context, AppState state, Player p) async {
    await _nameDialog(
      context,
      title: 'Rename player',
      initial: p.name,
      onSubmit: (n) => state.renamePlayer(p, n),
    );
  }

  Future<void> _delete(BuildContext context, AppState state, Player p) async {
    if (state.inCurrentMatch(p.id)) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${p.name} is playing'),
          content: const Text(
            'They are in the match in progress. Finish or abandon it before deleting them.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    final teams = state.teamsWithPlayer(p.id);
    final shrinking = teams
        .where((t) => t.playerIds.length - 1 < Team.minPlayers)
        .map((t) => t.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${p.name}?'),
        content: Text(
          [
            if (teams.isEmpty)
              'They are not in any saved team.'
            else
              'They will be removed from ${teams.map((t) => t.name).join(', ')}.',
            if (shrinking.isNotEmpty)
              '${shrinking.join(', ')} will then have fewer than ${Team.minPlayers} players and need someone added before the next match.',
            'Their career stats are removed. Saved scorecards keep their name.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) state.deletePlayer(p);
  }
}

/// Shows a dialog to register a new player. Returns the new player's id.
Future<String?> showAddPlayerDialog(BuildContext context) async {
  final state = context.read<AppState>();
  String? createdName;
  await _nameDialog(
    context,
    title: 'New player',
    onSubmit: (n) {
      final err = state.addPlayer(n);
      if (err == null) createdName = n.trim();
      return err;
    },
  );
  if (createdName == null) return null;
  return state.players
      .where((p) => p.name.toLowerCase() == createdName!.toLowerCase())
      .firstOrNull
      ?.id;
}

Future<void> _nameDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  required String? Function(String) onSubmit,
}) {
  return showDialog(
    context: context,
    builder: (_) =>
        _NameDialog(title: title, initial: initial, onSubmit: onSubmit),
  );
}

/// Owns its text controller so it is disposed with the dialog.
class _NameDialog extends StatefulWidget {
  final String title;
  final String initial;
  final String? Function(String) onSubmit;
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.onSubmit,
  });

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final err = widget.onSubmit(_controller.text);
    if (err == null) {
      Navigator.pop(context);
    } else {
      setState(() => _error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        maxLength: 30,
        decoration: InputDecoration(labelText: 'Name', errorText: _error),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
