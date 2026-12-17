import 'api_client.dart';
import 'api_constants.dart';

/// user_view_preference.php – the layout (List / Board / Calendar ...) the
/// user picked on the Leads and Deals pages, kept per user on the server so
/// it survives page changes, reloads, logout and other devices.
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

  /// Cached server value for [page] ('leads' | 'deals'), or null if unknown.
  static String? cached(String page) => _cache?[page];

  /// Fetches (once) and returns the saved views of the logged-in user.
  static Future<Map<String, String>> load({bool force = false}) {
    if (!force && _cache != null) return Future.value(_cache!);
    if (!force && _loading != null) return _loading!;
    final f = () async {
      try {
        final res = await ApiClient.instance.get(_endpoint, action: 'get_view');
        if (!res.status) return _cache ?? <String, String>{};
        final m = res.dataMap;
        _cache = {
          for (final e in m.entries) e.key.toString(): e.value.toString(),
        };
        return _cache!;
      } catch (_) {
        return _cache ?? <String, String>{}; // never break the page
      } finally {
        _loading = null;
      }
    }();
    _loading = f;
    return f;
  }

  /// Saves the chosen [view] for [page]. Fire-and-forget safe: never throws.
  static Future<void> save(String page, String view) async {
    _cache = {...?_cache, page: view};
    try {
      await ApiClient.instance.post(
        _endpoint,
        action: 'save_view',
        body: {'page': page, 'view': view},
      );
    } catch (_) {}
  }
}