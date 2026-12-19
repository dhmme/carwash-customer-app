import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class SessionRestoreException implements Exception {
  const SessionRestoreException();
}

class Session {
  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';
  static const _baseUrl = 'https://carwash-backend-2yz2.onrender.com';
  static const _storage = FlutterSecureStorage();
  static String? accessToken;
  static String? refreshToken;
  static Future<bool>? _refreshInProgress;
  static bool _temporaryRefreshFailure = false;
  static Future<void> Function()? onUnauthorized;

  static Future<void> load() async {
    accessToken = await _storage.read(key: _accessKey);
    refreshToken = await _storage.read(key: _refreshKey);
  }

  /// Restores a persisted session only when the server can renew it.
  /// This prevents an expired token saved by Safari from leaving the app in a
  /// half-signed-in state where authenticated actions silently fail.
  static Future<void> restore({bool retryOnTemporaryFailure = false}) async {
    await load();
    if (refreshToken == null) {
      if (accessToken != null) await clear();
      return;
    }
    final restored = await refresh(
      // Startup must tolerate a slow mobile connection or backend wake-up.
      timeout: retryOnTemporaryFailure ? const Duration(seconds: 60) : null,
    );
    if (!restored) {
      if (retryOnTemporaryFailure && _temporaryRefreshFailure) {
        // A network outage must not erase a customer's saved session.
        throw const SessionRestoreException();
      }
      await clear();
    }
  }

  static Future<void> saveTokens(String access, String refresh) async {
    accessToken = access;
    refreshToken = refresh;
    await Future.wait([
      _storage.write(key: _accessKey, value: access),
      _storage.write(key: _refreshKey, value: refresh),
    ]);
  }

  static Future<void> clear() async {
    accessToken = null;
    refreshToken = null;
    await Future.wait([
      _storage.delete(key: _accessKey),
      _storage.delete(key: _refreshKey),
    ]);
  }

  static Future<void> handleUnauthorized() async {
    if (await refresh()) return;
    await clear();
    await onUnauthorized?.call();
  }

  static Future<bool> refresh({Duration? timeout}) async {
    final existing = _refreshInProgress;
    if (existing != null) return existing;
    final operation = _performRefresh(timeout: timeout);
    _refreshInProgress = operation;
    try {
      return await operation;
    } finally {
      _refreshInProgress = null;
    }
  }

  static Future<bool> _performRefresh({Duration? timeout}) async {
    _temporaryRefreshFailure = false;
    final currentRefresh = refreshToken;
    if (currentRefresh == null) return false;
    try {
      final pending = http.post(
        Uri.parse('$_baseUrl/api/auth/refresh/'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refresh': currentRefresh}),
      );
      final response = timeout == null
          ? await pending
          : await pending.timeout(timeout);
      if (response.statusCode != 200) {
        _temporaryRefreshFailure = ![
          400,
          401,
          403,
        ].contains(response.statusCode);
        return false;
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final access = data['access']?.toString();
      if (access == null || access.isEmpty) {
        _temporaryRefreshFailure = true;
        return false;
      }
      await saveTokens(access, data['refresh']?.toString() ?? currentRefresh);
      return true;
    } catch (_) {
      _temporaryRefreshFailure = true;
      return false;
    }
  }

  static bool get isAuthenticated => accessToken != null;

  static String get logoutBody => jsonEncode({'refresh': refreshToken});

  static Map<String, String> get authHeaders => {
    'Content-Type': 'application/json',
    if (accessToken != null) 'Authorization': 'Bearer $accessToken',
  };
}
