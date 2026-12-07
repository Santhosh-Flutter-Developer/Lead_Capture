// Android / Windows / other native platforms: ask a throw-away player.
import 'dart:async';
import 'package:audioplayers/audioplayers.dart';

Future<Duration?> probeAudioDurationImpl(String url) async {
  final p = AudioPlayer();
  try {
    await p.setSourceUrl(url).timeout(const Duration(seconds: 12));
    final d = await p.getDuration().timeout(const Duration(seconds: 6));
    return (d != null && d > Duration.zero) ? d : null;
  } catch (_) {
    return null;
  } finally {
    try {
      await p.dispose();
    } catch (_) {}
  }
}