import 'package:flutter/foundation.dart';

/// Build-time configuration for the app.
///
/// Values come from `--dart-define-from-file=env.json`. The app cannot read
/// files at runtime, so these are compiled into the binary.
class AppConfig {
  const AppConfig({
    this.apiBaseUrl = '',
    this.supabaseUrl = '',
    this.supabaseAnonKey = '',
    this.initializationError,
  });

  final String apiBaseUrl;
  final String supabaseUrl;
  final String supabaseAnonKey;
  final String? initializationError;

  static AppConfig fromEnvironment() {
    return AppConfig(
      apiBaseUrl: const String.fromEnvironment('API_BASE_URL'),
      supabaseUrl: const String.fromEnvironment('SUPABASE_URL'),
      supabaseAnonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
    );
  }

  /// Names the missing Supabase setting, or null when both are present.
  String? get missingSetting {
    if (supabaseUrl.trim().isEmpty && supabaseAnonKey.trim().isEmpty) {
      return 'SUPABASE_URL and SUPABASE_ANON_KEY';
    }
    if (supabaseUrl.trim().isEmpty) return 'SUPABASE_URL';
    if (supabaseAnonKey.trim().isEmpty) return 'SUPABASE_ANON_KEY';
    return null;
  }

  /// User-facing reason the app cannot start, if any.
  String? get errorMessage {
    final missing = missingSetting;
    if (missing != null) {
      return 'Missing build configuration: $missing. '
          'Copy env.example.json to env.json, fill in the values, then rebuild '
          'with --dart-define-from-file=env.json.';
    }
    return initializationError;
  }

  /// Prints only presence booleans in debug builds, never the values.
  void logDebugStatus() {
    if (!kDebugMode) return;
    debugPrint(
      'RaahSetu config: '
      'API_BASE_URL set=${apiBaseUrl.isNotEmpty}, '
      'SUPABASE_URL set=${supabaseUrl.isNotEmpty}, '
      'SUPABASE_ANON_KEY set=${supabaseAnonKey.isNotEmpty}.',
    );
  }
}

/// Thrown when sign-in is attempted without a configured Supabase client.
class AppConfigurationException implements Exception {
  const AppConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}
