import 'dart:async';
import 'dart:collection';

import 'file_fetch.dart';
import 'audio_duration_io.dart'
    if (dart.library.html) 'audio_duration_web.dart'
    show probeAudioDurationImpl;

/// Finds the exact length of an audio file.
///
/// The chat server only keeps the uploaded file, not the `durationMs` the
/// recorder knew, so a message loaded from the server has no length. This
/// reads it from the file's own metadata, caches it, and limits how many files
/// are probed at the same time so a long chat history doesn't open dozens of
/// connections at once.
class AudioDuration {
  AudioDuration._();

  static final Map<String, Duration> _cache = <String, Duration>{};
  static final Map<String, Future<Duration?>> _inFlight =
      <String, Future<Duration?>>{};
  static const int _maxParallel = 2;
  static int _running = 0;
  static final Queue<Completer<void>> _waiting = Queue<Completer<void>>();

  /// Already known length, if any (use for a flicker-free first build).
  static Duration? cached(String url) => _cache[url];

  /// Remember a length learned elsewhere (e.g. when the player loaded it).
  static void remember(String url, Duration d) {
    if (d > Duration.zero) _cache[url] = d;
  }

  static Future<Duration?> of(String url) {
    final hit = _cache[url];
    if (hit != null) return Future<Duration?>.value(hit);
    return _inFlight.putIfAbsent(url, () => _run(url)).whenComplete(() {
      _inFlight.remove(url);
    });
  }

  static Future<void> _acquire() async {
    if (_running < _maxParallel) {
      _running++;
      return;
    }
    final c = Completer<void>();
    _waiting.add(c);
    await c.future; // slot handed over, _running unchanged
  }

  static void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete();
    } else {
      _running--;
    }
  }

  static Future<Duration?> _run(String url) async {
    await _acquire();
    try {
      final d = await probeAudioDurationImpl(FileFetch.absoluteUrl(url));
      if (d != null) _cache[url] = d;
      return d;
    } finally {
      _release();
    }
  }
}