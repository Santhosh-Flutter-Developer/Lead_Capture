import 'package:shared_preferences/shared_preferences.dart';
import '/models/models.dart';
import '/services/services.dart';

class PermissionService {
  static const _createKey = 'perm_create';
  static const _editKey = 'perm_edit';
  static const _deleteKey = 'perm_delete';
  static const _viewKey = 'perm_view';
  static const _exportKey = 'perm_export';
  static const _importKey = 'perm_import';

  static String? _lastSavedSig;

  /// Roles store this module's permission under 'Lead Category' (older
  /// roles) or 'Client Category' (new name). Treat both as the same page so
  /// a role that grants one is honoured wherever the other is asked for.
  /// The exact name asked for is always tried first.
  static List<String> _pageNames(String page) {
    const group = ['Client Category', 'Lead Category', 'Master Client Category'];
    final lower = page.trim().toLowerCase();
    if (!group.any((e) => e.toLowerCase() == lower)) return [page];
    return [
      ...group.where((e) => e.toLowerCase() == lower),
      ...group.where((e) => e.toLowerCase() != lower),
    ];
  }

  /// Save Permissions
  static Future<void> savePermissions(List<PermissionModel> permissions) async {
    final sig = permissions
        .map((i) => '${i.page}:${i.canCreate}${i.canEdit}${i.canDelete}${i.canView}${i.canExport}${i.canImport}')
        .join('|');
    if (_lastSavedSig == sig) return;

    final prefs = await SharedPreferences.getInstance();
    final writes = <Future<bool>>[];
    for (var i in permissions) {
      writes.add(prefs.setBool('${_createKey}_${i.page}', i.canCreate));
      writes.add(prefs.setBool('${_editKey}_${i.page}', i.canEdit));
      writes.add(prefs.setBool('${_deleteKey}_${i.page}', i.canDelete));
      writes.add(prefs.setBool('${_viewKey}_${i.page}', i.canView));
      writes.add(prefs.setBool('${_exportKey}_${i.page}', i.canExport));
      writes.add(prefs.setBool('${_importKey}_${i.page}', i.canImport));
    }
    await Future.wait(writes);
    _lastSavedSig = sig;
  }

  /// Returns permissions for [page], always pulled fresh from the
  /// employee's current role in Firestore so that changes an admin makes
  /// to a role show up immediately (next time this page is opened) instead
  /// of waiting for the user to log out and back in, or hit manual sync.
  ///
  /// Falls back to the last synced values cached in SharedPreferences if
  /// the live fetch fails (e.g. offline).
  static Future<PermissionModel?> getPermissions(String page) async {
    var isAdmin = await Spdb.isAdminLoggedIn();
    if (isAdmin) {
      return PermissionModel(
        page: page,
        canCreate: true,
        canDelete: true,
        canEdit: true,
        canView: true,
        canExport: true,
        canImport: true,
      );
    }

    try {
      final employee = await Spdb.getEmployee();
      if (employee != null && employee.role.isNotEmpty) {
        final role = await RoleService.getRole(uid: employee.role);

        // Keep the local cache in sync so the offline fallback below
        // (and anything else still reading the cache) stays fresh too.
        await savePermissions(role.permissions);

        final namesLower = _pageNames(page).map((e) => e.trim().toLowerCase()).toSet();
        final matches = role.permissions
            .where((p) => namesLower.contains(p.page.trim().toLowerCase()))
            .toList();
        if (matches.isEmpty) return null;

        // Merge permissions across aliases (e.g., 'Lead Category' and 'Client Category')
        // so an older or newer alias row with all-false flags doesn't shadow granted access.
        final v = matches.any((p) => p.canView);
        final c = matches.any((p) => p.canCreate);
        final e = matches.any((p) => p.canEdit);
        final d = matches.any((p) => p.canDelete);
        final x = matches.any((p) => p.canExport);
        final im = matches.any((p) => p.canImport);
        return PermissionModel(
          page: page,
          selectAll: v && c && e && d && x && im,
          canView: v,
          canCreate: c,
          canEdit: e,
          canDelete: d,
          canExport: x,
          canImport: im,
        );
      }
    } catch (_) {
      // Live fetch failed (e.g. offline) — fall back to cached values below.
    }

    return _getCachedPermissions(page);
  }

  static Future<PermissionModel?> _getCachedPermissions(String page) async {
    final prefs = await SharedPreferences.getInstance();

    // If the page was never synced to this device at all, there's truly
    // nothing cached for it — return null so callers can apply their own
    // fallback. Once it *has* been synced, trust the cached flags as-is,
    // even if every one of them is false (an explicit "no access").
    final cachedNames = _pageNames(page)
        .where((name) => prefs.containsKey('${_viewKey}_$name'))
        .toList();
    if (cachedNames.isEmpty) {
      return null;
    }

    final canCreate = cachedNames.any((n) => prefs.getBool('${_createKey}_$n') ?? false);
    final canEdit = cachedNames.any((n) => prefs.getBool('${_editKey}_$n') ?? false);
    final canDelete = cachedNames.any((n) => prefs.getBool('${_deleteKey}_$n') ?? false);
    final canView = cachedNames.any((n) => prefs.getBool('${_viewKey}_$n') ?? false);
    final canExport = cachedNames.any((n) => prefs.getBool('${_exportKey}_$n') ?? false);
    final canImport = cachedNames.any((n) => prefs.getBool('${_importKey}_$n') ?? false);

    return PermissionModel(
      page: page,
      selectAll: canView && canCreate && canEdit && canDelete && canExport && canImport,
      canCreate: canCreate,
      canDelete: canDelete,
      canEdit: canEdit,
      canView: canView,
      canExport: canExport,
      canImport: canImport,
    );
  }
}