import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String languagePreferenceKey = 'app_language';
const String introSeenPreferenceKey = 'intro_seen';

/// Injected in `main()` with the real [SharedPreferences] instance.
///
/// Widget tests can leave this null; the app then behaves as if English was
/// already chosen so screens remain easy to render in isolation.
final Provider<SharedPreferences?> sharedPreferencesProvider =
    Provider<SharedPreferences?>((Ref ref) => null);

final NotifierProvider<LocaleController, Locale?> localeProvider =
    NotifierProvider<LocaleController, Locale?>(LocaleController.new);

class LocaleController extends Notifier<Locale?> {
  @override
  Locale? build() {
    final SharedPreferences? prefs = ref.watch(sharedPreferencesProvider);
    final String? code = prefs?.getString(languagePreferenceKey);
    if (code == null || code.isEmpty) return null;
    return Locale(code);
  }

  Future<void> setLanguage(String languageCode) async {
    final SharedPreferences? prefs = ref.read(sharedPreferencesProvider);
    if (prefs != null) {
      await prefs.setString(languagePreferenceKey, languageCode);
    }
    state = Locale(languageCode);
  }

  bool get hasChosenLanguage {
    final SharedPreferences? prefs = ref.read(sharedPreferencesProvider);
    if (prefs == null) return true;
    final String? code = prefs.getString(languagePreferenceKey);
    return code != null && code.isNotEmpty;
  }
}
