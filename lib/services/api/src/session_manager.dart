import 'package:shared_preferences/shared_preferences.dart';

import 'view_preference_api_service.dart';

/// Holds the Bearer token for the PHP API.
///
/// Stored in SharedPreferences (already used by the app for the session).
/// Passwords are never stored. See MISSING_API_REQUIREMENTS.md / limitations
/// for the note about moving the token to flutter_secure_storage.
class SessionManager {
  SessionManager._();
  static const _tokenKey = 'api_token';
  static String? _cached;

  /// Called by ApiClient (and SessionWatcher) when the server rejects the
  /// session: 401 / invalid token / blocked account. [message] is the server's
  /// reason, when it sent one. The app shell assigns this to force the user
  /// back to the login screen.
  static void Function([String? message])? onUnauthorized;

  /// Why the user was logged out automatically (account blocked, session
  /// ended ...). Set by forceLogout, shown once by the Login screen, then
  /// cleared. Never set for a normal, user-initiated logout.
  static String? logoutNotice;

  static const String defaultLogoutNotice =
      'You have been logged out because your session is no longer valid. '
      'If your account was blocked, please contact your administrator.';

  /// Picks the text for [logoutNotice]: the server's own message when it says
  /// something specific (e.g. "Your account has been blocked ..."), otherwise
  /// the default. Generic auth errors ("Unauthorized", "Session expired" ...)
  /// do not explain anything, so they fall back to the default.
  static String noticeFrom(String? serverMessage) {
    final m = (serverMessage ?? '').trim();
    final l = m.toLowerCase();
    final generic = m.isEmpty ||
        l.contains('unauthorized') ||
        l.contains('not logged in') ||
        l.contains('session expired') ||
        l.contains('invalid token') ||
        l.contains('token expired') ||
        l.contains('please login') ||
        l.contains('session has ended');
    return generic ? defaultLogoutNotice : m;
  }

  static Future<String?> getToken() async {
    if (_cached != null) return _cached;
    final sp = await SharedPreferences.getInstance();
    _cached = sp.getString(_tokenKey);
    return _cached;
  }

  static Future<void> saveToken(String token) async {
    _cached = token;
    ViewPreferenceApiService.reset();
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_tokenKey, token);
  }

  static Future<void> clear() async {
    _cached = null;
    ViewPreferenceApiService.reset();
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_tokenKey);
  }

  static Future<bool> hasToken() async => (await getToken())?.isNotEmpty ?? false;
}