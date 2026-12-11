import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../constants/api_config.dart';

class ApiClient {
  ApiClient({this.getAccessToken, this.on401});

  /// Returns the current Supabase (or backend) access token, or null if signed out.
  final Future<String?> Function()? getAccessToken;

  /// Called when a 401 UNAUTHORIZED response is received.
  /// Implementations should clear the session and request re-authentication.
  final VoidCallback? on401;

  Future<http.Response> get(String path, {Map<String, String>? query}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: query);
    var response = await http.get(uri, headers: await _headers());
    if (response.statusCode == 503) {
      // Read requests can recover from a temporary backend connection failure.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      response = await http.get(uri, headers: await _headers());
    }
    _checkAuthError(response);
    return response;
  }

  Future<http.Response> post(String path, {Object? body}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final response = await http.post(uri, headers: await _headers(), body: body != null ? jsonEncode(body) : null);
    _checkAuthError(response);
    return response;
  }

  Future<http.Response> patch(String path, {Object? body}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final response = await http.patch(uri, headers: await _headers(), body: body != null ? jsonEncode(body) : null);
    _checkAuthError(response);
    return response;
  }

  Future<http.Response> delete(String path) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final response = await http.delete(uri, headers: await _headers());
    _checkAuthError(response);
    return response;
  }

  Future<Map<String, String>> _headers() async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    final token = await getAccessToken?.call();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  /// Parse the API response and check for authentication errors.
  ///
  /// Returns [true] if the response indicates the session is invalid (401),
  /// [false] otherwise.
  bool _checkAuthError(http.Response response) {
    if (response.statusCode == 401) {
      on401?.call();
      return true;
    }
    return false;
  }
}
