import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../l10n/app_localizations.dart';
import 'api_exception.dart';

/// Maps any network, HTTP, or unexpected error to a plain-language message in
/// the user's chosen language. Raw exception details are only logged via
/// [debugPrint] and never shown to the user.
String friendlyErrorMessage(AppLocalizations l10n, Object error) {
  debugPrint('RaahSetu error (${error.runtimeType}): $error');

  if (error is SocketException ||
      error is TimeoutException ||
      error is http.ClientException) {
    return l10n.errorNoInternet;
  }

  if (error is ApiException) {
    return switch (error.statusCode) {
      401 => l10n.errorSessionExpired,
      403 => l10n.errorNotAllowed,
      404 => l10n.errorNotFound,
      409 => l10n.errorConflict,
      422 => l10n.errorInvalidInput,
      >= 500 => l10n.errorServerBusy,
      _ => l10n.errorGeneric,
    };
  }

  final String text = error.toString().toLowerCase();
  if (text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('network is unreachable') ||
      text.contains('connection refused') ||
      text.contains('timed out') ||
      text.contains('clientexception')) {
    return l10n.errorNoInternet;
  }

  if (text.contains('401') ||
      text.contains('unauthorized') ||
      text.contains('session expired') ||
      text.contains('not authenticated')) {
    return l10n.errorSessionExpired;
  }

  if (text.contains('403') ||
      text.contains('forbidden') ||
      text.contains('not allowed') ||
      text.contains('permission denied')) {
    return l10n.errorNotAllowed;
  }

  if (text.contains('404') || text.contains('not found')) {
    return l10n.errorNotFound;
  }

  if (text.contains('409') || text.contains('conflict')) {
    return l10n.errorConflict;
  }

  if (text.contains('422') || text.contains('unprocessable')) {
    return l10n.errorInvalidInput;
  }

  if (text.contains('500') ||
      text.contains('502') ||
      text.contains('503') ||
      text.contains('504') ||
      text.contains('server error') ||
      text.contains('service unavailable')) {
    return l10n.errorServerBusy;
  }

  return l10n.errorGeneric;
}
