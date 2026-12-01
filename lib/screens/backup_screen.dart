import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/app_state.dart';

/// Export players, teams and match history as a file, or merge one in.
class BackupScreen extends StatelessWidget {
  const BackupScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Backup')),
    body: ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      children: const [_BackupCard()],
    ),
  );
}

/// Export everything as a file to share, or merge a backup file in.
class _BackupCard extends StatefulWidget {
  const _BackupCard();

  @override
  State<_BackupCard> createState() => _BackupCardState();
}

class _BackupCardState extends State<_BackupCard> {
  bool _busy = false;
  String? _note;

  Future<void> _export(AppState state) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      final json = const JsonEncoder.withIndent('  ')
          .convert(state.exportJson());
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      final name = 'cricket_scorer_backup_$stamp.json';
      final file = XFile.fromData(
        Uint8List.fromList(utf8.encode(json)),
        name: name,
        mimeType: 'application/json',
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [file],
          fileNameOverrides: [name],
          subject: 'Cricket Scorer backup',
          text:
              '${state.players.length} players, ${state.teams.length} teams, ${state.history.length} matches',
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _note = 'Could not share: ${_friendly(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import(AppState state) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      final picked = await FilePicker.pickFile();
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(bytes));
      } catch (_) {
        throw const FormatException('That file is not a Cricket Scorer backup');
      }
      if (decoded is! Map) throw const FormatException('Not a backup file');
      final r = state.importBackup(Map<String, dynamic>.from(decoded));
      if (mounted) setState(() => _note = r.summary);
    } on FormatException catch (e) {
      if (mounted) setState(() => _note = e.message);
    } catch (e) {
      if (mounted) setState(() => _note = 'Could not import: ${_friendly(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.save_alt, color: scheme.primary),
                const SizedBox(width: 8),
                Text('Backup', style: text.titleMedium),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Export players, teams and match history as a file you can keep or send to another phone. '
              'Importing merges: players and teams are matched by name, matches by id, and career stats are recalculated. Nothing is deleted.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _export(state),
                  icon: const Icon(Icons.upload),
                  label: const Text('Export'),
                ),
                FilledButton.tonalIcon(
                  // Club viewers can't add to the club.
                  onPressed: _busy || state.readOnly
                      ? null
                      : () => _import(state),
                  icon: const Icon(Icons.download),
                  label: const Text('Import'),
                ),
              ],
            ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_note!, style: text.bodySmall),
              ),
            const SizedBox(height: 4),
            Text(
              '${state.players.length} players · ${state.teams.length} teams · ${state.history.length} matches on this phone',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// An error as a short sentence, without "Exception:" noise.
String _friendly(Object e) =>
    e.toString().replaceFirst(RegExp(r'^\w*(Exception|Error): ?'), '');
