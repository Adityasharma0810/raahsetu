import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';

class ApiClient {
  ApiClient({this.getAccessToken});

  /// Returns the current Supabase (or backend) access token, or null if signed out.
  final Future<String?> Function()? getAccessToken;

  Future<http.Response> get(String path, {Map<String, String>? query}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: query);
    return http.get(uri, headers: await _headers());
  }

  Future<http.Response> post(String path, {Object? body}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    return http.post(uri, headers: await _headers(), body: body != null ? jsonEncode(body) : null);
  }

  Future<http.Response> patch(String path, {Object? body}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    return http.patch(uri, headers: await _headers(), body: body != null ? jsonEncode(body) : null);
  }

  Future<http.Response> delete(String path) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    return http.delete(uri, headers: await _headers());
  }

  Future<Map<String, String>> _headers() async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    final token = await getAccessToken?.call();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }
}
