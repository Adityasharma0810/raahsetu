import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:raahsetu/core/api/error_mapper.dart';
import 'package:raahsetu/l10n/l10n.dart';

void main() {
  for (final String code in <String>['en', 'kn', 'hi']) {
    test('maps network and API errors to plain language in $code', () {
      final AppLocalizations l10n = lookupAppLocalizations(Locale(code));

      expect(
        friendlyErrorMessage(l10n, const SocketException('Failed host lookup')),
        l10n.errorNoInternet,
      );
      expect(
        friendlyErrorMessage(l10n, TimeoutException('Request timed out')),
        l10n.errorNoInternet,
      );
      expect(
        friendlyErrorMessage(l10n, http.ClientException('Connection closed')),
        l10n.errorNoInternet,
      );
      expect(
        friendlyErrorMessage(l10n, StateError('HTTP 401 Unauthorized')),
        l10n.errorSessionExpired,
      );
      expect(
        friendlyErrorMessage(l10n, StateError('HTTP 403 Forbidden')),
        l10n.errorNotAllowed,
      );
      expect(
        friendlyErrorMessage(l10n, StateError('HTTP 503 Service Unavailable')),
        l10n.errorServerBusy,
      );

      final String fallback = friendlyErrorMessage(
        l10n,
        StateError('SECRET_STACK_TRACE_DETAIL'),
      );
      expect(fallback, l10n.errorGeneric);
      expect(fallback, isNot(contains('SECRET_STACK_TRACE_DETAIL')));
    });
  }
}
