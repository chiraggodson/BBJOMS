import 'dart:convert';

import '../app_config.dart';
import 'api_http.dart';
import 'auth_session.dart';

class AuthService {
  static const String _baseUrl = AppConfig.apiBaseUrl;

  Future<bool> needsAdminSetup() async {
    final response = await ApiHttp.get(
      Uri.parse('$_baseUrl/auth/setup-status'),
    );
    final data = _decode(response.body);
    if (response.statusCode != 200 || data['success'] != true) return false;
    return data['needsAdminSetup'] == true;
  }

  Future<Map<String, dynamic>> login({
    required String username,
    required String password,
  }) async {
    AuthSession.clear();
    final response = await ApiHttp.post(
      Uri.parse('$_baseUrl/auth/login'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'username': username.trim(), 'password': password}),
    );
    final data = _decode(response.body);
    if (response.statusCode != 200 || data['success'] != true) {
      throw Exception(data['error']?.toString() ?? 'Could not sign in.');
    }
    AuthSession.token = '${data['token']}';
    AuthSession.user = Map<String, dynamic>.from(data['user'] as Map);
    return data;
  }

  Future<Map<String, dynamic>> selectFinancialYear(String id) async {
    final response = await ApiHttp.post(
      Uri.parse('$_baseUrl/auth/select-financial-year'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'financialYearId': id}),
    );
    final data = _decode(response.body);
    if (response.statusCode != 200 || data['success'] != true) {
      throw Exception(
        data['error']?.toString() ?? 'Could not select the financial year.',
      );
    }
    final year = Map<String, dynamic>.from(data['financialYear'] as Map);
    AuthSession.financialYearId = '${year['id']}';
    AuthSession.financialYearName = '${year['name']}';
    return year;
  }

  Future<void> logout() async {
    try {
      await ApiHttp.post(Uri.parse('$_baseUrl/auth/logout'));
    } catch (_) {
      // The local session must still be cleared when the server is unreachable.
    } finally {
      AuthSession.clear();
    }
  }

  Future<List<Map<String, dynamic>>> getUsers() async {
    final data = await _request('GET', '/admin/users');
    return (data['users'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<List<Map<String, dynamic>>> getRoles() async {
    final data = await _request('GET', '/admin/roles');
    return (data['roles'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<void> createUser(Map<String, dynamic> values) async {
    await _request('POST', '/admin/users', body: values);
  }

  Future<void> updateUser(String id, Map<String, dynamic> values) async {
    await _request('PATCH', '/admin/users/$id', body: values);
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final encoded = body == null ? null : jsonEncode(body);
    final headers = body == null
        ? null
        : const {'Content-Type': 'application/json'};
    final response = switch (method) {
      'POST' => await ApiHttp.post(uri, headers: headers, body: encoded),
      'PATCH' => await ApiHttp.patch(uri, headers: headers, body: encoded),
      _ => await ApiHttp.get(uri),
    };
    final data = _decode(response.body);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        data['success'] != true) {
      throw Exception(
        data['error']?.toString() ?? 'The request could not be completed.',
      );
    }
    return data;
  }

  Map<String, dynamic> _decode(String text) {
    final value = jsonDecode(text);
    if (value is! Map)
      throw Exception('The server returned an invalid response.');
    return Map<String, dynamic>.from(value);
  }
}
