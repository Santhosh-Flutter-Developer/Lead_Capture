import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../../database/src/spdb.dart';
import 'api_client.dart';

/// user_view_preference.php – the layout (List / Board / Calendar ...) the
/// user picked on the Leads and Deals pages, kept per user on the server so
/// it survives page changes, reloads, logout and other devices.
///
/// Safety net: every choice is also stored on this device, marked "not
/// synced" until the server confirms it. If the server could not be reached
/// (or refused the save) the device value wins and is sent again next time,
/// so the layout never jumps back to the default.
class ViewPreferenceApiService {
  ViewPreferenceApiService._();
  static const String _endpoint = 'user_view_preference.php';

  /// Last known values ({'leads': 'list', 'deals': 'board'}); lets a page
  /// open straight in the right view without waiting for the network.
  static Map<String, String>? _cache;
  static Future<Map<String, String>>? _loading;

  /// Forget everything (called on login / logout: another user may differ).
  static void reset() {
    _cache = null;
    _loading = null;
  }

  /// Cached value for [page] ('leads' | 'deals'), or null if unknown.
  static String? cached(String page) => _cache?[page];

  // ── device copy ─────────────────────────────────────────────────────────
  static Future<String> _key(String page, String part) async =>
      'view_pref_${await Spdb.getUid() ?? ''}_${page}_$part';

  static Future<void> _writeLocal(String page, String view, bool synced) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(await _key(page, 'view'), view);
      await sp.setBool(await _key(page, 'synced'), synced);
    } catch (_) {}
  }

  static Future<(String?, bool)> _readLocal(String page) async {
    try {
      final sp = await SharedPreferences.getInstance();
      return (
        sp.getString(await _key(page, 'view')),
        sp.getBool(await _key(page, 'synced')) ?? true,
      );
    } catch (_) {
      return (null, true);
    }
  }

  static Future<bool> _send(String page, String view) async {
    try {
      final res = await ApiClient.instance.post(
        _endpoint,
        action: 'save_view',
        body: {'page': page, 'view': view},
      );
      if (!res.status) debugPrint('save_view($page=$view) refused: ${res.message}');
      return res.status;
    } catch (e) {
      debugPrint('save_view($page=$view) failed: $e');
      return false;
    }
  }

  /// Fetches (once) and returns the saved views of the logged-in user.
  static Future<Map<String, String>> load({bool force = false}) {
    if (!force && _cache != null) return Future.value(_cache!);
    if (!force && _loading != null) return _loading!;
    final f = () async {
      final result = <String, String>{};
      try {
        final res = await ApiClient.instance.get(_endpoint, action: 'get_view');
        if (res.status) {
          for (final e in res.dataMap.entries) {
            result[e.key.toString()] = e.value.toString();
          }
        } else {
          debugPrint('get_view refused: ${res.message}');
        }
      } catch (e) {
        debugPrint('get_view failed: $e');
      }
      // A choice the server never confirmed beats the server's default.
      for (final page in const ['leads', 'deals', 'project_updation', 'tasks']) {
        final (view, synced) = await _readLocal(page);
        if (view == null) continue;
        if (!synced) {
          result[page] = view;
          _send(page, view).then((ok) {
            if (ok) _writeLocal(page, view, true);
          });
        } else if (!result.containsKey(page)) {
          result[page] = view; // server unreachable: use the device copy
        }
      }
      _cache = result;
      _loading = null;
      return result;
    }();
    _loading = f;
    return f;
  }

  /// Saves the chosen [view] for [page]. Never throws.
  static Future<void> save(String page, String view) async {
    _cache = {...?_cache, page: view};
    await _writeLocal(page, view, false);
    if (await _send(page, view)) await _writeLocal(page, view, true);
  }
}