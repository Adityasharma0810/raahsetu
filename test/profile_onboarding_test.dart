import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:raahsetu/core/api/api_client.dart';
import 'package:raahsetu/core/api/api_exception.dart';
import 'package:raahsetu/core/auth/auth_providers.dart';
import 'package:raahsetu/data/repositories/profile_api_repository.dart';
import 'package:raahsetu/models/user_model.dart';
import 'package:raahsetu/providers/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _userId = '00000000-0000-0000-0000-000000000001';
const _email = 'onboarding@example.test';
const _password = 'test-password';
const _user = {'id': _userId};
const _session = {
  'access_token': 'test-access-token',
  'token_type': 'bearer',
  'user': _user,
};

http.Response _json(Object body, [int statusCode = 200]) => http.Response(
  jsonEncode(body),
  statusCode,
  headers: {'content-type': 'application/json'},
);

ProviderContainer _authContainer(MockClient client) {
  final supabase = SupabaseClient(
    'https://example.test',
    'test-publishable-key',
    httpClient: client,
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
  );
  final container = ProviderContainer(
    overrides: [supabaseClientProvider.overrideWithValue(supabase)],
  );
  addTearDown(supabase.dispose);
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('an existing account can finish setup and sign in again', () async {
    Map<String, dynamic>? savedProfile;
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/auth/v1/token':
          return _json(_session);
        case '/auth/v1/logout':
          return http.Response('', 204);
        case '/api/profiles/me':
          expect(request.headers['Authorization'], 'Bearer test-access-token');
          return savedProfile == null
              ? _json({
                  'detail':
                      'Authenticated user has no profile. '
                      'Create a profile first via POST /api/profiles.',
                }, 403)
              : _json(savedProfile!);
        case '/api/profiles':
          expect(request.method, 'POST');
          expect(request.headers['Authorization'], 'Bearer test-access-token');
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          savedProfile = {...payload, 'id': _userId};
          return _json(savedProfile!, 201);
        default:
          fail('Unexpected request: ${request.method} ${request.url.path}');
      }
    });
    final container = _authContainer(client);
    await container.read(authControllerProvider.future);
    final auth = container.read(authControllerProvider.notifier);

    await http.runWithClient(() async {
      await auth.signInWithEmail(_email, _password);
      expect(container.read(authControllerProvider).requireValue, isNull);

      await auth.createProfile(fullName: 'New Driver', role: UserRole.porter);
      expect(savedProfile?['role'], 'transporter');

      await auth.signOut();
      await auth.signInWithEmail(_email, _password);
      final reloaded = container.read(authControllerProvider).requireValue!;
      expect(reloaded.id, _userId);
      expect(reloaded.fullName, 'New Driver');
      expect(reloaded.role, UserRole.porter);
    }, () => client);
  });

  test('a permission error still fails profile lookup', () async {
    final client = MockClient(
      (_) async => _json({'detail': 'Insufficient role.'}, 403),
    );
    await http.runWithClient(() async {
      final profiles = ProfileApi(apiClient: ApiClient());
      await expectLater(
        profiles.getMe(),
        throwsA(
          isA<ApiException>().having(
            (error) => error.statusCode,
            'status',
            403,
          ),
        ),
      );
    }, () => client);
  });

  for (final hasSession in [true, false]) {
    test(
      'signup reports whether it can continue (session: $hasSession)',
      () async {
        final client = MockClient((request) async {
          expect(request.url.path, '/auth/v1/signup');
          return _json(hasSession ? _session : _user);
        });
        final container = _authContainer(client);
        final auth = container.read(authControllerProvider.notifier);
        expect(await auth.signUpWithEmail(_email, _password), hasSession);
      },
    );
  }
}
