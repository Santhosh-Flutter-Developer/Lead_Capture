import 'dart:async';
import 'package:flutter/foundation.dart';
import '/constants/constants.dart';
import '/models/models.dart';
import '/services/services.dart';

/// Keeps the logged-in session in step with the server.
///
/// The "admin / employee" flag, the role and the menus are read from the
/// session saved at login. When an admin changes a user (Make as Admin on /
/// off, or a different role), that user's app would only notice after a
/// logout + login. This service asks the server every few seconds who the
/// session user is now and, when the user type or role changed, rewrites the
/// saved session and calls [onChanged] so the UI can rebuild with the new
/// menus and permissions.
class SessionSyncService {
  SessionSyncService._();

  static Timer? _timer;
  static bool _busy = false;

  /// [onChanged] receives the user's NEW admin flag.
  /// Returns a token; pass it to [stop] so an old screen being disposed
  /// cannot stop the timer a newer screen has just started.
  static int start(Future<void> Function(bool isAdmin) onChanged) {
    _timer?.cancel();
    final token = ++_owner;
    _timer = Timer.periodic(const Duration(seconds: 15), (_) async {
      if (_busy) return;
      _busy = true;
      try {
        final changed = await sync();
        if (changed != null) await onChanged(changed);
      } catch (e) {
        debugPrint('[SessionSync] $e');
      } finally {
        _busy = false;
      }
    });
    return token;
  }

  static int _owner = 0;

  static void stop(int token) {
    if (token != _owner) return;
    _timer?.cancel();
    _timer = null;
  }

  /// Returns the new admin flag when the session changed, otherwise null.
  /// Anything unclear (network error, missing fields) returns null: a user is
  /// never switched on a guess.
  static Future<bool?> sync() async {
    final uid = (await Spdb.getUid())?.trim() ?? '';
    if (uid.isEmpty) return null;
    final wasAdmin = await Spdb.isAdminLoggedIn();

    final res = await AuthApiService.getMyProfile();
    if (!res.status) return null;
    var row = Map<String, dynamic>.from(res.dataMap);
    if (Js.s(row['uid']).isNotEmpty && Js.s(row['uid']) != uid) return null;

    // The profile alone may not carry user_type; fall back to the session.
    if (!row.containsKey('user_type')) {
      final s = await AuthApiService.checkSession();
      if (s.status) {
        row = {...Js.m(s.dataMap['user']), ...s.dataMap, ...row};
      }
    }
    if (!row.containsKey('user_type')) return null;

    final nowAdmin = ApiMappers.isAdminRow(row);
    final cid = (await Spdb.getCid()) ?? '';

    if (wasAdmin && nowAdmin) return null;

    if (!wasAdmin && !nowAdmin) {
      // Still an employee: only a changed role needs a refresh.
      if (!row.containsKey('role_id')) return null;
      await ApiLookup.ensure();
      final cached = await Spdb.getEmployee();
      final oldRole = ApiLookup.idOf(ApiLookup.kRole, cached?.role);
      if ('${oldRole ?? ''}' == '${Js.i(row['role_id']) ?? ''}') return null;
    }

    ApiLookup.invalidate();
    await ApiLookup.ensure();
    if (nowAdmin) {
      await Spdb.setAdminLogin(model: ApiMappers.admin(row), cid: cid);
      await PermissionService.savePermissions(AppStrings.permissionsTrueMap);
    } else {
      final emp = ApiMappers.employee(row);
      await Spdb.setEmployeeLogin(model: emp, cid: cid);
      var perms = <PermissionModel>[];
      if (emp.role.isNotEmpty) {
        try {
          perms = (await RoleService.getRole(uid: emp.role)).permissions;
        } catch (_) {}
      }
      await PermissionService.savePermissions(perms);
    }
    return nowAdmin;
  }
}