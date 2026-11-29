import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';

import '../auth/auth_providers.dart';
import 'api_client.dart';
import '../../providers/auth_provider.dart';

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    on401: () => unawaited(ref.read(authControllerProvider.notifier).signOut()),
    getAccessToken: () async {
      final client = ref.read(supabaseClientProvider);
      final token = client?.auth.currentSession?.accessToken;
      return token;
    },
  );
});
