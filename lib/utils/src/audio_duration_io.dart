// Android / iOS / Windows / other native platforms.
//
// 1. Read the length from the file itself (exact, works for fragmented .m4a
//    voice notes where the native player reports 0 or ~1 s).
// 2. Otherwise ask a throw-away player, waiting for its duration event
//    (getDuration() right after setSource() is often null on Android).
import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:dio/dio.dart';

import 'audio_meta.dart';
import 'file_fetch.dart';

/// Voice notes are small (~8 KB/s); never pull more than this just to probe.
const int _maxProbeBytes = 6 * 1024 * 1024;

Future<Duration?> probeAudioDurationImpl(String url) async {
  final fromFile = await _fromBytes(url);
  if (fromFile != null && fromFile > Duration.zero) return fromFile;
  return _fromPlayer(url);
}

Future<Duration?> _fromBytes(String url) async {
  try {
    for (final src in await FileFetch.sources(url)) {
      try {
        final cancel = CancelToken();
        final res = await FileFetch.newDio().get<List<int>>(
          src.url,
          cancelToken: cancel,
          options: Options(
            responseType: ResponseType.bytes,
            headers: src.headers,
          ),
          onReceiveProgress: (received, total) {
            if (received > _maxProbeBytes || total > _maxProbeBytes) {
              cancel.cancel('too large to probe');
            }
          },
        ).timeout(const Duration(seconds: 25));
        final data = res.data;
        if (data == null || data.isEmpty) continue;
        final bytes = data is Uint8List ? data : Uint8List.fromList(data);
        return parseAudioDuration(bytes);
      } catch (_) {
        // try the next source (proxy)
      }
    }
  } catch (_) {}
  return null;
}

Future<Duration?> _fromPlayer(String url) async {
  final p = AudioPlayer();
  final done = Completer<Duration?>();
  final sub = p.onDurationChanged.listen((d) {
    if (d > Duration.zero && !done.isCompleted) done.complete(d);
  });
  try {
    await p.setSourceUrl(url).timeout(const Duration(seconds: 12));
    try {
      final d = await p.getDuration();
      if (d != null && d > Duration.zero && !done.isCompleted) done.complete(d);
    } catch (_) {}
    return await done.future.timeout(const Duration(seconds: 6));
  } catch (_) {
    return null;
  } finally {
    await sub.cancel();
    try {
      await p.dispose();
    } catch (_) {}
  }
}