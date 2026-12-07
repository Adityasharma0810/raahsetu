import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/router.dart';
import 'app/theme.dart';
import 'core/config/app_config.dart';
import 'features/assistant/assistant_overlay.dart';
import 'l10n/l10n.dart';
import 'providers/locale_provider.dart';
import 'screens/shared/config_error_screen.dart';

/// Global key for ScaffoldMessenger to show snackbars anywhere in the app.
final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// Sign out of Supabase, guarded for the not-initialised case.
Future<void> _signOutIfInitialised() async {
  try {
    await Supabase.instance.client.auth.signOut();
  } on Error {
    // Supabase not initialised (e.g. no env vars configured); nothing to do.
  } on AuthException catch (error) {
    debugPrint('Sign out failed: ${error.message}');
  }
}

/// Returns a user-facing error, or null when Supabase initialized cleanly.
Future<String?> _initializeSupabase(AppConfig config) async {
  try {
    await Supabase.initialize(
      url: config.supabaseUrl,
      publishableKey: config.supabaseAnonKey,
    );
    return null;
  } on Object catch (error) {
    // Never log the exception's contents: it may echo configuration values.
    return 'Supabase initialization failed (${error.runtimeType}). '
        'Check SUPABASE_URL and SUPABASE_ANON_KEY in env.json and rebuild.';
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  final config = AppConfig.fromEnvironment();
  config.logDebugStatus();

  var effectiveConfig = config;
  if (config.missingSetting == null) {
    final initializationError = await _initializeSupabase(config);
    if (initializationError != null) {
      effectiveConfig = AppConfig(
        apiBaseUrl: config.apiBaseUrl,
        supabaseUrl: config.supabaseUrl,
        supabaseAnonKey: config.supabaseAnonKey,
        initializationError: initializationError,
      );
    }
  }

  SharedPreferences? preferences;
  try {
    preferences = await SharedPreferences.getInstance();
  } on Object catch (error) {
    debugPrint('Could not load app preferences (${error.runtimeType}).');
  }

  runApp(
    ProviderScope(
      overrides: <Override>[
        if (preferences != null)
          sharedPreferencesProvider.overrideWithValue(preferences),
      ],
      child: RaahSetuApp(config: effectiveConfig),
    ),
  );
}

class RaahSetuApp extends ConsumerStatefulWidget {
  const RaahSetuApp({this.config, super.key});

  final AppConfig? config;

  @override
  ConsumerState<RaahSetuApp> createState() => _RaahSetuAppState();
}

class _RaahSetuAppState extends ConsumerState<RaahSetuApp> {
  // Built once: the assistant overlay listens to this router, and recreating
  // it on every rebuild would also reset navigation.
  late final GoRouter _router = appRouter(
    on401: _signOutIfInitialised,
    isLanguageChosen: () {
      final SharedPreferences? prefs = ref.read(sharedPreferencesProvider);
      if (prefs == null) return true;
      final String? code = prefs.getString(languagePreferenceKey);
      return code != null && code.isNotEmpty;
    },
  );

  @override
  Widget build(BuildContext context) {
    final config = widget.config ?? AppConfig.fromEnvironment();
    final errorMessage = config.errorMessage;
    if (errorMessage != null) {
      return ConfigErrorScreen(message: errorMessage);
    }
    final Locale? chosenLocale = ref.watch(localeProvider);
    final SharedPreferences? prefs = ref.watch(sharedPreferencesProvider);
    // Previews and widget tests do not inject preferences, so keep them in
    // English. A real first launch shows the language picker immediately.
    final Locale fallbackLocale =
        prefs == null ? const Locale('en') : const Locale('kn');
    return MaterialApp.router(
      key: _scaffoldMessengerKey,
      title: 'RaahSetu',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      themeMode: ThemeMode.light,
      locale: chosenLocale ?? fallbackLocale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: appLocalizationsDelegates,
      routerConfig: _router,
      builder: (BuildContext context, Widget? child) =>
          AssistantOverlay(router: _router, child: child),
    );
  }
}
