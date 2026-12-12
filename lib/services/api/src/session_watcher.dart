import 'dart:async';

import 'package:flutter/widgets.dart';

import 'api_exception.dart';
import 'auth_api_service.dart';
import 'session_manager.dart';

/// Logs the user out by itself when the server stops accepting the session,
/// for example when an admin blocks the employee while the app is open on
/// another device.
///
/// The PHP API does not push a "blocked" event, so the app asks the server:
/// `auth.php?action=check_session` every [interval] and again whenever the app
/// comes back to the foreground. A blocked / deactivated / deleted user gets a
/// 401 (or `status:false`) there, and the shell's
/// [SessionManager.onUnauthorized] callback (forceLogout) takes over.
///
/// Network problems, timeouts, 429 and 5xx are ignored on purpose: a flaky
/// connection must never log anybody out.
class SessionWatcher with WidgetsBindingObserver {
  SessionWatcher._();
  static final SessionWatcher instance = SessionWatcher._();

  static const Duration interval = Duration(seconds: 30);

  Timer? _timer;
  bool _observing = false;
  bool _checking = false;

  /// Starts watching. Safe to call again (it restarts the timer).
  void start() {
    stop();
    WidgetsBinding.instance.addObserver(this);
    _observing = true;
    _timer = Timer.periodic(interval, (_) => check());
    // Restored session: find out right away if it was blocked while the app
    // was closed.
    check();
  }

  /// Stops watching (logout / forced logout).
  void stop() {
    _timer?.cancel();
    _timer = null;
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) check();
  }

  /// One session check. Public so a screen can trigger it too.
  Future<void> check() async {
    if (_checking) return;
    _checking = true;
    try {
      if (!await SessionManager.hasToken()) {
        stop();
        return;
      }
      final res = await AuthApiService.checkSession();
      // check_session answers status:false when the user is not authenticated
      // any more (blocked, login disabled, company deactivated, deleted).
      if (!res.status) _reject(res.message);
    } on ApiException catch (e) {
      // 401 is already routed to onUnauthorized by ApiClient; calling it
      // again is harmless (forceLogout ignores a second call).
      if (e.isUnauthorized) _reject(e.message);
    } catch (_) {
      // Offline / unexpected: keep the session.
    } finally {
      _checking = false;
    }
  }

  void _reject(String message) {
    stop();
    SessionManager.onUnauthorized?.call(message);
  }
}