import 'dart:collection';
import 'dart:io' show File;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '/models/models.dart';
import 'file_fetch.dart';
import 'file_visuals.dart';

/// Loads audio for the chat players (voice message bubble, pinned player bar
/// and the full-screen audio page) so it plays on web, Android and Windows.
///
/// WHY: on Flutter web `audioplayers` plays through an <audio> element that is
/// also wired into the Web Audio API. Cross-origin audio without CORS headers
/// (our files are on Cloudflare R2) is refused, which showed up as
/// "Could not play audio". So on web the bytes are fetched through
/// `api/download.php` (CORS enabled) and played from memory.
/// Native platforms have no CORS: they play the URL directly and, if that
/// fails, download the file to a temp folder and play it from disk.
class AudioPlayback {
  AudioPlayback._();

  // Small in-memory cache (web) so replaying / seeking does not re-download.
  static const int _cacheEntries = 12;
  static final LinkedHashMap<String, Uint8List> _bytesCache =
      LinkedHashMap<String, Uint8List>();

  /// True when [f] is an audio file (mime OR extension; mime is often empty
  /// or wrong for recorded voice notes).
  static bool isAudio(FileModel f) =>
      fileKindOf(name: f.name, extension: f.extension, mime: f.mimeType) ==
      FileKind.audio;

  static String mimeFor(String? name, String url) {
    final n = (name != null && name.isNotEmpty ? name : url).toLowerCase();
    final clean = n.split('?').first;
    final dot = clean.lastIndexOf('.');
    final ext = dot < 0 ? '' : clean.substring(dot + 1);
    switch (ext) {
      case 'mp3':
        return 'audio/mpeg';
      case 'wav':
        return 'audio/wav';
      case 'ogg':
      case 'oga':
      case 'opus':
        return 'audio/ogg';
      case 'webm':
        return 'audio/webm';
      case 'aac':
        return 'audio/aac';
      case 'flac':
        return 'audio/flac';
      case 'm4a':
      case 'mp4':
      default:
        return 'audio/mp4';
    }
  }

  static Future<Uint8List> _bytes(String url, String? name) async {
    final cached = _bytesCache.remove(url);
    if (cached != null) {
      _bytesCache[url] = cached; // mark as most recently used
      return cached;
    }
    final data = await FileFetch.bytes(url, name: name);
    _bytesCache[url] = data;
    while (_bytesCache.length > _cacheEntries) {
      _bytesCache.remove(_bytesCache.keys.first);
    }
    return data;
  }

  /// Native fallback: save the file in the temp folder and return its path.
  static Future<String> _tempFile(String url, String? name) async {
    final dir = await getTemporaryDirectory();
    final dot = (name ?? url).lastIndexOf('.');
    final ext = dot < 0 ? 'm4a' : (name ?? url).substring(dot + 1).split('?').first;
    final path = '${dir.path}/audio_${url.hashCode.abs()}.$ext';
    final f = File(path);
    if (await f.exists() && await f.length() > 0) return path;

    Object? lastError;
    for (final src in await FileFetch.sources(url, name: name)) {
      try {
        await FileFetch.newDio().download(
          src.url,
          path,
          options: Options(headers: src.headers),
        );
        if (await f.length() > 0) return path;
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? Exception('Could not load the audio file.');
  }

  /// Source for [url] that works on the current platform.
  static Future<Source> source(String url, {String? name}) async {
    if (kIsWeb) {
      return BytesSource(await _bytes(url, name), mimeType: mimeFor(name, url));
    }
    return UrlSource(FileFetch.absoluteUrl(url));
  }

  /// Loads [url] into [player] without starting it.
  static Future<void> prepare(AudioPlayer player, String url, {String? name}) async {
    if (kIsWeb) {
      await player.setSource(await source(url, name: name));
      return;
    }
    try {
      await player.setSource(UrlSource(FileFetch.absoluteUrl(url)));
    } catch (e) {
      debugPrint('direct audio failed ($e), using temp file');
      await player.setSource(DeviceFileSource(await _tempFile(url, name)));
    }
  }

  /// Loads and plays [url] from [position].
  static Future<void> play(
    AudioPlayer player,
    String url, {
    String? name,
    Duration? position,
  }) async {
    if (kIsWeb) {
      await player.play(await source(url, name: name), position: position);
      return;
    }
    try {
      await player.play(UrlSource(FileFetch.absoluteUrl(url)), position: position);
    } catch (e) {
      debugPrint('direct audio failed ($e), using temp file');
      await player.play(
        DeviceFileSource(await _tempFile(url, name)),
        position: position,
      );
    }
  }
}