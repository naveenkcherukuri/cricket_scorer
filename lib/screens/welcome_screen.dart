import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../cloud/cloud_service.dart';
import '../theme.dart';
import '../ui/kit.dart';
import 'club_screen.dart';
import 'home_screen.dart';
import 'whats_new_sheet.dart';

/// First screen: the welcome on first launch (sign in with Google or use
/// offline), afterwards straight to home.
class StartGate extends StatefulWidget {
  const StartGate({super.key});

  static const _kOnboarded = 'ui.onboarded';

  static Future<void> markOnboarded() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_kOnboarded, true);
    } catch (_) {}
  }

  @override
  State<StartGate> createState() => _StartGateState();
}

class _StartGateState extends State<StartGate> {
  bool? _onboarded;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance()
        .then((p) => p.getBool(StartGate._kOnboarded) ?? false)
        .catchError((_) => true)
        .then((v) {
          if (mounted) setState(() => _onboarded = v);
        });
  }

  @override
  Widget build(BuildContext context) {
    final cloud = context.watch<CloudService>();
    // Without Firebase there is nothing to choose; signed-in users have
    // chosen already.
    if (!cloud.enabled || cloud.signedIn || _onboarded == true) {
      return const WhatsNewGate(child: HomeScreen());
    }
    if (_onboarded == null) return const Scaffold(body: SizedBox.expand());
    return WelcomeScreen(
      onDone: () {
        StartGate.markOnboarded();
        setState(() => _onboarded = true);
      },
    );
  }
}

/// Welcome: connect Google (for clubs) or use the app offline. After
/// signing in: create a club, join one with a code, or carry on with this
/// phone's own data. Everything can also be done later from the Club screen.
class WelcomeScreen extends StatefulWidget {
  final VoidCallback onDone;
  const WelcomeScreen({super.key, required this.onDone});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  @override
  Widget build(BuildContext context) {
    final cloud = context.watch<CloudService>();
    final text = Theme.of(context).textTheme;
    final pad = MediaQuery.paddingOf(context);
    final signedIn = cloud.signedIn;
    return Scaffold(
      body: Padding(
        padding: EdgeInsets.fromLTRB(24, pad.top + 24, 24, pad.bottom + 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Entrance(child: SlashMark(height: 26)),
            const SizedBox(height: 18),
            Entrance(
              index: 1,
              child: Text('CRICKET', style: text.displayMedium, maxLines: 1),
            ),
            Entrance(
              index: 2,
              child: GoldFoilText(
                'SCORER',
                style: text.displayMedium?.copyWith(height: .9),
              ),
            ),
            const SizedBox(height: 10),
            Entrance(
              index: 3,
              child: Text(
                'Score every ball. Share every match.',
                style: text.bodyLarge,
              ),
            ),
            const Expanded(child: Center(child: _FloatingBadge())),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, .08),
                    end: Offset.zero,
                  ).animate(a),
                  child: child,
                ),
              ),
              child: signedIn
                  ? _ClubChoice(
                      key: const ValueKey('club'),
                      cloud: cloud,
                      onDone: widget.onDone,
                    )
                  : _ModeChoice(
                      key: const ValueKey('mode'),
                      cloud: cloud,
                      onOffline: widget.onDone,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The app's badge, gently floating, with a red glow behind it.
class _FloatingBadge extends StatefulWidget {
  const _FloatingBadge();

  @override
  State<_FloatingBadge> createState() => _FloatingBadgeState();
}

class _FloatingBadgeState extends State<_FloatingBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!reduceMotion(context) && !_c.isAnimating) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = math.min(c.maxHeight, 220.0);
        if (size < 60) return const SizedBox.shrink();
        return AnimatedBuilder(
          animation: _c,
          builder: (_, child) {
            final t = _c.value * 2 * math.pi;
            return Transform.translate(
              offset: Offset(0, math.sin(t) * 8),
              child: Transform.rotate(angle: math.sin(t) * 0.04, child: child),
            );
          },
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                colors: [Color(0x99C8102E), Color(0x00C8102E)],
              ),
              boxShadow: [
                BoxShadow(
                  color: Palette.red.withValues(alpha: .25),
                  blurRadius: 60,
                ),
              ],
            ),
            child: Image.asset(
              'assets/icon/icon_foreground.png',
              fit: BoxFit.contain,
              semanticLabel: 'Cricket bat and ball',
            ),
          ),
        );
      },
    );
  }
}

class _ModeChoice extends StatelessWidget {
  final CloudService cloud;
  final VoidCallback onOffline;
  const _ModeChoice({super.key, required this.cloud, required this.onOffline});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ChoiceCard(
          index: 4,
          icon: Icons.groups_2,
          title: 'Continue with Google',
          subtitle: 'Score with your club, follow matches live, keep a backup',
          highlighted: true,
          busy: cloud.busy,
          onTap: cloud.busy ? null : cloud.signIn,
        ),
        const SizedBox(height: 10),
        _ChoiceCard(
          index: 5,
          icon: Icons.phone_android,
          title: 'Use offline',
          subtitle: 'Everything stays on this phone. No account needed.',
          onTap: cloud.busy ? null : onOffline,
        ),
        if (cloud.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              cloud.error!,
              style: text.bodySmall?.copyWith(color: scheme.error),
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 12),
        Text(
          'You can sign in or join your club later from the Club screen.',
          style: text.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _ClubChoice extends StatelessWidget {
  final CloudService cloud;
  final VoidCallback onDone;
  const _ClubChoice({super.key, required this.cloud, required this.onDone});

  Future<void> _then(Future<bool> f) async {
    if (await f) onDone();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final name = (cloud.user?.displayName ?? '').split(' ').first;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          name.isEmpty ? 'YOU\'RE IN' : 'WELCOME, ${name.toUpperCase()}',
          style: text.headlineSmall,
        ),
        const SizedBox(height: 10),
        for (final (i, c) in cloud.clubs.take(3).indexed) ...[
          _ChoiceCard(
            index: i,
            icon: Icons.shield_outlined,
            title: 'Open ${c.name}',
            subtitle: 'One of your clubs',
            highlighted: i == 0,
            onTap: cloud.busy
                ? null
                : () async {
                    await cloud.openClub(c.id);
                    onDone();
                  },
          ),
          const SizedBox(height: 10),
        ],
        _ChoiceCard(
          index: 3,
          icon: Icons.add_circle_outline,
          title: 'Create a club',
          subtitle: 'Invite your team with a code',
          highlighted: cloud.clubs.isEmpty,
          busy: cloud.busy,
          onTap: cloud.busy
              ? null
              : () => _then(createClubFlow(context, cloud)),
        ),
        const SizedBox(height: 10),
        _ChoiceCard(
          index: 4,
          icon: Icons.vpn_key_outlined,
          title: 'Join with a code',
          subtitle: 'Got a code from your club? Enter it here',
          onTap: cloud.busy ? null : () => _then(joinClubFlow(context, cloud)),
        ),
        TextButton(
          onPressed: cloud.busy ? null : onDone,
          child: const Text('Use my own data for now'),
        ),
        if (cloud.error != null)
          Text(
            cloud.error!,
            style: text.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
            textAlign: TextAlign.center,
          ),
      ],
    );
  }
}

/// A big choice card: icon, title, description; highlighted = red hero.
class _ChoiceCard extends StatelessWidget {
  final int index;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool highlighted;
  final bool busy;
  final VoidCallback? onTap;
  const _ChoiceCard({
    required this.index,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.highlighted = false,
    this.busy = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final fg = highlighted ? Colors.white : scheme.onSurface;
    final content = Row(
      children: [
        Icon(
          icon,
          color: highlighted ? Palette.gold : scheme.primary,
          size: 30,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: text.titleMedium?.copyWith(color: fg)),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: text.bodySmall?.copyWith(
                  color: highlighted ? Colors.white70 : null,
                ),
              ),
            ],
          ),
        ),
        if (busy)
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          Icon(Icons.arrow_forward, color: fg),
      ],
    );
    return Entrance(
      index: index,
      child: Semantics(
        button: true,
        label: title,
        child: Pressable(
          onTap: onTap,
          child: highlighted
              ? HeroPanel(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: content,
                )
              : Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: content,
                  ),
                ),
        ),
      ),
    );
  }
}
