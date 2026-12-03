import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/device_code.dart';
import '../services/scoring_prefs.dart';
import '../theme.dart';
import '../ui/feedback.dart';
import '../ui/kit.dart';
import 'whats_new_sheet.dart';

/// Appearance (dark "night match" / light "day match" / follow the phone)
/// and the about box.
Future<void> showSettingsSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => const _SettingsSheet(),
    );

class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet();

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeController>();
    // Fx is also a global (for sounds from anywhere); watched here so the
    // switches update.
    final fx = context.watch<Fx?>() ?? Fx.instance;
    final scoring = context.watch<ScoringPrefs?>() ?? ScoringPrefs.instance;
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            'Appearance',
            padding: EdgeInsets.only(bottom: 10),
          ),
          SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: ThemeMode.dark,
                icon: Icon(Icons.nightlight_round),
                label: Text('Night'),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                icon: Icon(Icons.wb_sunny_outlined),
                label: Text('Day'),
              ),
              ButtonSegment(
                value: ThemeMode.system,
                icon: Icon(Icons.phone_android),
                label: Text('Phone'),
              ),
            ],
            selected: {theme.mode},
            onSelectionChanged: (v) => theme.set(v.first),
          ),
          const SizedBox(height: 6),
          Text(
            'Night is the floodlit look; Day is easier to read in bright sun.',
            style: text.bodySmall,
          ),
          const SectionHeader('Scoring'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey('ask-wide-runs'),
                  secondary: const Icon(Icons.swap_horiz),
                  title: const Text('Ask for runs on a wide'),
                  subtitle: const Text(
                    'Off: a wide is just its 1 run. Hold the Wide button '
                    'when the batters also ran',
                  ),
                  value: scoring.askWideRuns,
                  onChanged: scoring.setAskWideRuns,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey('score-over-lock'),
                  secondary: const Icon(Icons.screen_lock_portrait_outlined),
                  title: const Text('Score over the lock screen'),
                  subtitle: const Text(
                    'While scoring the screen stays on, and the scorer shows '
                    'even when the phone is locked, so you can lock it and '
                    'hand it over. Everything else still needs unlocking',
                  ),
                  isThreeLine: true,
                  value: scoring.scoreOverLock,
                  onChanged: scoring.setScoreOverLock,
                ),
              ],
            ),
          ),
          const SectionHeader('Sound & vibration'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.volume_up_outlined),
                  title: const Text('Sound effects'),
                  subtitle: const Text(
                    'Crowd roar for fours and sixes, a sting for wickets',
                  ),
                  value: fx.sound,
                  onChanged: fx.setSound,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.vibration),
                  title: const Text('Vibration'),
                  subtitle: const Text('A tap on every ball and button'),
                  value: fx.haptics,
                  onChanged: fx.setHaptics,
                ),
              ],
            ),
          ),
          if (DeviceCode.value != null) ...[
            const SectionHeader('This phone'),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.verified_user_outlined),
                title: const Text('Verification code'),
                subtitle: Text(
                  '${DeviceCode.value}\nClubs only work on approved phones. '
                  'Send this code to the app admin once.',
                ),
                isThreeLine: true,
                trailing: IconButton(
                  tooltip: 'Share code',
                  icon: const Icon(Icons.share),
                  onPressed: () => SharePlus.instance.share(
                    ShareParams(
                      text:
                          'Cricket Scorer verification code for my phone: '
                          '${DeviceCode.value}',
                    ),
                  ),
                ),
                onLongPress: () {
                  Clipboard.setData(ClipboardData(text: DeviceCode.value!));
                  ScaffoldMessenger.maybeOf(
                    context,
                  )?.showSnackBar(const SnackBar(content: Text('Code copied')));
                },
              ),
            ),
          ],
          const SectionHeader('About'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                const _VersionTile(),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.new_releases_outlined),
                  title: const Text("What's new"),
                  subtitle: const Text('Changes in each version'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showWhatsNewSheet(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('Licences'),
                  subtitle: const Text('Open-source software and fonts used'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'Cricket Scorer',
                    applicationVersion: _version,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "1.2.0 (build 3)", once read from the installed app.
String? _version;

/// Read once and shared, so rebuilding the sheet doesn't ask again.
final Future<String?> _versionFuture = () async {
  try {
    final p = await PackageInfo.fromPlatform();
    return _version = '${p.version} (build ${p.buildNumber})';
  } catch (_) {
    return null;
  }
}();

class _VersionTile extends StatelessWidget {
  const _VersionTile();

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _versionFuture,
    builder: (context, snap) => ListTile(
      leading: const Icon(Icons.tag),
      title: const Text('Version'),
      subtitle: Text(
        snap.data ??
            (snap.connectionState == ConnectionState.done ? 'Unknown' : '…'),
      ),
      onLongPress: snap.data == null
          ? null
          : () => Clipboard.setData(ClipboardData(text: snap.data!)),
    ),
  );
}
