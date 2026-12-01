import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/match.dart';
import '../ui/kit.dart';

/// What the next match should be, as chosen in [showRematchSheet].
typedef RematchChoice = ({int overs, String battingFirstId, int? target});

/// "Next match" sheet: overs (last match's preselected), who bats first
/// (the winner preselected, if there was one) and, for a chase, the target.
/// Returns null if dismissed.
Future<RematchChoice?> showRematchSheet(BuildContext context, CricketMatch m) =>
    showModalBottomSheet<RematchChoice>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => RematchSheet(match: m),
    );

class RematchSheet extends StatefulWidget {
  final CricketMatch match;
  const RematchSheet({super.key, required this.match});

  static const presets = [5, 6, 7, 8, 10];

  @override
  State<RematchSheet> createState() => _RematchSheetState();
}

class _RematchSheetState extends State<RematchSheet> {
  late int? _preset = RematchSheet.presets.contains(widget.match.overs)
      ? widget.match.overs
      : null;
  late final _other = TextEditingController(
    text: _preset == null ? '${widget.match.overs}' : '',
  );
  late final _target = TextEditingController(
    text: widget.match.chaseTarget?.toString() ?? '',
  );
  late String? _batFirst = widget.match.rematchBattingFirstId;

  bool get _chase => widget.match.type == MatchType.chaseTarget;
  int? get _overs => _preset ?? int.tryParse(_other.text.trim());

  @override
  void dispose() {
    _other.dispose();
    _target.dispose();
    super.dispose();
  }

  String? get _problem {
    final o = _overs;
    if (o == null || o < 1 || o > 50) return 'Overs must be between 1 and 50';
    if (_batFirst == null) {
      return _chase ? 'Choose who chases' : 'Choose who bats first';
    }
    if (_chase) {
      final t = int.tryParse(_target.text.trim());
      if (t == null || t < 1) return 'Enter a valid target';
      if (t > o * 36) return 'A target of $t is not reachable in $o overs';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.match;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final problem = _problem;
    final winner = m.rematchBattingFirstId;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 +
            MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            'Next match',
            padding: EdgeInsets.fromLTRB(2, 0, 2, 4),
          ),
          Text(
            '${m.teamName(m.teamAId)} vs ${m.teamName(m.teamBId)} · same squads',
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (m.commonPlayerId != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  const CommonBadge(size: 11),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${m.playerName(m.commonPlayerId!)} plays for both sides',
                      style: text.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          SectionHeader(_chase ? 'Overs' : 'Overs per side'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final o in RematchSheet.presets)
                ChoiceChip(
                  key: ValueKey('rematch-overs-$o'),
                  label: Text('$o'),
                  selected: _preset == o,
                  onSelected: (_) => setState(() {
                    _preset = o;
                    _other.clear();
                    FocusScope.of(context).unfocus();
                  }),
                ),
              SizedBox(
                width: 76,
                child: TextField(
                  key: const Key('rematch-custom-overs'),
                  controller: _other,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  textAlign: TextAlign.center,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  onTap: () => setState(() => _preset = null),
                  onChanged: (_) => setState(() => _preset = null),
                  decoration: InputDecoration(
                    hintText: 'Other',
                    isDense: true,
                    filled: _preset == null,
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
          SectionHeader(_chase ? 'Who chases' : 'Who bats first'),
          SegmentedButton<String>(
            emptySelectionAllowed: true,
            showSelectedIcon: false,
            segments: [
              for (final id in [m.teamAId, m.teamBId])
                ButtonSegment(
                  value: id,
                  label: Text(
                    m.teamName(id),
                    key: ValueKey('rematch-bat-$id'),
                    overflow: TextOverflow.ellipsis,
                  ),
                  icon: id == winner ? const Icon(Icons.emoji_events) : null,
                ),
            ],
            selected: {?_batFirst},
            onSelectionChanged: (s) =>
                setState(() => _batFirst = s.isEmpty ? _batFirst : s.first),
          ),
          if (winner != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${m.teamName(winner)} won, so they ${_chase ? 'chase' : 'bat first'} unless you change it.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          if (_chase) ...[
            const SectionHeader('Target'),
            TextField(
              key: const Key('rematch-target'),
              controller: _target,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Runs to chase'),
            ),
          ],
          const SizedBox(height: 20),
          if (problem != null && _overs != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                problem,
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(color: scheme.error),
              ),
            ),
          FilledButton.icon(
            key: const ValueKey('rematch-start'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            onPressed: problem != null
                ? null
                : () => Navigator.pop<RematchChoice>(context, (
                    overs: _overs!,
                    battingFirstId: _batFirst!,
                    target: _chase ? int.parse(_target.text.trim()) : null,
                  )),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Save & start next match'),
          ),
        ],
      ),
    );
  }
}
