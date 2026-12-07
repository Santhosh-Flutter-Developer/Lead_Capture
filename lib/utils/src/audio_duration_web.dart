// Web: read the length with a plain <audio preload="metadata"> element.
// A plain media element may load cross-origin audio without CORS (only
// Web-Audio-based players such as audioplayers need CORS), and it only
// downloads the file header, not the whole file.
import 'dart:async';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

Future<Duration?> probeAudioDurationImpl(String url) {
  final done = Completer<Duration?>();
  final audio = html.AudioElement()..preload = 'metadata';

  void finish(Duration? d) {
    if (done.isCompleted) return;
    done.complete(d);
    try {
      audio.removeAttribute('src');
      audio.load(); // release the connection
    } catch (_) {}
  }

  audio.onLoadedMetadata.first.then((_) {
    final s = audio.duration;
    finish(s.isFinite && s > 0 ? Duration(milliseconds: (s * 1000).round()) : null);
  });
  audio.onError.first.then((_) => finish(null));
  Future<void>.delayed(const Duration(seconds: 12), () => finish(null));

  audio.src = url;
  audio.load();
  return done.future;
}