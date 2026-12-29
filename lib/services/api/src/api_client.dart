import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart' as dio;
import 'package:http/http.dart' as http;

import '/utils/src/server_clock.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'api_response.dart';
import 'session_manager.dart';

/// A file to send in a multipart request. Works on web (bytes) and native.
class ApiUploadFile {
  final String field;
  final String fileName;
  final Uint8List bytes;
  const ApiUploadFile({required this.field, required this.fileName, required this.bytes});
}

/// Single entry point for every PHP API call.
class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  final http.Client _http = http.Client();

  // Rate-limit protection: the server/CDN answers 429 when too many requests
  // arrive at once (the app fires dozens on startup). We cap concurrency,
  // share identical in-flight read requests, and retry 429 with backoff.
  static const int _maxConcurrent = 3;
  static const int _max429Retries = 4;
  int _running = 0;
  final List<Completer<void>> _waiting = [];
  final Map<String, Future<ApiResponse>> _inFlight = {};

  static final RegExp _readAction =
      RegExp(r'^(list|get|overview|search|view|count|summary|stats|report|fetch)', caseSensitive: false);

  Future<void> _acquire() async {
    if (_running < _maxConcurrent) {
      _running++;
      return;
    }
    final c = Completer<void>();
    _waiting.add(c);
    await c.future; // slot is handed over without decrementing _running
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeAt(0).complete();
    } else {
      _running--;
    }
  }

  /// Runs [run] once for concurrent identical [key]s (reads only).
  Future<ApiResponse> _dedupe(String? key, Future<ApiResponse> Function() run) {
    if (key == null) return run();
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final f = run();
    _inFlight[key] = f;
    f.whenComplete(() => _inFlight.remove(key)).ignore();
    return f;
  }

  Uri _uri(String endpoint, [Map<String, dynamic>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null) q[k] = v.toString();
    });
    return Uri.parse('${ApiConfig.baseUrl}/$endpoint')
        .replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<Map<String, String>> _headers({bool json = true, bool auth = true}) async {
    final h = <String, String>{'Accept': 'application/json'};
    if (json) h['Content-Type'] = 'application/json';
    // Native apps send "Dart/x.y (dart:io)" as User-Agent, so the server cannot
    // tell Android from Windows in the login log. Tell it explicitly. Not sent
    // on web: browsers already send a real User-Agent and an unknown custom
    // header would need a CORS allow-list entry.
    if (!kIsWeb) h['X-Client-Platform'] = defaultTargetPlatform.name;
    if (auth) {
      final t = await SessionManager.getToken();
      if (t != null && t.isNotEmpty) h['Authorization'] = 'Bearer $t';
    }
    return h;
  }

  /// POST JSON. `action` is sent both in the query string and the body, which
  /// the documentation allows ("either as a URL query param or in the body").
  Future<ApiResponse> post(
    String endpoint, {
    String? action,
    Map<String, dynamic>? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    final payload = <String, dynamic>{...?body};
    if (action != null) payload['action'] = action;
    final q = <String, dynamic>{...?query};
    if (action != null) q['action'] = action;
    final isRead = action != null && _readAction.hasMatch(action);
    final tokenKey = auth ? (await SessionManager.getToken() ?? '') : '';
    return _dedupe(
      isRead ? 'POST|${_uri(endpoint, q)}|$tokenKey|${jsonEncode(payload)}' : null,
      () => _send(
        () async => _http.post(
          _uri(endpoint, q),
          headers: await _headers(auth: auth),
          body: jsonEncode(payload),
        ),
        timeout: ApiConfig.receiveTimeout,
        retryNetwork: isRead,
      ),
    );
  }

  Future<ApiResponse> get(
    String endpoint, {
    String? action,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    final q = <String, dynamic>{...?query};
    if (action != null) q['action'] = action;
    final tokenKey = auth ? (await SessionManager.getToken() ?? '') : '';
    return _dedupe(
      'GET|${_uri(endpoint, q)}|$tokenKey',
      () => _send(
        () async => _http.get(_uri(endpoint, q), headers: await _headers(json: false, auth: auth)),
        timeout: ApiConfig.receiveTimeout,
        retryNetwork: true,
      ),
    );
  }

  /// Multipart POST (file uploads, chat attachments, feed media).
  /// [fields] values that are Lists are sent as repeated `key[]` entries.
  /// Sent with Dio (XHR on web) so [onProgress] reports real upload progress
  /// (0.0 - 1.0) on web and native. package:http cannot do that.
  Future<ApiResponse> multipart(
    String endpoint, {
    String? action,
    Map<String, dynamic>? fields,
    List<ApiUploadFile> files = const [],
    void Function(double progress)? onProgress,
  }) async {
    return _send(() async {
      final uri = _uri(endpoint, {if (action != null) 'action': action});
      final headers = await _headers(json: false);
      final form = dio.FormData();
      if (action != null) form.fields.add(MapEntry('action', action));
      fields?.forEach((k, v) {
        if (v == null) return;
        if (v is List) {
          for (var i = 0; i < v.length; i++) {
            form.fields.add(MapEntry('$k[$i]', v[i].toString()));
          }
        } else {
          form.fields.add(MapEntry(k, v.toString()));
        }
      });
      for (final f in files) {
        form.files.add(
          MapEntry(f.field, dio.MultipartFile.fromBytes(f.bytes, filename: f.fileName)),
        );
      }
      onProgress?.call(0.0);
      final client = dio.Dio(
        dio.BaseOptions(
          connectTimeout: ApiConfig.connectTimeout,
          sendTimeout: ApiConfig.uploadTimeout,
          receiveTimeout: ApiConfig.uploadTimeout,
          responseType: dio.ResponseType.plain,
          validateStatus: (_) => true, // _parse() handles non-2xx replies
        ),
      );
      try {
        final r = await client.postUri<String>(
          uri,
          data: form,
          options: dio.Options(headers: headers),
          onSendProgress: (sent, total) {
            // Keep the last 1% for the server's processing time.
            if (total > 0) onProgress?.call((sent / total) * 0.99);
          },
        );
        onProgress?.call(1.0);
        return http.Response(
          r.data ?? '',
          r.statusCode ?? 0,
          headers: {
            for (final e in r.headers.map.entries) e.key: e.value.join(','),
          },
        );
      } on dio.DioException catch (e) {
        if (e.type == dio.DioExceptionType.connectionTimeout ||
            e.type == dio.DioExceptionType.sendTimeout ||
            e.type == dio.DioExceptionType.receiveTimeout) {
          throw TimeoutException('upload timed out');
        }
        throw http.ClientException(e.message ?? 'Upload failed', uri);
      } finally {
        client.close();
      }
    }, timeout: ApiConfig.uploadTimeout);
  }

  Future<ApiResponse> _send(
    Future<http.Response> Function() call, {
    required Duration timeout,
    bool retryNetwork = false,
  }) async {
    try {
      http.Response res;
      var attempt = 0;
      while (true) {
        await _acquire();
        try {
          res = await call().timeout(timeout);
        } on http.ClientException {
          // In the browser a CDN rate-limit (429) reply has no CORS headers, so
          // it surfaces as a network error instead of a status code. Safe to
          // retry for read requests only.
          if (!retryNetwork || attempt >= _max429Retries) rethrow;
          attempt++;
          await Future<void>.delayed(Duration(milliseconds: 800 * (1 << (attempt - 1))));
          continue;
        } finally {
          _release();
        }
        if (res.statusCode != 429 || attempt >= _max429Retries) break;
        final ra = int.tryParse(res.headers['retry-after'] ?? '');
        final wait = Duration(milliseconds: ra != null ? ra * 1000 : 800 * (1 << attempt));
        attempt++;
        await Future<void>.delayed(wait);
      }
      if (res.statusCode == 429) {
        throw const ApiException(
          'Too many requests. Please wait a moment and try again.',
          type: ApiErrorType.server,
          statusCode: 429,
        );
      }
      return _parse(res);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException('The request timed out. Please try again.', type: ApiErrorType.timeout);
    } on http.ClientException {
      throw const ApiException('Unable to reach the server. Check your internet connection.', type: ApiErrorType.network);
    } catch (e) {
      // dart:io SocketException etc. (not importable on web, so match by name)
      final s = e.runtimeType.toString();
      if (s.contains('SocketException') || s.contains('HandshakeException')) {
        throw const ApiException('No internet connection.', type: ApiErrorType.network);
      }
      debugPrint('ApiClient unexpected error: $e');
      throw ApiException(e.toString(), type: ApiErrorType.unknown);
    }
  }

  ApiResponse _parse(http.Response res) {
    final code = res.statusCode;
    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) json = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    ServerClock.sync(json?['server_now_ms']);

    // 403 = "Permission denied." for ONE action (hasPermission() in PHP). The
    // session is still valid, so it must NOT log the user out - only show the
    // message. A 403 whose text says the token/session is bad still logs out.
    if (code == 403) {
      final msg = (json?['message'] ?? 'Permission denied.').toString();
      if (_looksLikeAuthFailure(msg)) {
        SessionManager.onUnauthorized?.call(msg);
        throw ApiException(msg, type: ApiErrorType.unauthorized, statusCode: code);
      }
      throw ApiException(msg, type: ApiErrorType.forbidden, statusCode: code);
    }
    if (code == 401) {
      // forceLogout ignores this when there is no session token any more.
      final msg = (json?['message'] ?? 'Session expired. Please log in again.').toString();
      SessionManager.onUnauthorized?.call(msg);
      throw ApiException(
        msg,
        type: ApiErrorType.unauthorized,
        statusCode: code,
      );
    }
    if (json == null) {
      throw ApiException(
        code >= 500 ? 'Server error ($code). Please try again later.' : 'Invalid response from server.',
        type: code >= 500 ? ApiErrorType.server : ApiErrorType.invalidResponse,
        statusCode: code,
      );
    }
    final r = ApiResponse.fromJson(json, code);
    if (!r.status && _looksLikeAuthFailure(r.message)) {
      SessionManager.onUnauthorized?.call(r.message);
    }
    return r;
  }

  static bool _looksLikeAuthFailure(String m) {
    final l = m.toLowerCase();
    return l.contains('unauthorized') ||
        l.contains('invalid token') ||
        l.contains('token expired') ||
        l.contains('session expired');
  }
}