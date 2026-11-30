import 'dart:convert';

/// A non-success HTTP response from the backend.
///
/// [detail] prefers FastAPI's `detail` field so screens can show the server's
/// actionable message instead of a raw exception/body dump.
class ApiException implements Exception {
  ApiException(this.statusCode, this.body);

  final int statusCode;
  final String body;

  String get detail {
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final Object? value = decoded['detail'];
        if (value is String && value.trim().isNotEmpty) return value.trim();
        if (value is List<dynamic>) {
          final List<String> messages = value
              .whereType<Map<String, dynamic>>()
              .map((Map<String, dynamic> item) => item['msg']?.toString() ?? '')
              .where((String message) => message.isNotEmpty)
              .toList();
          if (messages.isNotEmpty) return messages.join('; ');
        }
      }
    } on Object {
      // The response body was not JSON; use the generic message below.
    }
    final String text = body.trim();
    if (text.isNotEmpty && text.length <= 300) return text;
    return 'Request failed with status $statusCode.';
  }

  @override
  String toString() => 'ApiException($statusCode): $detail';
}
