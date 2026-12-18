import '/models/models.dart';
import '/services/services.dart';

/// Follow-up assignment for Leads, Deals and Project Updations.
///
/// A record may be assigned to ONE employee ("Follow Up"). Visibility rule:
///   • no follow-up set      -> visible exactly as before (nothing changes)
///   • follow-up set         -> visible to that employee, to admins and, when
///                              [createdByOf] is given, to the record's creator
class FollowUpAccess {
  FollowUpAccess._();

  /// Keeps only the records the logged-in user is allowed to see.
  static Future<List<T>> filterVisible<T>(
    List<T> items,
    String? Function(T item) followUpOf, {
    String? Function(T item)? createdByOf,
  }) async {
    if (await Spdb.isAdminLoggedIn()) return items;
    final uid = (await Spdb.getUid())?.trim() ?? '';
    return items
        .where(
          (e) =>
              _allowed(followUpOf(e), uid) ||
              (createdByOf != null &&
                  uid.isNotEmpty &&
                  (createdByOf(e)?.trim() ?? '') == uid),
        )
        .toList();
  }

  /// Same rule for a single record (e.g. a direct link / notification).
  static Future<bool> canView(String? followUp, {String? createdBy}) async {
    if (await Spdb.isAdminLoggedIn()) return true;
    final uid = (await Spdb.getUid())?.trim() ?? '';
    if (uid.isNotEmpty && (createdBy?.trim() ?? '') == uid) return true;
    return _allowed(followUp, uid);
  }

  static bool _allowed(String? followUp, String uid) {
    final f = followUp?.trim() ?? '';
    return f.isEmpty || f == uid;
  }

  // ── dropdown helpers ────────────────────────────────────────────────────

  /// Active employees that can be picked as follow-up.
  ///
  /// Only employees whose "Lead and Deal Follow up?" switch is ON (Employees
  /// page) are offered. Pass [keepUid] (the record's current follow-up) so an
  /// existing record never loses its value when that employee was switched off.
  static Future<List<EmployeeModel>> employees({String? keepUid}) async {
    final all = await EmployeeService.getAllEmployees();
    final keep = keepUid?.trim() ?? '';
    final list = all
        .where((e) => e.leadDealFollowup || (keep.isNotEmpty && e.uid == keep))
        .toList();
    // Admins are always listed by default (they have no follow-up switch).
    try {
      final seen = list.map((e) => e.uid).toSet();
      for (final a in await EmployeeService.getAllActiveAdminsAsEmployees()) {
        if (seen.add(a.uid)) list.add(a);
      }
    } catch (_) {}
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// uid -> label. Normally just the name; when two employees share a name
  /// the e-mail is appended so every dropdown entry stays unique.
  static Map<String, String> labelsByUid(List<EmployeeModel> employees) {
    final counts = <String, int>{};
    for (final e in employees) {
      final k = e.name.trim().toLowerCase();
      counts[k] = (counts[k] ?? 0) + 1;
    }
    return {
      for (final e in employees)
        if ((e.uid ?? '').isNotEmpty)
          e.uid!: (counts[e.name.trim().toLowerCase()] ?? 0) > 1
              ? '${e.name} (${e.email})'
              : e.name,
    };
  }

  /// Finds an employee by name or e-mail (case-insensitive). Used by the
  /// bulk upload, where the sheet holds a name or an e-mail address.
  static EmployeeModel? findEmployee(
    List<EmployeeModel> employees,
    String text,
  ) {
    final t = text.trim().toLowerCase();
    if (t.isEmpty) return null;
    for (final e in employees) {
      if (e.email.trim().toLowerCase() == t) return e;
    }
    for (final e in employees) {
      if (e.name.trim().toLowerCase() == t) return e;
    }
    return null;
  }
}