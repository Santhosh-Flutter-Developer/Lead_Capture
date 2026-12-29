/// Server time for the whole app.
///
/// Every PHP API reply carries `server_now_ms`. [sync] stores the difference
/// between that and the phone clock, and [now] applies it, so a phone whose
/// clock is a few minutes fast or slow still shows the same time as the web.
///
/// Use [now] instead of `DateTime.now()` for anything that is shown to the
/// user, compared with a server time or sent to the server.
class ServerClock {
  ServerClock._();

  static Duration _offset = Duration.zero;
  static bool _synced = false;

  /// Small differences are only network delay; ignoring them keeps a running
  /// timer from jumping back and forth by a second.
  static const Duration _jitter = Duration(seconds: 1);

  static DateTime now() => DateTime.now().add(_offset);

  static void sync(Object? serverNowMs) {
    final ms = serverNowMs is num
        ? serverNowMs.toInt()
        : int.tryParse('${serverNowMs ?? ''}');
    if (ms == null || ms <= 0) return;
    final next = Duration(
      milliseconds: ms - DateTime.now().millisecondsSinceEpoch,
    );
    if (!_synced || (next - _offset).abs() > _jitter) _offset = next;
    _synced = true;
  }
}