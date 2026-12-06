import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/api_providers.dart';
import '../../providers/auth_provider.dart';
import 'assistant_models.dart';

/// Talks only to the RaahSetu backend. The Lyzr key never reaches the app.
class AssistantRepository {
  AssistantRepository({required this.apiClient});

  final ApiClient apiClient;

  static const Duration _chatTimeout = Duration(seconds: 40);
  static const Duration _shortTimeout = Duration(seconds: 15);

  // `http` may decode a body without a charset as Latin-1, which corrupts
  // Hindi/Kannada. Always decode the raw bytes as UTF-8.
  Map<String, dynamic> _decode(http.Response res) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(res.statusCode, utf8.decode(res.bodyBytes, allowMalformed: true));
    }
    final Object? body = jsonDecode(utf8.decode(res.bodyBytes));
    return body is Map<String, dynamic> ? body : <String, dynamic>{};
  }

  Future<bool> isEnabled() async {
    final http.Response res =
        await apiClient.get('/api/assistant/health').timeout(_shortTimeout);
    if (res.statusCode < 200 || res.statusCode >= 300) return false;
    return (_decode(res)['enabled'] as bool?) ?? false;
  }

  Future<AssistantSessionInfo> createSession(String locale) async {
    final http.Response res = await apiClient
        .post('/api/assistant/session', body: <String, dynamic>{'locale': locale})
        .timeout(_shortTimeout);
    return AssistantSessionInfo.fromJson(_decode(res));
  }

  Future<AssistantReply> chat({
    required String sessionId,
    required String message,
    required String locale,
    String? screen,
    Map<String, dynamic>? form,
  }) async {
    final http.Response res = await apiClient
        .post(
          '/api/assistant/chat',
          body: <String, dynamic>{
            'session_id': sessionId,
            'message': message,
            'locale': locale,
            'context': <String, dynamic>{
              'screen': ?screen,
              'form': ?form,
            },
          },
        )
        .timeout(_chatTimeout);
    return AssistantReply.fromJson(_decode(res));
  }

  Future<ConfirmResult> confirm(String actionId) async {
    final http.Response res = await apiClient
        .post('/api/assistant/actions/$actionId/confirm')
        .timeout(_chatTimeout);
    return ConfirmResult.fromJson(_decode(res));
  }

  Future<void> cancel(String actionId) async {
    final http.Response res = await apiClient
        .post('/api/assistant/actions/$actionId/cancel')
        .timeout(_shortTimeout);
    _decode(res);
  }
}

final Provider<AssistantRepository> assistantRepositoryProvider =
    Provider<AssistantRepository>((Ref ref) {
  return AssistantRepository(apiClient: ref.watch(apiClientProvider));
});

/// True only when a user is signed in AND the backend says the assistant is on
/// for their role. Any failure means "hidden": the app works without it.
final FutureProvider<bool> assistantAvailableProvider =
    FutureProvider<bool>((Ref ref) async {
  final AppProfile? profile = ref.watch(authControllerProvider).valueOrNull;
  if (profile == null) return false;
  try {
    return await ref.watch(assistantRepositoryProvider).isEnabled();
  } on Object {
    return false;
  }
});
