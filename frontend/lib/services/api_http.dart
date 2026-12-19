import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_session.dart';

class ApiHttp {
  static Map<String, String> _merge(Map<String, String>? headers) => {
    ...AuthSession.requestHeaders,
    ...?headers,
  };

  static const timeout = Duration(seconds: 60);

  static Future<http.Response> _withTimeout(
    Uri url,
    Future<http.Response> request,
  ) => request.timeout(
    timeout,
    onTimeout: () => throw TimeoutException(
      'Request to ${url.path} timed out after ${timeout.inSeconds} seconds.',
    ),
  );

  static Future<http.Response> get(Uri url, {Map<String, String>? headers}) =>
      _withTimeout(url, http.get(url, headers: _merge(headers)));

  static Future<http.Response> post(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => _withTimeout(
    url,
    http.post(url, headers: _merge(headers), body: body, encoding: encoding),
  );

  static Future<http.Response> put(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => _withTimeout(
    url,
    http.put(url, headers: _merge(headers), body: body, encoding: encoding),
  );

  static Future<http.Response> patch(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => _withTimeout(
    url,
    http.patch(url, headers: _merge(headers), body: body, encoding: encoding),
  );

  static Future<http.Response> delete(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => _withTimeout(
    url,
    http.delete(url, headers: _merge(headers), body: body, encoding: encoding),
  );
}
