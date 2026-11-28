import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import 'api_client.dart';

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    getAccessToken: () async {
      final client = ref.read(supabaseClientProvider);
      final token = client?.auth.currentSession?.accessToken;
      return token;
    },
  );
});
