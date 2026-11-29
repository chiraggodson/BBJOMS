import 'dart:convert';

import 'api_http.dart';
import 'api_service.dart';

class SamplingYarnLine {
  final String yarnName;
  final String yarnCount;
  final String sourceType;
  final String sourcePartyName;
  final double requiredKg;
  final double chargeAmount;

  const SamplingYarnLine({
    required this.yarnName,
    required this.yarnCount,
    required this.sourceType,
    required this.sourcePartyName,
    required this.requiredKg,
    required this.chargeAmount,
  });

  factory SamplingYarnLine.fromJson(Map<String, dynamic> json) =>
      SamplingYarnLine(
        yarnName: json['yarn_name']?.toString() ?? '',
        yarnCount: json['yarn_count']?.toString() ?? '',
        sourceType: json['source_type']?.toString() ?? 'CUSTOMER',
        sourcePartyName: json['source_party_name']?.toString() ?? '',
        requiredKg: _number(json['required_kg']),
        chargeAmount: _number(json['charge_amount']),
      );
}

class SamplingOrder {
  final String id;
  final String number;
  final String date;
  final String customer;
  final String fabric;
  final String machine;
  final double gsm;
  final double quantityKg;
  final double finishedQuantityKg;
  final String status;
  final String notes;
  final double yarnCharge;
  final List<SamplingYarnLine> yarns;

  const SamplingOrder({
    required this.id,
    required this.number,
    required this.date,
    required this.customer,
    required this.fabric,
    required this.machine,
    required this.gsm,
    required this.quantityKg,
    required this.finishedQuantityKg,
    required this.status,
    required this.notes,
    required this.yarnCharge,
    required this.yarns,
  });

  factory SamplingOrder.fromJson(Map<String, dynamic> json) {
    final rawYarns = json['yarns'] is List ? json['yarns'] as List : const [];
    return SamplingOrder(
      id: json['id']?.toString() ?? '',
      number: json['sampling_no']?.toString() ?? '',
      date: json['sample_date']?.toString() ?? '',
      customer: json['party_name']?.toString() ?? '',
      fabric: json['fabric_name']?.toString() ?? '',
      machine: json['machine_no']?.toString() ?? '',
      gsm: _number(json['gsm']),
      quantityKg: _number(json['sample_quantity_kg']),
      finishedQuantityKg: _number(json['finished_quantity_kg']),
      status: json['status']?.toString() ?? 'OPEN',
      notes: json['notes']?.toString() ?? '',
      yarnCharge: _number(json['total_yarn_charge']),
      yarns: rawYarns
          .whereType<Map>()
          .map(
            (line) =>
                SamplingYarnLine.fromJson(Map<String, dynamic>.from(line)),
          )
          .toList(),
    );
  }
}

class SamplingService {
  final String baseUrl = ApiService.baseUrl;

  Future<List<SamplingOrder>> getSamplings() async {
    final response = await ApiHttp.get(Uri.parse('$baseUrl/samplings'));
    final data = jsonDecode(response.body);
    if (response.statusCode != 200 || data is! Map || data['success'] != true) {
      throw Exception(
        data is Map
            ? data['error']?.toString() ?? 'Could not load sampling orders.'
            : 'Could not load sampling orders.',
      );
    }
    final rows = data['samplings'] is List
        ? data['samplings'] as List
        : const [];
    return rows
        .whereType<Map>()
        .map((row) => SamplingOrder.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<SamplingOrder> createSampling({
    required String partyId,
    required String fabricId,
    required String machineId,
    required double gsm,
    required double quantityKg,
    required String notes,
    required List<Map<String, dynamic>> yarns,
  }) async {
    final response = await ApiHttp.post(
      Uri.parse('$baseUrl/samplings'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'party_id': partyId,
        'fabric_id': fabricId,
        'machine_id': machineId.isEmpty ? null : machineId,
        'gsm': gsm,
        'sample_quantity_kg': quantityKg,
        'notes': notes,
        'yarns': yarns,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode != 201 ||
        data is! Map ||
        data['success'] != true ||
        data['sampling'] is! Map) {
      throw Exception(
        data is Map
            ? data['error']?.toString() ?? 'Could not create sampling order.'
            : 'Could not create sampling order.',
      );
    }
    return SamplingOrder.fromJson(
      Map<String, dynamic>.from(data['sampling'] as Map),
    );
  }

  Future<SamplingOrder> updateProduction({
    required String id,
    required String status,
    required double finishedQuantityKg,
  }) async {
    final response = await ApiHttp.patch(
      Uri.parse('$baseUrl/samplings/$id/production'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'status': status,
        'finished_quantity_kg': finishedQuantityKg,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode != 200 ||
        data is! Map ||
        data['success'] != true ||
        data['sampling'] is! Map) {
      throw Exception(
        data is Map
            ? data['error']?.toString() ??
                  'Could not update sampling production.'
            : 'Could not update sampling production.',
      );
    }
    return SamplingOrder.fromJson(
      Map<String, dynamic>.from(data['sampling'] as Map),
    );
  }
}

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse(value?.toString() ?? '') ?? 0;
