import 'dart:typed_data';

/// Reads the real length of a voice note straight from its bytes.
///
/// WHY: the chat server keeps only the uploaded file (no `durationMs`), and on
/// Android the native player often cannot tell the length of a freshly
/// recorded .m4a (MediaRecorder / browser recordings are *fragmented* MP4 with
/// no total duration in the header). The player then reports 0 or just the
/// first fragment (~1 s), which gave "0:00" and a waveform that turned fully
/// blue immediately. Parsing the MP4 boxes (or the WAV header) gives the exact
/// length on every platform.
///
/// Returns null when the format is not recognised (mp3 / ogg / webm ...); the
/// caller then falls back to the player.
Duration? parseAudioDuration(Uint8List b) {
  try {
    if (b.length < 12) return null;
    if (_tag(b, 0) == 'RIFF' && _tag(b, 8) == 'WAVE') return _wav(b);
    return _mp4(b);
  } catch (_) {
    return null;
  }
}

String _tag(Uint8List b, int o) =>
    o + 4 > b.length ? '' : String.fromCharCodes(b.sublist(o, o + 4));

class _Box {
  final String type;
  final int start; // first byte of the box header
  final int body; // first byte of the payload
  final int end; // one past the last byte (clamped to the buffer)
  const _Box(this.type, this.start, this.body, this.end);
}

List<_Box> _boxes(Uint8List b, int from, int to) {
  final out = <_Box>[];
  final bd = ByteData.sublistView(b);
  var o = from;
  while (o + 8 <= to) {
    var size = bd.getUint32(o);
    final type = _tag(b, o + 4);
    var header = 8;
    if (size == 1) {
      if (o + 16 > to) break;
      size = bd.getUint64(o + 8);
      header = 16;
    } else if (size == 0) {
      size = to - o;
    }
    if (size < header) break;
    final end = (o + size) > to ? to : o + size;
    out.add(_Box(type, o, o + header, end));
    o += size;
  }
  return out;
}

_Box? _find(List<_Box> l, String t) {
  for (final x in l) {
    if (x.type == t) return x;
  }
  return null;
}

Duration? _wav(Uint8List b) {
  final bd = ByteData.sublistView(b);
  var o = 12;
  int? byteRate;
  while (o + 8 <= b.length) {
    final id = _tag(b, o);
    final size = bd.getUint32(o + 4, Endian.little);
    if (id == 'fmt ' && o + 8 + 12 <= b.length) {
      byteRate = bd.getUint32(o + 8 + 8, Endian.little);
    } else if (id == 'data') {
      if (byteRate == null || byteRate <= 0) return null;
      final avail = b.length - (o + 8);
      // Streamed recordings may leave 0 / 0xFFFFFFFF as the data size.
      final bytes = (size == 0 || size == 0xFFFFFFFF || size > avail) ? avail : size;
      return Duration(milliseconds: (bytes * 1000 / byteRate).round());
    }
    o += 8 + size + (size & 1);
  }
  return null;
}

/// version/flags + (v0: 4+4 | v1: 8+8) dates, then timescale and duration.
(int, int)? _timescaleAndDuration(Uint8List b, _Box box) {
  final bd = ByteData.sublistView(b);
  final v = b[box.body];
  if (v == 1) {
    if (box.body + 32 > b.length) return null;
    return (bd.getUint32(box.body + 20), bd.getUint64(box.body + 24));
  }
  if (box.body + 20 > b.length) return null;
  return (bd.getUint32(box.body + 12), bd.getUint32(box.body + 16));
}

Duration? _mp4(Uint8List b) {
  final bd = ByteData.sublistView(b);
  final top = _boxes(b, 0, b.length);
  final moov = _find(top, 'moov');
  if (moov == null) return null;
  final moovKids = _boxes(b, moov.body, moov.end);

  final mvhd = _find(moovKids, 'mvhd');
  final mv = mvhd == null ? null : _timescaleAndDuration(b, mvhd);
  final fragmented = _find(moovKids, 'mvex') != null ||
      top.any((k) => k.type == 'moof');
  // Normal (non fragmented) file: the header duration is exact.
  if (!fragmented && mv != null && mv.$1 > 0 && mv.$2 > 0 && mv.$2 < 0xFFFFFFFF) {
    return Duration(milliseconds: (mv.$2 * 1000 / mv.$1).round());
  }

  // Fragmented MP4: add up every fragment.
  // Track timescale (audio sample rate) from trak/mdia/mdhd.
  var timescale = mv?.$1 ?? 0;
  for (final trak in moovKids.where((k) => k.type == 'trak')) {
    final mdia = _find(_boxes(b, trak.body, trak.end), 'mdia');
    if (mdia == null) continue;
    final mdhd = _find(_boxes(b, mdia.body, mdia.end), 'mdhd');
    final md = mdhd == null ? null : _timescaleAndDuration(b, mdhd);
    if (md != null && md.$1 > 0) {
      timescale = md.$1;
      if (!fragmented && md.$2 > 0 && md.$2 < 0xFFFFFFFF) {
        return Duration(milliseconds: (md.$2 * 1000 / md.$1).round());
      }
      break;
    }
  }
  if (timescale <= 0) return null;

  // mvex: mehd (total fragment duration) / trex (default sample duration).
  var trexDefault = 1024; // AAC-LC frame
  var mehdTicks = 0;
  final mvex = _find(moovKids, 'mvex');
  if (mvex != null) {
    final mk = _boxes(b, mvex.body, mvex.end);
    final mehd = _find(mk, 'mehd');
    if (mehd != null) {
      final v = b[mehd.body];
      final d = v == 1 ? bd.getUint64(mehd.body + 4) : bd.getUint32(mehd.body + 4);
      mehdTicks = (d * timescale / ((mv?.$1 ?? 0) > 0 ? mv!.$1 : timescale)).round();
    }
    final trex = _find(mk, 'trex');
    if (trex != null && trex.body + 20 <= b.length) {
      final d = bd.getUint32(trex.body + 12);
      if (d > 0) trexDefault = d;
    }
  }

  var ticks = 0;
  for (final moof in top.where((k) => k.type == 'moof')) {
    for (final traf in _boxes(b, moof.body, moof.end).where((k) => k.type == 'traf')) {
      final kids = _boxes(b, traf.body, traf.end);
      var def = trexDefault;
      final tfhd = _find(kids, 'tfhd');
      if (tfhd != null) {
        final flags = bd.getUint32(tfhd.body) & 0xFFFFFF;
        var p = tfhd.body + 8; // flags + track id
        if (flags & 0x01 != 0) p += 8;
        if (flags & 0x02 != 0) p += 4;
        if (flags & 0x08 != 0) def = bd.getUint32(p);
      }
      for (final trun in kids.where((k) => k.type == 'trun')) {
        final flags = bd.getUint32(trun.body) & 0xFFFFFF;
        final count = bd.getUint32(trun.body + 4);
        var p = trun.body + 8;
        if (flags & 0x1 != 0) p += 4;
        if (flags & 0x4 != 0) p += 4;
        if (flags & 0x100 == 0) {
          ticks += count * def;
          continue;
        }
        final per = 4 +
            (flags & 0x200 != 0 ? 4 : 0) +
            (flags & 0x400 != 0 ? 4 : 0) +
            (flags & 0x800 != 0 ? 4 : 0);
        for (var i = 0; i < count && p + per <= trun.end; i++) {
          ticks += bd.getUint32(p);
          p += per;
        }
      }
    }
  }
  if (ticks <= 0 && mehdTicks > 0) ticks = mehdTicks;
  if (ticks <= 0) {
    // Fragment walk found nothing: last resort is the header value.
    if (mv != null && mv.$1 > 0 && mv.$2 > 0 && mv.$2 < 0xFFFFFFFF) {
      return Duration(milliseconds: (mv.$2 * 1000 / mv.$1).round());
    }
    return null;
  }
  return Duration(milliseconds: (ticks * 1000 / timescale).round());
}