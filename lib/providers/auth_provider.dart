import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_providers.dart';
import '../core/auth/auth_providers.dart';
import '../core/config/app_config.dart';
import '../core/json_parsing.dart';
import '../data/repositories/profile_api_repository.dart';
import '../models/user_model.dart';

class AppProfile {
  final String id;
  final String fullName;
  final String? businessName;
  final String? category;
  final String? baseLocationName;
  final double? baseLatitude;
  final double? baseLongitude;
  final String? phone;
  final UserRole role;
  final String? village;
  final String? district;
  final String? state;

  AppProfile({
    required this.id,
    required this.fullName,
    this.businessName,
    this.category,
    this.baseLocationName,
    this.baseLatitude,
    this.baseLongitude,
    this.phone,
    required this.role,
    this.village,
    this.district,
    this.state,
  });

  factory AppProfile.fromJson(Map<String, dynamic> json) {
    final roleStr = (json['role'] as String?) ?? 'shipper';
    final role = roleStr == 'transporter' ? UserRole.porter : UserRole.requester;
    return AppProfile(
      id: json['id'] as String,
      fullName: (json['full_name'] as String?) ?? '',
      businessName: json['business_name'] as String?,
      category: json['category'] as String?,
      baseLocationName: json['base_location_name'] as String?,
      baseLatitude: parseDouble(json['base_latitude'], 'base_latitude'),
      baseLongitude: parseDouble(json['base_longitude'], 'base_longitude'),
      phone: json['phone'] as String?,
      role: role,
      village: json['village'] as String?,
      district: json['district'] as String?,
      state: json['state'] as String?,
    );
  }
}

class AuthController extends AsyncNotifier<AppProfile?> {
  @override
  Future<AppProfile?> build() async {
    final client = ref.watch(supabaseClientProvider);
    if (client == null) return null;
    final session = client.auth.currentSession;
    if (session == null) return null;
    return _fetchProfile();
  }

  Future<AppProfile?> _fetchProfile() async {
    final api = ref.read(apiClientProvider);
    final repo = ProfileApi(apiClient: api);
    final data = await repo.getMe();
    if (data == null) return null;
    return AppProfile.fromJson(data);
  }

  Future<void> refreshProfile() async {
    state = const AsyncLoading<AppProfile?>();
    final AsyncValue<AppProfile?> result =
        await AsyncValue.guard(_fetchProfile);
    state = result;
    if (result.hasError) {
      Error.throwWithStackTrace(
        result.error!,
        result.stackTrace ?? StackTrace.empty,
      );
    }
  }

  Future<bool> signUpWithEmail(String email, String password) async {
    final client = ref.read(supabaseClientProvider);
    if (client == null) {
      throw const AppConfigurationException(
        'Supabase is not configured. Copy env.example.json to env.json, fill '
        'in SUPABASE_URL and SUPABASE_ANON_KEY, then rebuild with '
        '--dart-define-from-file=env.json.',
      );
    }
    final response = await client.auth.signUp(email: email, password: password);
    return response.session != null;
  }

  Future<void> signInWithEmail(String email, String password) async {
    final client = ref.read(supabaseClientProvider);
    if (client == null) {
      throw const AppConfigurationException(
        'Supabase is not configured. Copy env.example.json to env.json, fill '
        'in SUPABASE_URL and SUPABASE_ANON_KEY, then rebuild with '
        '--dart-define-from-file=env.json.',
      );
    }
    await client.auth.signInWithPassword(email: email, password: password);
    // After sign in, try to load profile
    await refreshProfile();
  }

  Future<void> signOut() async {
    final client = ref.read(supabaseClientProvider);
    await client?.auth.signOut();
    state = const AsyncData(null);
  }

  Future<AppProfile> createProfile({
    required String fullName,
    required UserRole role,
    String? phone,
    String? village,
    String? district,
    String? stateStr,
  }) async {
    final api = ref.read(apiClientProvider);
    final repo = ProfileApi(apiClient: api);
    final roleStr = role == UserRole.porter ? 'transporter' : 'shipper';
    final data = await repo.createProfile(
      fullName: fullName,
      phone: phone,
      role: roleStr,
      village: village,
      district: district,
      state: stateStr,
    );
    final profile = AppProfile.fromJson(data);
    state = AsyncData(profile);
    return profile;
  }
}

final authControllerProvider = AsyncNotifierProvider<AuthController, AppProfile?>(AuthController.new);
