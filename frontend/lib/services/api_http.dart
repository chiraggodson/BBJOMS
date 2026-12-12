import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_session.dart';

class ApiHttp {
  static Map<String, String> _merge(Map<String, String>? headers) => {
    ...AuthSession.requestHeaders,
    ...?headers,
  };

  static const timeout = Duration(seconds: 20);

  static Future<http.Response> get(Uri url, {Map<String, String>? headers}) =>
      http.get(url, headers: _merge(headers)).timeout(timeout);

  static Future<http.Response> post(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => http
      .post(url, headers: _merge(headers), body: body, encoding: encoding)
      .timeout(timeout);

  static Future<http.Response> put(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => http
      .put(url, headers: _merge(headers), body: body, encoding: encoding)
      .timeout(timeout);

  static Future<http.Response> patch(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => http
      .patch(url, headers: _merge(headers), body: body, encoding: encoding)
      .timeout(timeout);
  static Future<http.Response> delete(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => http
      .delete(url, headers: _merge(headers), body: body, encoding: encoding)
      .timeout(timeout);
}
