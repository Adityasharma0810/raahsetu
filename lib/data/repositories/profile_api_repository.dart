import 'dart:convert';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';

class ProfileApi {
  ProfileApi({required this.apiClient});

  final ApiClient apiClient;

  Future<Map<String, dynamic>?> getMe() async {
    final res = await apiClient.get('/api/profiles/me');
    if (res.statusCode == 404) return null;
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as Map<String, dynamic>;
    }
    final error = ApiException(res.statusCode, res.body);
    if (res.statusCode == 403 &&
        error.detail ==
            'Authenticated user has no profile. '
                'Create a profile first via POST /api/profiles.') {
      return null;
    }
    throw error;
  }

  Future<Map<String, dynamic>> createProfile({
    required String fullName,
    String? phone,
    required String role, // 'shipper' or 'transporter'
    String? village,
    String? district,
    String? state,
  }) async {
    final res = await apiClient.post('/api/profiles', body: {
      'full_name': fullName,
      'phone': phone,
      'role': role,
      'village': village,
      'district': district,
      'state': state,
    });
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as Map<String, dynamic>;
    }
    throw ApiException(res.statusCode, res.body);
  }

  Future<Map<String, dynamic>> updateProfile(Map<String, dynamic> payload) async {
    final res = await apiClient.patch('/api/profiles/me', body: payload);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as Map<String, dynamic>;
    }
    throw ApiException(res.statusCode, res.body);
  }
}
