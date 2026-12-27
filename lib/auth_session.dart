import 'dart:convert';

class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    this.deviceId,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresAt;
  final String? deviceId;

  bool get isExpired =>
      DateTime.now().millisecondsSinceEpoch ~/ 1000 >= expiresAt;

  Map<String, dynamic> toJson() {
    return {
      'access_token': accessToken,
      'refresh_token': refreshToken,
      'expires_at': expiresAt,
      if (deviceId != null) 'device_id': deviceId,
    };
  }

  String toStorageJson() => jsonEncode(toJson());

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final expiresAt = json['expires_at'];
    final expiresIn = json['expires_in'];
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return AuthSession(
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String,
      expiresAt: expiresAt is int
          ? expiresAt
          : now + (expiresIn is int ? expiresIn : 3600),
      deviceId: json['device_id'] as String?,
    );
  }

  factory AuthSession.fromStorageJson(String value) {
    return AuthSession.fromJson(jsonDecode(value) as Map<String, dynamic>);
  }
}
