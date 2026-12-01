import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../cloud/app_check_admin.dart';
import '../cloud/cloud_service.dart';
import '../services/app_state.dart';
import '../services/device_code.dart';
import '../ui/kit.dart';

/// Sign in with Google, pick a club (or this phone's own data), create or
/// join a club, share its invite code and manage members.
class ClubScreen extends StatelessWidget {
  const ClubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cloud = context.watch<CloudService>();
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.paddingOf(context).bottom;

    final Widget body;
    if (!cloud.enabled) {
      body = const _Message(
        icon: Icons.cloud_off,
        title: 'Clubs are not available in this build',
        text: 'Scoring on this phone works as usual.',
      );
    } else if (!cloud.signedIn) {
      body = ListView(
        padding: EdgeInsets.fromLTRB(24, 32, 24, 24 + bottom),
        children: [
          Icon(Icons.groups_2_outlined, size: 72, color: scheme.primary),
          const SizedBox(height: 16),
          Text(
            'Score together as a club',
            style: text.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          const Text(
            'Sign in to share players, teams and matches with your club. '
            'Members can follow matches live from their own phones, and '
            'anyone you make a scorer can score.\n\n'
            'Without signing in, everything stays on this phone as before.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: cloud.busy ? null : cloud.signIn,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            icon: cloud.busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.login),
            label: const Text('Sign in with Google'),
          ),
          _ErrorText(cloud: cloud),
        ],
      );
    } else {
      body = _SignedIn(cloud: cloud);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Club')),
      body: body,
    );
  }
}

class _SignedIn extends StatelessWidget {
  final CloudService cloud;
  const _SignedIn({required this.cloud});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final u = cloud.user!;
    final active = cloud.activeClub;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundImage: u.photoURL == null
                  ? null
                  : NetworkImage(u.photoURL!),
              child: u.photoURL == null
                  ? Text(_initial(u.displayName, u.email))
                  : null,
            ),
            title: Text(u.displayName ?? 'Signed in'),
            subtitle: Text(u.email ?? ''),
            trailing: TextButton(
              onPressed: cloud.busy ? null : () => _confirmSignOut(context),
              child: const Text('Sign out'),
            ),
          ),
        ),
        _ErrorText(cloud: cloud),
        if (cloud.info != null)
          Card(
            color: scheme.tertiaryContainer,
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(cloud.info!),
              trailing: IconButton(
                tooltip: 'Dismiss',
                icon: const Icon(Icons.close),
                onPressed: cloud.clearInfo,
              ),
            ),
          ),
        const SizedBox(height: 12),
        Text('Show data from', style: text.titleSmall),
        const SizedBox(height: 4),
        Card(
          child: RadioGroup<String?>(
            groupValue: active?.id,
            onChanged: cloud.busy ? (_) {} : (id) => cloud.openClub(id),
            child: Column(
              children: [
                const RadioListTile<String?>(
                  value: null,
                  title: Text('This phone only'),
                  subtitle: Text('Your own players and matches, not shared'),
                ),
                for (final c in cloud.clubs)
                  RadioListTile<String?>(
                    value: c.id,
                    title: Text(c.name),
                    subtitle: c.id == active?.id && cloud.myRole != null
                        ? Text('You are ${cloud.myRole!.label.toLowerCase()}')
                        : null,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: cloud.busy ? null : () => _createClub(context),
              icon: const Icon(Icons.add),
              label: const Text('Create a club'),
            ),
            OutlinedButton.icon(
              onPressed: cloud.busy ? null : () => _joinClub(context),
              icon: const Icon(Icons.vpn_key_outlined),
              label: const Text('Join with a code'),
            ),
          ],
        ),
        if (cloud.pendingClubs.isNotEmpty) ...[
          const SectionHeader('Waiting for approval'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (final c in cloud.pendingClubs)
                  ListTile(
                    leading: const Icon(Icons.hourglass_top),
                    title: Text(c.name),
                    subtitle: const Text(
                      'You\'ll join automatically when the owner approves',
                    ),
                    trailing: TextButton(
                      onPressed: cloud.busy
                          ? null
                          : () => cloud.cancelRequest(c.id),
                      child: const Text('Cancel'),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (active != null) ...[
          const SizedBox(height: 24),
          Text(active.name, style: text.titleLarge),
          const SizedBox(height: 8),
          if (cloud.inviteCode != null)
            Card(
              color: scheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Invite code', style: text.labelMedium),
                          SelectableText(
                            cloud.inviteCode!,
                            style: text.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              letterSpacing: 3,
                            ),
                          ),
                          Text(
                            'People with the code ask to join; the owner '
                            'approves them',
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy code',
                      icon: const Icon(Icons.copy),
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: cloud.inviteCode!),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Code copied')),
                        );
                      },
                    ),
                    IconButton(
                      tooltip: 'Share invite',
                      icon: const Icon(Icons.share),
                      onPressed: () => SharePlus.instance.share(
                        ShareParams(
                          text:
                              'Join ${active.name} on Cricket Scorer: open Club, '
                              'tap "Join with a code" and enter ${cloud.inviteCode}',
                        ),
                      ),
                    ),
                    if (cloud.isOwner)
                      PopupMenuButton<String>(
                        tooltip: 'More',
                        onSelected: (_) => _newCode(context),
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'new',
                            child: Text('Make a new code'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          if (cloud.isOwner && cloud.joinRequests.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Asking to join (${cloud.joinRequests.length})',
              style: text.titleSmall,
            ),
            Card(
              color: scheme.secondaryContainer,
              child: Column(
                children: [
                  for (final r in cloud.joinRequests)
                    ListTile(
                      key: ValueKey('request-${r.uid}'),
                      leading: CircleAvatar(
                        child: Text(_initial(r.name, r.email)),
                      ),
                      title: Text(r.label, overflow: TextOverflow.ellipsis),
                      subtitle: r.name.isNotEmpty && r.email.isNotEmpty
                          ? Text(r.email, overflow: TextOverflow.ellipsis)
                          : null,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Decline',
                            icon: const Icon(Icons.close),
                            onPressed: cloud.busy
                                ? null
                                : () => cloud.declineRequest(r),
                          ),
                          IconButton.filled(
                            tooltip: 'Approve',
                            icon: const Icon(Icons.check),
                            onPressed: cloud.busy
                                ? null
                                : () => cloud.approveRequest(r),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text('Members (${cloud.members.length})', style: text.titleSmall),
          Card(
            child: Column(
              children: [
                for (final m in cloud.members)
                  ListTile(
                    leading: CircleAvatar(
                      child: Text(_initial(m.name, m.email)),
                    ),
                    title: Text(
                      m.uid == u.uid
                          ? '${m.name.isEmpty ? m.email : m.name} (you)'
                          : (m.name.isEmpty ? m.email : m.name),
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(m.role.label),
                    trailing: cloud.isOwner && m.uid != u.uid
                        ? PopupMenuButton<String>(
                            tooltip: 'Change role',
                            onSelected: (v) => v == 'remove'
                                ? _remove(context, m)
                                : cloud.setRole(
                                    m.uid,
                                    v == 'scorer'
                                        ? ClubRole.scorer
                                        : ClubRole.viewer,
                                  ),
                            itemBuilder: (_) => [
                              if (m.role != ClubRole.scorer)
                                const PopupMenuItem(
                                  value: 'scorer',
                                  child: Text('Make scorer'),
                                ),
                              if (m.role != ClubRole.viewer)
                                const PopupMenuItem(
                                  value: 'viewer',
                                  child: Text('Make viewer'),
                                ),
                              const PopupMenuItem(
                                value: 'remove',
                                child: Text('Remove from club'),
                              ),
                            ],
                          )
                        : null,
                  ),
              ],
            ),
          ),
          if (cloud.myRole?.canScore ?? false) ...[
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.drive_file_move_outline),
                title: Text("Copy this phone's data into ${active.name}"),
                subtitle: const Text(
                  'Your own players, teams and matches. Nothing is '
                  'duplicated; your phone data stays as it is.',
                ),
                trailing: const Icon(Icons.chevron_right),
                enabled: !cloud.busy,
                onTap: () => _copyLocal(context),
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              'Scorers can add players and teams and score matches. Viewers '
              'follow matches and see stats.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          if (!cloud.isOwner)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: cloud.busy ? null : () => _leave(context),
                icon: Icon(Icons.logout, color: scheme.error),
                label: Text(
                  'Leave ${active.name}',
                  style: TextStyle(color: scheme.error),
                ),
              ),
            ),
          if (cloud.isOwner) ...[
            const SectionHeader('Owner'),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.swap_horiz),
                    title: const Text('Transfer ownership'),
                    subtitle: const Text(
                      'Hand the club to another member. You stay as a scorer.',
                    ),
                    enabled:
                        !cloud.busy && cloud.members.any((m) => m.uid != u.uid),
                    onTap: () => _transfer(context),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(Icons.delete_forever, color: scheme.error),
                    title: Text(
                      'Delete club',
                      style: TextStyle(color: scheme.error),
                    ),
                    subtitle: const Text(
                      'Removes its players, teams and matches for everyone',
                    ),
                    enabled: !cloud.busy,
                    onTap: () => _delete(context),
                  ),
                ],
              ),
            ),
          ],
        ],
        if (cloud.isAppAdmin) _AppAccess(cloud: cloud),
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Text(
            cloud.isAppAdmin
                ? 'New phones: approve each one under Approved phones above, '
                      'with the code from its Settings › This phone.'
                : 'Club not loading on a new phone? Send its verification '
                      'code (Settings › This phone) to the app admin.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  Future<void> _createClub(BuildContext context) =>
      createClubFlow(context, cloud);

  Future<void> _joinClub(BuildContext context) => joinClubFlow(context, cloud);

  Future<void> _newCode(BuildContext context) async {
    final ok = await _confirm(
      context,
      'Make a new invite code?',
      'The current code stops working. Existing members stay in the club.',
      'New code',
    );
    if (ok) await cloud.newInviteCode();
  }

  Future<void> _remove(BuildContext context, ClubMember m) async {
    final ok = await _confirm(
      context,
      'Remove ${m.name.isEmpty ? m.email : m.name}?',
      'They lose access to the club. They can rejoin with the invite code.',
      'Remove',
    );
    if (ok) cloud.removeMember(m.uid);
  }

  Future<void> _leave(BuildContext context) async {
    final ok = await _confirm(
      context,
      'Leave ${cloud.activeClub!.name}?',
      'You will need the invite code to join again.',
      'Leave',
    );
    if (ok) await cloud.leaveClub();
  }

  Future<void> _copyLocal(BuildContext context) async {
    final state = context.read<AppState>();
    final local = await state.localBackup();
    final players = (local['players'] as List).length;
    final teams = (local['teams'] as List).length;
    final matches = (local['history'] as List).length;
    if (!context.mounted) return;
    if (players + teams + matches == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('There is nothing saved on this phone to copy'),
        ),
      );
      return;
    }
    String n(int c, String w) => '$c $w${c == 1 ? '' : 's'}';
    final club = cloud.activeClub!.name;
    final ok = await _confirm(
      context,
      'Copy into $club?',
      'This phone has ${n(players, 'player')}, ${n(teams, 'team')} and '
          '${matches == 1 ? '1 saved match' : '$matches saved matches'}. '
          'They will be added to $club for every member: players and teams '
          'with the same name are merged, and matches already in the club '
          'are skipped. Stats are recalculated.',
      'Copy',
    );
    if (!ok) return;
    final summary = await cloud.copyLocalIntoClub();
    if (summary != null && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$club: $summary')));
    }
  }

  Future<void> _transfer(BuildContext context) async {
    final me = cloud.user!.uid;
    final choices = cloud.members.where((m) => m.uid != me).toList();
    final to = await showDialog<ClubMember>(
      context: context,
      builder: (_) => _TransferDialog(members: choices),
    );
    if (to == null || !context.mounted) return;
    final who = to.name.isEmpty ? to.email : to.name;
    final ok = await _confirm(
      context,
      'Make $who the owner?',
      '$who will be able to manage members, invite codes and the club. '
          'You stay in the club as a scorer and can\'t undo this yourself.',
      'Transfer',
    );
    if (ok) await cloud.transferOwnership(to.uid);
  }

  Future<void> _delete(BuildContext context) async {
    final name = cloud.activeClub!.name;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteClubDialog(clubName: name),
    );
    if (ok != true) return;
    await cloud.deleteClub();
    if (context.mounted && cloud.error == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$name was deleted')));
    }
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final ok = await _confirm(
      context,
      'Sign out?',
      'The app goes back to this phone\'s own data. Club data stays in the club.',
      'Sign out',
    );
    if (ok) await cloud.signOut();
  }
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String body,
  String action,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}

class _CreateClubDialog extends StatefulWidget {
  final bool offerCopy;
  const _CreateClubDialog({required this.offerCopy});

  @override
  State<_CreateClubDialog> createState() => _CreateClubDialogState();
}

class _CreateClubDialogState extends State<_CreateClubDialog> {
  final _name = TextEditingController();
  late bool _copy = widget.offerCopy;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final n = _name.text.trim();
    if (n.isEmpty) return;
    Navigator.pop(context, (n, _copy));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create a club'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Club name',
              hintText: 'e.g. Sunday XI',
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          if (widget.offerCopy)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _copy,
              onChanged: (v) => setState(() => _copy = v ?? false),
              title: const Text('Start with this phone\'s data'),
              subtitle: const Text(
                'Copies your players, teams and matches into the club. '
                'They also stay on this phone.',
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _submit,
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class _JoinDialog extends StatefulWidget {
  const _JoinDialog();

  @override
  State<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends State<_JoinDialog> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  // Older clubs have six-character codes, newer ones eight.
  bool get _valid => const [6, 8].contains(_code.text.trim().length);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Join a club'),
      content: TextField(
        controller: _code,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        textAlign: TextAlign.center,
        maxLength: CloudService.codeLength,
        style: const TextStyle(fontSize: 24, letterSpacing: 3),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
        ],
        decoration: const InputDecoration(
          labelText: 'Invite code',
          helperText: 'Ask the club owner for the club\'s code',
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) {
          if (_valid) Navigator.pop(context, _code.text.trim());
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _valid
              ? () => Navigator.pop(context, _code.text.trim())
              : null,
          child: const Text('Join'),
        ),
      ],
    );
  }
}

class _ErrorText extends StatelessWidget {
  final CloudService cloud;
  const _ErrorText({required this.cloud});

  @override
  Widget build(BuildContext context) {
    final e = cloud.error;
    if (e == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer,
      child: ListTile(
        leading: Icon(Icons.error_outline, color: scheme.onErrorContainer),
        title: Text(e, style: TextStyle(color: scheme.onErrorContainer)),
        trailing: IconButton(
          tooltip: 'Dismiss',
          icon: const Icon(Icons.close),
          onPressed: cloud.clearError,
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  const _Message({required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(text, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

/// First letter of a name, falling back to the email, or "?".
String _initial(String? name, String? email) {
  final n = (name ?? '').trim().isNotEmpty
      ? name!.trim()
      : (email ?? '').trim();
  return n.isEmpty ? '?' : n.characters.first.toUpperCase();
}

/// Asks for a club name (and whether to bring this phone's data) and
/// creates the club. Returns whether a club was created.
Future<bool> createClubFlow(BuildContext context, CloudService cloud) async {
  if (!cloud.canCreateClubs) {
    final email = cloud.user?.email ?? '';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ask to create clubs'),
        content: Text(
          'To keep the app from being misused, only approved Google accounts '
          'can create clubs. Send your email to the app admin and ask them to '
          'approve it:\n\n$email\n\nYou can join an existing club with its '
          'code right away.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: email));
              Navigator.pop(ctx);
            },
            child: const Text('Copy email'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return false;
  }
  final state = context.read<AppState>();
  final hasLocal =
      !state.inCloud && (state.players.isNotEmpty || state.history.isNotEmpty);
  final result = await showDialog<(String, bool)>(
    context: context,
    builder: (_) => _CreateClubDialog(offerCopy: hasLocal),
  );
  if (result == null) return false;
  await cloud.createClub(result.$1, bringLocal: result.$2);
  return cloud.activeClub != null && cloud.error == null;
}

/// Asks for an invite code and asks to join that club (or opens it if
/// already a member). Returns whether that worked.
Future<bool> joinClubFlow(BuildContext context, CloudService cloud) async {
  final code = await showDialog<String>(
    context: context,
    builder: (_) => const _JoinDialog(),
  );
  if (code == null) return false;
  await cloud.joinClub(code);
  // Joined, or asked to join (the app joins by itself once approved).
  return cloud.error == null;
}

/// Pick the member who becomes the new owner.
class _TransferDialog extends StatefulWidget {
  final List<ClubMember> members;
  const _TransferDialog({required this.members});

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  ClubMember? _to;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Transfer ownership'),
      content: SizedBox(
        width: double.maxFinite,
        child: RadioGroup<ClubMember>(
          groupValue: _to,
          onChanged: (m) => setState(() => _to = m),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final m in widget.members)
                RadioListTile<ClubMember>(
                  value: m,
                  title: Text(m.name.isEmpty ? m.email : m.name),
                  subtitle: Text(m.role.label),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _to == null ? null : () => Navigator.pop(context, _to),
          child: const Text('Next'),
        ),
      ],
    );
  }
}

/// Deleting is permanent for everyone: type the club's name to confirm.
class _DeleteClubDialog extends StatefulWidget {
  final String clubName;
  const _DeleteClubDialog({required this.clubName});

  @override
  State<_DeleteClubDialog> createState() => _DeleteClubDialogState();
}

class _DeleteClubDialogState extends State<_DeleteClubDialog> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  bool get _matches =>
      _typed.text.trim().toLowerCase() == widget.clubName.trim().toLowerCase();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text('Delete ${widget.clubName}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This permanently deletes the club\'s players, teams, matches and '
            'stats for every member. It can\'t be undone. Export a backup '
            'first if you want to keep them.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _typed,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Type ${widget.clubName} to confirm',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _matches ? () => Navigator.pop(context, true) : null,
          child: const Text('Delete club'),
        ),
      ],
    );
  }
}

/// Admin only: which accounts may create clubs.
class _AppAccess extends StatefulWidget {
  final CloudService cloud;
  const _AppAccess({required this.cloud});

  @override
  State<_AppAccess> createState() => _AppAccessState();
}

class _AppAccessState extends State<_AppAccess> {
  final _email = TextEditingController();
  final _phoneName = TextEditingController();
  final _phoneCode = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _phoneName.dispose();
    _phoneCode.dispose();
    super.dispose();
  }

  Future<void> _approvePhone() async {
    final cloud = widget.cloud;
    await cloud.approvePhone(_phoneName.text, _phoneCode.text);
    if (mounted && cloud.error == null) {
      _phoneName.clear();
      _phoneCode.clear();
    }
  }

  Future<void> _paste() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    // Shared messages say "...code for my phone: XXXXXXXX-..."; take the code.
    final m = RegExp(
      r'[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}',
    ).firstMatch(t);
    if (!mounted) return;
    setState(() => _phoneCode.text = (m?.group(0) ?? t.trim()).toUpperCase());
  }

  Future<void> _remove(ApprovedPhone p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${p.label}?'),
        content: const Text(
          'That phone stops working with clubs until it is approved again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) await widget.cloud.removePhone(p);
  }

  Future<void> _add() async {
    final e = _email.text.trim();
    if (e.isEmpty) return;
    await widget.cloud.approveEmail(e);
    if (mounted && widget.cloud.error == null) _email.clear();
  }

  @override
  Widget build(BuildContext context) {
    final cloud = widget.cloud;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('App access'),
        Text(
          'Only these Google accounts (and you) can create clubs. Anyone can '
          'still ask to join a club with its code.',
          style: text.bodySmall,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('approve-email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Google account email',
                  isDense: true,
                ),
                onSubmitted: (_) => _add(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: cloud.busy ? null : _add,
              child: const Text('Approve'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              if (cloud.approvedEmails.isEmpty)
                const ListTile(title: Text('Nobody else yet')),
              for (final e in cloud.approvedEmails)
                ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: Text(e, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: cloud.busy ? null : () => cloud.revokeEmail(e),
                  ),
                ),
            ],
          ),
        ),
        const SectionHeader('Approved phones'),
        Text(
          'Clubs only work on approved phones. Ask the person to send the '
          'code from Settings › This phone, paste it here and approve. The '
          'first time, Google asks you to let the app manage your Firebase '
          'project (it may say the app isn\'t verified; choose Continue).',
          style: text.bodySmall,
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('phone-name'),
          controller: _phoneName,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Whose phone',
            hintText: 'e.g. Ravi\'s phone',
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('phone-code'),
          controller: _phoneCode,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Verification code',
            isDense: true,
            suffixIcon: IconButton(
              tooltip: 'Paste',
              icon: const Icon(Icons.content_paste),
              onPressed: _paste,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (DeviceCode.value != null)
              TextButton.icon(
                onPressed: () => setState(() {
                  _phoneCode.text = DeviceCode.value!;
                  if (_phoneName.text.trim().isEmpty) {
                    _phoneName.text = 'My phone';
                  }
                }),
                icon: const Icon(Icons.smartphone),
                label: const Text('This phone'),
              ),
            const Spacer(),
            FilledButton(
              key: const Key('approve-phone'),
              onPressed: cloud.busy || !AppCheckAdmin.validCode(_phoneCode.text)
                  ? null
                  : _approvePhone,
              child: const Text('Approve phone'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: cloud.approvedPhones == null
              ? ListTile(
                  leading: const Icon(Icons.phonelink_lock),
                  title: const Text('See approved phones'),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: !cloud.busy,
                  onTap: cloud.loadApprovedPhones,
                )
              : Column(
                  children: [
                    if (cloud.approvedPhones!.isEmpty)
                      const ListTile(title: Text('No phones approved yet')),
                    for (final p in cloud.approvedPhones!)
                      ListTile(
                        leading: const Icon(Icons.smartphone),
                        title: Text(p.label, overflow: TextOverflow.ellipsis),
                        trailing: IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: cloud.busy ? null : () => _remove(p),
                        ),
                      ),
                    TextButton.icon(
                      onPressed: cloud.busy ? null : cloud.loadApprovedPhones,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Refresh'),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
