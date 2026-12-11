import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/l10n.dart';

final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

String? validateEmail(String email, AppLocalizations l10n) =>
    _emailPattern.hasMatch(email) ? null : l10n.authInvalidEmail;

String emailAuthError(Object error, AppLocalizations l10n) {
  if (error is http.ClientException ||
      (error is AuthRetryableFetchException && error.statusCode == null)) {
    return l10n.authConnectionError;
  }
  if (error is AuthWeakPasswordException) return error.message;
  if (error is AuthException) {
    if (error.statusCode == '429') return l10n.authRateLimit;
    return switch (error.code) {
      'invalid_credentials' => l10n.authInvalidCredentials,
      'email_not_confirmed' => l10n.authConfirmEmail,
      'email_address_invalid' ||
      'email_address_not_authorized' => l10n.authInvalidEmail,
      'email_exists' || 'user_already_exists' => l10n.alreadyHaveAccount,
      _ => l10n.authUnavailable,
    };
  }
  return l10n.authUnavailable;
}
