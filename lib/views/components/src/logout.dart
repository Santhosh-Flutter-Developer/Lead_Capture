import 'package:flutter/material.dart';
import '/app/app.dart';
import '/services/services.dart';
import '/views/views.dart';

/// Everything that must stop/clear when a user leaves, in the right order
/// (token cleanup needs the session, so it runs BEFORE the DB is cleared).
Future<void> _clearSession() async {
  SessionWatcher.instance.stop(); // periodic check_session
  try {
    await FirestoreNotificationListener.stopListening(); // Windows
  } catch (_) {}
  try {
    await RealtimeService.stop(); // WebSocket
  } catch (_) {}
  UserStatusService.reset();
  await ChatService.reset(); // stop chat polling + drop previous user's cache
  await AuthService.removeCurrentDeviceFcm(); // Android / iOS / Web token
  await Spdb.clearDb();
}

bool _forcingLogout = false;

/// Logs out without asking. [reason] is the server's message when the logout
/// was caused by the server rejecting the session (e.g. the account was
/// blocked); the Login screen shows it once. Leave it null for logouts the
/// user caused themselves (password change, profile edits ...).
Future<void> forceLogout({String? reason}) async {
  // Late 401s from polling streams that are still alive after logout must not
  // trigger another logout (it looped: logout API -> 401 -> logout ...).
  if (_forcingLogout) return;
  if (!await SessionManager.hasToken()) return;
  _forcingLogout = true;
  try {
    SessionManager.logoutNotice =
        reason == null ? null : SessionManager.noticeFrom(reason);
    await _clearSession();
    CacheService().clearAllBoxes();
    NotificationService.instance.clearAvatarCache();

    navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const Login()),
      (route) => false,
    );
  } catch (e, st) {
    await ErrorService.recordError(e, st);
    debugPrint("${e.toString()}, ${st.toString()}");
    debugPrint('Logout failed: $e');
  } finally {
    _forcingLogout = false;
  }
}

Future<void> logout(context) async {
  await showDialog(
    barrierDismissible: false,
    context: context,
    builder: (context) => const ConfirmDialog(
      title: "Logout",
      content: "Are you sure want to logout?",
    ),
  ).then((value) async {
    if (value != null && value) {
      futureLoading(context);
      await _clearSession();
      CacheService().clearAllBoxes();
      if (Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const Login()),
      );
      FlushBar.show(context, "Logout Successfully", isSuccess: true);
    }
  });
}