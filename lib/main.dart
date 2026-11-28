import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/router.dart';
import 'app/theme.dart';

/// Global key for ScaffoldMessenger to show snackbars anywhere in the app.
final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// Checks whether the current Supabase session is valid.
/// Used by GoRouter's [redirect] to enforce auth guards.
bool _isUserAuthenticated() {
  try {
    final session = Supabase.instance.client.auth.currentSession;
    return session != null;
  } catch (_) {
    return false;
  }
}

/// Sign out of Supabase, guarded for the not-initialised case.
Future<void> _signOutIfInitialised() async {
  try {
    await Supabase.instance.client.auth.signOut();
  } catch (_) {
    // Supabase not initialised (e.g. no env vars configured); nothing to do.
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  const supabaseUrl = String.fromEnvironment('SUPABASE_URL',
      defaultValue: '');
  const supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  }

  runApp(const ProviderScope(child: RaahSetuApp()));
}

class RaahSetuApp extends StatelessWidget {
  const RaahSetuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      key: _scaffoldMessengerKey,
      title: 'RaahSetu',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      themeMode: ThemeMode.light,
      routerConfig: appRouter(
        on401: _signOutIfInitialised,
      ),
    );
  }
}
