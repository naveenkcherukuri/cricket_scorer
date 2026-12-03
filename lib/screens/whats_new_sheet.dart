import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../services/awards.dart' show fullDate;
import '../services/release_notes.dart';
import '../theme.dart';
import '../ui/kit.dart';

/// "What's new": [notes] (newest first), or every release when null.
/// [updated] heads the sheet with "Updated to …" after an update.
Future<void> showWhatsNewSheet(
  BuildContext context, {
  List<ReleaseNote>? notes,
  bool updated = false,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => _WhatsNewSheet(notes: notes, updated: updated),
);

class _WhatsNewSheet extends StatelessWidget {
  final List<ReleaseNote>? notes;
  final bool updated;
  const _WhatsNewSheet({this.notes, required this.updated});

  @override
  Widget build(BuildContext context) {
    final given = notes;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .7,
      minChildSize: .4,
      maxChildSize: .95,
      builder: (context, scroll) => FutureBuilder<List<ReleaseNote>>(
        future: given == null ? ReleaseNotes.all() : Future.value(given),
        builder: (context, snap) {
          final list = snap.data ?? const <ReleaseNote>[];
          return ListView(
            controller: scroll,
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              16 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              SectionHeader(
                updated && list.isNotEmpty
                    ? 'Updated to ${list.first.version}'
                    : "What's new",
                padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
              ),
              if (snap.connectionState != ConnectionState.done)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No release notes yet.'),
                ),
              for (final (i, n) in list.indexed)
                _Release(note: n, latest: i == 0),
              if (updated)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Got it'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Release extends StatelessWidget {
  final ReleaseNote note;
  final bool latest;
  const _Release({required this.note, required this.latest});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: latest
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Palette.gold, width: 1.5),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    'Version ${note.version}',
                    style: text.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (latest) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: ShapeDecoration(
                      shape: chamfer(4),
                      color: Palette.gold,
                    ),
                    child: Text(
                      'LATEST',
                      style: text.labelSmall?.copyWith(color: Colors.black),
                    ),
                  ),
                ],
              ],
            ),
            Text(
              fullDate(note.date),
              style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            for (final item in note.items)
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
                    Expanded(child: Text(item, style: text.bodyMedium)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shows "What's new" once after the app is updated, over [child] (the
/// home screen), as soon as the phone's data has loaded.
class WhatsNewGate extends StatefulWidget {
  final Widget child;
  const WhatsNewGate({super.key, required this.child});

  @override
  State<WhatsNewGate> createState() => _WhatsNewGateState();
}

class _WhatsNewGateState extends State<WhatsNewGate> {
  bool _checked = false;

  Future<void> _check(AppState state) async {
    final notes = await ReleaseNotes.unseen(
      hasData: state.players.isNotEmpty || state.history.isNotEmpty,
    );
    if (notes.isEmpty || !mounted) return;
    await showWhatsNewSheet(context, notes: notes, updated: true);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (state.loaded && !_checked) {
      _checked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _check(state));
    }
    return widget.child;
  }
}
