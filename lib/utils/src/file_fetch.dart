import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '/services/api/api.dart' show ApiConfig, ApiEndpoints, SessionManager;

/// One place a file can be fetched from: a URL plus the headers it needs.
class FetchSource {
  final String url;
  final Map<String, String> headers;
  final bool isProxy;
  const FetchSource(this.url, this.headers, {this.isProxy = false});
}

/// Fetches attachments (stored on Cloudflare R2) for download / preview.
///
/// WEB:  the browser cannot read R2 URLs with XMLHttpRequest unless the bucket
///       has a CORS policy. That is what produced
///       "DioException [connection error] ... XMLHttpRequest onError".
///       So on web every request goes through `api/download.php`, which
///       streams the file with proper CORS headers.
/// NATIVE (Android / Windows / ...): no CORS, so the direct URL is tried first
///       and the proxy is the automatic fallback (e.g. R2 hiccup, hotlink or
///       firewall rules on the storage domain).
class FileFetch {
  FileFetch._();

  /// Absolute URL of a stored file (accepts relative paths too).
  static String absoluteUrl(String url) => ApiConfig.resolveFileUrl(url);

  /// `download.php?url=...&name=...` (optionally `&inline=1`).
  static String proxyUrl(String url, {String? name, bool inline = false}) {
    final q = <String, String>{
      'url': absoluteUrl(url),
      if (name != null && name.isNotEmpty) 'name': name,
      if (inline) 'inline': '1',
    };
    return Uri.parse('${ApiConfig.baseUrl}/${ApiEndpoints.downloadFile}')
        .replace(queryParameters: q)
        .toString();
  }

  static Future<Map<String, String>> _proxyHeaders() async {
    final token = await SessionManager.getToken();
    return {
      'Accept': '*/*',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  /// Ordered list of places to try for [url].
  static Future<List<FetchSource>> sources(String url, {String? name}) async {
    final direct = FetchSource(absoluteUrl(url), const {});
    final proxy = FetchSource(
      proxyUrl(url, name: name),
      await _proxyHeaders(),
      isProxy: true,
    );
    return kIsWeb ? [proxy] : [direct, proxy];
  }

  static Dio newDio() => Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(minutes: 5),
          // never throw away the body of a 4xx/5xx: we read the message from it
          validateStatus: (s) => s != null && s >= 200 && s < 300,
        ),
      );

  /// Downloads [url] fully into memory (used by web download and previews).
  static Future<Uint8List> bytes(
    String url, {
    String? name,
    CancelToken? cancelToken,
    void Function(double?)? onProgress,
  }) async {
    Object? lastError;
    StackTrace? lastStack;
    for (final src in await sources(url, name: name)) {
      try {
        final res = await newDio().get<List<int>>(
          src.url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: src.headers,
          ),
          cancelToken: cancelToken,
          onReceiveProgress: (received, total) {
            if (total > 0) onProgress?.call(received / total);
          },
        );
        final data = res.data;
        if (data == null || data.isEmpty) {
          throw Exception('The file is empty or could not be read.');
        }
        return data is Uint8List ? data : Uint8List.fromList(data);
      } catch (e, st) {
        if (e is DioException && CancelToken.isCancel(e)) rethrow;
        lastError = e;
        lastStack = st;
        debugPrint('FileFetch failed for ${src.isProxy ? 'proxy' : 'direct'}: $e');
      }
    }
    Error.throwWithStackTrace(
      lastError ?? Exception('Download failed'),
      lastStack ?? StackTrace.current,
    );
  }

  /// Message sent by download.php (`{"status":false,"message":"..."}`) when a
  /// request failed, or null when there is none.
  static String? serverMessage(Object e) {
    if (e is! DioException) return null;
    final d = e.response?.data;
    try {
      final text = d is List<int> ? utf8.decode(d, allowMalformed: true) : '$d';
      final m = jsonDecode(text);
      if (m is Map && m['message'] is String && (m['message'] as String).isNotEmpty) {
        return m['message'] as String;
      }
    } catch (_) {}
    return null;
  }
}