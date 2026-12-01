import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'cloud/cloud_service.dart';
import 'firebase_options.dart';
import 'services/device_code.dart';
import 'services/scoring_prefs.dart';
import 'screens/welcome_screen.dart';
import 'services/app_state.dart';
import 'services/score_controller.dart';
import 'theme.dart';
import 'ui/feedback.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Scoring is a one-handed, portrait job; the layouts are built for it.
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // Draw behind the status and navigation bars on every Android version
  // (Android 15+ forces this anyway), so insets are handled the same way
  // everywhere: each screen pads itself with the safe-area insets.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      // Lets Android put a translucent scrim behind 3-button navigation so
      // the buttons stay readable over scrolling content (gesture
      // navigation stays fully transparent).
      systemNavigationBarContrastEnforced: true,
    ),
  );
  // Without Firebase (e.g. no config for this platform) the app still works
  // on its own; only clubs and sign-in are unavailable.
  var cloud = CloudService.disabled;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // Offline first: keep everything the app has seen on the phone, with
    // no size limit, so a club opens and scores without signal.
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
    await _activateAppCheck();
    cloud = CloudService.new;
  } catch (e) {
    debugPrint('Firebase unavailable: $e');
  }
  // The bundled open-source fonts appear on the app's licences page.
  LicenseRegistry.addLicense(() async* {
    for (final (font, file) in [
      ('Bebas Neue', 'assets/fonts/OFL-BebasNeue.txt'),
      ('Inter', 'assets/fonts/OFL-Inter.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        font,
      ], await rootBundle.loadString(file));
    }
  });
  // Sound / vibration settings, read before the first tap.
  await Fx.instance.load();
  await ScoringPrefs.instance.load();
  runApp(CricketScorerApp(cloud: cloud));
}

final _light = buildTheme(Brightness.light);
final _dark = buildTheme(Brightness.dark);

class CricketScorerApp extends StatelessWidget {
  /// Builds the sign-in/clubs service; disabled by default (tests).
  final CloudService Function(AppState) cloud;
  const CricketScorerApp({super.key, this.cloud = CloudService.disabled});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState()..load()),
        ChangeNotifierProvider(
          create: (ctx) => ScoreController(ctx.read<AppState>()),
        ),
        ChangeNotifierProvider(
          create: (ctx) => cloud(ctx.read<AppState>())..init(),
        ),
        ChangeNotifierProvider(create: (_) => ThemeController()..load()),
        ChangeNotifierProvider.value(value: Fx.instance),
        ChangeNotifierProvider.value(value: ScoringPrefs.instance),
      ],
      child: Builder(
        builder: (context) => MaterialApp(
          title: 'Cricket Scorer',
          debugShowCheckedModeBanner: false,
          theme: _light,
          darkTheme: _dark,
          themeMode: context.watch<ThemeController>().mode,
          home: const StartGate(),
        ),
      ),
    );
  }
}

/// Set for a Google Play build (--dart-define=PLAY_BUILD=true): App Check
/// then uses Play Integrity. Sideloaded builds use [DeviceCode] instead.
const _playBuild = bool.fromEnvironment('PLAY_BUILD');

/// App Check proves requests come from this app on an approved phone. A
/// failure here never stops the app.
Future<void> _activateAppCheck() async {
  try {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: _playBuild
          ? const AndroidPlayIntegrityProvider()
          : AndroidDebugProvider(debugToken: await DeviceCode.load()),
    );
  } catch (e) {
    debugPrint('App Check unavailable: $e');
  }
}
