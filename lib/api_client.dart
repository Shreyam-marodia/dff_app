import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'auth_session.dart';
import 'reading_payload.dart';
import 'stop_list.dart';

class UnauthorizedException implements Exception {
  const UnauthorizedException(this.message);

  final String message;

  @override
  String toString() => message;
}

class RefreshRejectedException implements Exception {
  const RefreshRejectedException(this.message, this.statusCode);

  final String message;
  final int statusCode;

  @override
  String toString() => message;
}

class ForbiddenException implements Exception {
  const ForbiddenException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ValidationException implements Exception {
  const ValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class NetworkException implements Exception {
  const NetworkException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({http.Client? client, String? baseUrl})
    : _client = client ?? http.Client(),
      _baseUrl =
          baseUrl ?? const String.fromEnvironment('WASTE_KMC_API_BASE_URL');

  final http.Client _client;
  final String _baseUrl;

  Uri _uri(String path) {
    if (_baseUrl.isEmpty) {
      throw StateError('WASTE_KMC_API_BASE_URL is required at build time');
    }
    final uri = Uri.parse(_baseUrl);
    if (uri.scheme != 'https') {
      throw StateError('WASTE_KMC_API_BASE_URL must use HTTPS');
    }
    return uri.resolve(path);
  }

  Future<AuthSession> login(String username, String password) async {
    final response = await _post(
      '/api/auth/login',
      body: {'username': username, 'password': password},
    );
    return AuthSession.fromJson(response);
  }

  Future<AuthSession> refresh(String refreshToken) async {
    try {
      final response = await _post(
        '/api/auth/refresh',
        body: {'refresh_token': refreshToken},
      );
      return AuthSession.fromJson(response);
    } on UnauthorizedException catch (error) {
      throw RefreshRejectedException(error.message, 401);
    } on ForbiddenException catch (error) {
      throw RefreshRejectedException(error.message, 403);
    }
  }

  Future<void> postReading(AuthSession session, ReadingPayload payload) async {
    await _post(
      '/api/readings',
      body: payload.toJson(),
      accessToken: session.accessToken,
    );
  }

  Future<StopListPayload> getStops(AuthSession session) async {
    final response = await _get('/api/stops', accessToken: session.accessToken);
    return StopListPayload.fromJson(response);
  }

  Future<Map<String, dynamic>> _post(
    String path, {
    required Map<String, dynamic> body,
    String? accessToken,
  }) async {
    try {
      final response = await _client
          .post(
            _uri(path),
            headers: {
              'Content-Type': 'application/json',
              if (accessToken != null) 'Authorization': 'Bearer $accessToken',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      return _decodeResponse(response);
    } on http.ClientException catch (error) {
      throw NetworkException(error.message);
    } on SocketException catch (error) {
      throw NetworkException(error.message);
    } on TimeoutException catch (error) {
      throw NetworkException(error.message ?? 'Request timed out');
    }
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    required String accessToken,
  }) async {
    try {
      final response = await _client
          .get(_uri(path), headers: {'Authorization': 'Bearer $accessToken'})
          .timeout(const Duration(seconds: 15));
      return _decodeResponse(response);
    } on http.ClientException catch (error) {
      throw NetworkException(error.message);
    } on SocketException catch (error) {
      throw NetworkException(error.message);
    } on TimeoutException catch (error) {
      throw NetworkException(error.message ?? 'Request timed out');
    }
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    final decoded = jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (decoded is! Map<String, dynamic>) {
        throw ValidationException('API returned an invalid response');
      }
      return decoded;
    }
    final reason = decoded is Map<String, dynamic>
        ? decoded['detail']?.toString()
        : null;
    final message = reason?.isNotEmpty == true
        ? reason!
        : 'HTTP ${response.statusCode}';
    if (response.statusCode == 401) {
      throw UnauthorizedException(message);
    }
    if (response.statusCode == 403) {
      throw ForbiddenException(message);
    }
    if (response.statusCode >= 400 && response.statusCode < 500) {
      throw ValidationException(message);
    }
    throw NetworkException(message);
  }
}
