import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '/services/services.dart';
import '/models/models.dart';

/// Deal edit / delete requests – backed by deal_requests.php.
///
/// Flow
///  * Super Admin edits / deletes deals directly.
///  * Any other role must [requestAccess] first. The deal stays locked until
///    the Super Admin approves; a rejection keeps it locked and the staff has
///    to send a new request.
///  * The server sends the notifications (to the Super Admins on request, to
///    the staff on approve / reject).
class DealRequestService {
  DealRequestService._();

  static Never _fail(String prefix, Object e, StackTrace st) {
    ErrorService.recordError(e, st);
    debugPrint('$prefix: $e\n$st');
    if (e is ApiException) throw e.message;
    if (e is String) throw e;
    throw '$prefix: $e';
  }

  // ── pending count (sidebar badge, Super Admin only) ────────────────────
  static final ValueNotifier<int> _pendingCount = ValueNotifier<int>(0);
  static StreamSubscription<int>? _pendingSub;

  /// Number of requests waiting for the Super Admin. Updates on every
  /// request / approve / reject and on the normal polling cycle.
  static ValueListenable<int> pendingCount() {
    _pendingSub ??= ApiLive.watch<int>({'deal_requests'}, () async {
      if (!await canView()) return 0;
      final list = await getRequests(status: DealRequestModel.pending);
      return list.where((r) => r.isPending).length;
    }).listen((v) => _pendingCount.value = v, onError: (_) {});
    return _pendingCount;
  }

  /// Super Admin is always allowed. Other roles are controlled by the
  /// "Deal Requests" page permission: View = see the page, Edit = approve /
  /// reject, Export = export button.
  static Future<bool> isSuperAdmin() => Spdb.isAdminLoggedIn();

  static Future<PermissionModel?> permissions() =>
      PermissionService.getPermissions('Deal Requests');

  static bool? _canViewCache;
  static DateTime? _canViewAt;

  /// View access (cached for 2 minutes - used by the sidebar badge poll).
  static Future<bool> canView() async {
    if (await isSuperAdmin()) return true;
    final at = _canViewAt;
    if (_canViewCache != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 2)) {
      return _canViewCache!;
    }
    final p = await permissions();
    _canViewCache = p?.canView ?? false;
    _canViewAt = DateTime.now();
    return _canViewCache!;
  }

  static DealRequestModel _map(Map<String, dynamic> m) {
    final status = Js.s(m['status'], DealRequestModel.pending).toLowerCase();
    final rejected = status == DealRequestModel.rejected;
    return DealRequestModel(
      id: Js.i(m['id']) ?? 0,
      dealUid: Js.s(m['deal_id']),
      dealNumber: Js.i(m['deal_number']) ?? 0,
      dealName: Js.s(m['deal_name'], 'Deal'),
      clientCompany: Js.s(m['client_company']),
      remarks: Js.s(m['remarks']),
      status: status,
      createdByName: Js.s(m['created_by_name'], 'Unknown'),
      createdAt: Js.dt(m['created_at']),
      decidedByName: Js.opt(rejected ? m['rejected_by_name'] : m['approved_by_name']),
      decidedAt: Js.dt(rejected ? m['rejected_at'] : m['approved_at']),
    );
  }

  /// All requests (Super Admin) or the caller's own requests (staff).
  static Future<List<DealRequestModel>> getRequests({
    String? search,
    String? status,
    String? clientId,
    String? fromDate, // yyyy-MM-dd
    String? toDate, // yyyy-MM-dd
  }) async {
    try {
      final res = await DealRequestsApiService.call('list', {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (status != null && status.isNotEmpty) 'status': status,
        if (clientId != null && clientId.isNotEmpty) 'client': clientId,
        if (fromDate != null && fromDate.isNotEmpty) 'from_date': fromDate,
        if (toDate != null && toDate.isNotEmpty) 'to_date': toDate,
      });
      return res.ensureSuccess().dataList.map((e) => _map(Js.m(e))).toList();
    } catch (e, st) {
      _fail('Error fetching deal requests', e, st);
    }
  }

  /// Staff: ask the Super Admin for edit / delete access. Remarks required.
  static Future<void> requestAccess({
    required String dealUid,
    required String remarks,
  }) async {
    try {
      (await DealRequestsApiService.call('create', {
        'deal_uid': dealUid,
        'remarks': remarks.trim(),
      })).ensureSuccess();
      ApiLive.changed({'deals', 'deal_requests', 'notifications'});
    } catch (e, st) {
      _fail('Error sending deal request', e, st);
    }
  }

  static Future<void> approve(int requestId) async {
    try {
      (await DealRequestsApiService.call('approve', {'request_id': requestId}))
          .ensureSuccess();
      ApiLive.changed({'deals', 'deal_requests', 'notifications'});
    } catch (e, st) {
      _fail('Error approving deal request', e, st);
    }
  }

  static Future<void> reject(int requestId) async {
    try {
      (await DealRequestsApiService.call('reject', {'request_id': requestId}))
          .ensureSuccess();
      ApiLive.changed({'deals', 'deal_requests', 'notifications'});
    } catch (e, st) {
      _fail('Error rejecting deal request', e, st);
    }
  }
}