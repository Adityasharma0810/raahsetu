import 'dart:io';

import 'package:http/http.dart' as http;

import 'api_exception.dart';

/// Converts a publish failure into the exact plain-language snackbar text.
///
/// Backend `detail` messages are preserved for 403/409/422; authentication and
/// transport failures get explicit guidance instead of a raw exception dump.
String publishFailureMessage(Object error) {
  if (error is FormatException) return error.message;

  if (error is ApiException) {
    switch (error.statusCode) {
      case 401:
        return 'Your session has expired. Please sign in again.';
      case 403:
      case 409:
      case 422:
        return error.detail;
    }
    return 'Could not publish shipment: ${error.detail}';
  }

  if (error is SocketException || error is http.ClientException) {
    return 'Cannot reach the backend. Check your connection and try again.';
  }

  return 'Could not publish shipment: $error';
}
