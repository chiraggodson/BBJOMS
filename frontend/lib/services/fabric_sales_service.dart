import 'dart:convert';
import '../app_config.dart';
import 'api_http.dart';

class FabricSalesService {
  static const String _baseUrl = AppConfig.apiBaseUrl;

  Future<List<Map<String, dynamic>>> getOrders() async {
    final data = await _request(ApiHttp.get(Uri.parse('$_baseUrl/fabric-sales')));
    return _maps(data['orders']);
  }

  Future<Map<String, dynamic>> getOrder(String id) async {
    final data = await _request(ApiHttp.get(Uri.parse('$_baseUrl/fabric-sales/$id')));
    return Map<String, dynamic>.from(data['order'] as Map);
  }

  Future<void> createOrder(Map<String, dynamic> values) async {
    await _request(ApiHttp.post(Uri.parse('$_baseUrl/fabric-sales'),
      headers: const {'Content-Type': 'application/json'}, body: jsonEncode(values)), expectedStatus: 201);
  }

  Future<void> addYarnRequirement(String id, Map<String, dynamic> values) async {
    await _request(ApiHttp.post(Uri.parse('$_baseUrl/fabric-sales/$id/yarn-requirements'),
      headers: const {'Content-Type': 'application/json'}, body: jsonEncode(values)), expectedStatus: 201);
  }

  Future<void> addProgress(String id, Map<String, dynamic> values) async {
    await _request(ApiHttp.post(Uri.parse('$_baseUrl/fabric-sales/$id/progress'),
      headers: const {'Content-Type': 'application/json'}, body: jsonEncode(values)), expectedStatus: 201);
  }

  Future<Map<String, dynamic>> _request(Future<dynamic> pending, {int expectedStatus = 200}) async {
    final response = await pending;
    Map<String, dynamic> data = {};
    try {
      final value = jsonDecode(response.body);
      if (value is Map) data = Map<String, dynamic>.from(value);
    } catch (_) {}
    if (response.statusCode != expectedStatus || data['success'] != true) {
      throw Exception(data['error']?.toString() ?? 'Fabric Sales request failed');
    }
    return data;
  }

  List<Map<String, dynamic>> _maps(dynamic value) => (value as List? ?? const [])
      .whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
}
