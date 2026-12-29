import '/utils/src/server_clock.dart';
import '/constants/constants.dart';
import '/models/models.dart';
import 'dart:convert';
import 'api_attachments.dart';
import 'api_config.dart';
import 'api_mappers.dart';

/// API row -> app model mappers for the CRM modules (leads, deals, …).
/// Built through constructors only (no client-side decrypt).
class CrmMappers {
  CrmMappers._();

  static FileModel file(Map<String, dynamic> a) {
    // Prefer the server-resolved `file_url` (an absolute Cloudflare R2 URL for new
    // uploads); fall back to `file_path` (relative path / legacy upload).
    final rawUrl = [a['file_url'], a['file_path'], a['url']]
        .map(Js.s)
        .firstWhere((v) => v.isNotEmpty, orElse: () => '');
    final url = ApiConfig.resolveFileUrl(rawUrl);
    ApiAttachments.register(url, Js.i(a['id']));
    final ext = Js.s(a['file_extension'] ?? a['extension']);
    return FileModel(
      name: Js.s(a['file_name'] ?? a['name']),
      url: url,
      size: Js.i(a['file_size'] ?? a['size']) ?? 0,
      extension: ext,
      mimeType: Js.s(a['file_type'] ?? a['mime_type']),
      createdAt: Js.dt(a['created_at']),
    );
  }

  static List<FileModel> files(dynamic v) =>
      Js.mapList(v).map(file).toList();

  /// Keys the API needs to (re)link uploaded files to a record.
  static List<int> attachmentIds(List<FileModel> list) =>
      ApiAttachments.idsFor(list.map((f) => f.url));

  static LeadSourceModel _source(Map<String, dynamic> m) {
    final uid = Js.s(m['lead_source_id']);
    if (uid.isEmpty) return LeadSourceModel.fromEmptyMap();
    return LeadSourceModel(
      uid: uid,
      name: Js.s(m['source_name']),
      description: '',
      createdBy: UserDataModel.fromEmptyMap(),
    );
  }

  static LeadModel lead(Map<String, dynamic> m) {
    final createdBy = ApiMappers.createdBy(m);
    final followUp = Js.s(m['follow_up']);
    final deal = Js.m(m['deal']);
    return LeadModel(
      uid: Js.s(m['uid']),
      leadNumber: Js.i(m['lead_number']),
      salutation: Js.s(m['salutation']).isEmpty ? null : Js.s(m['salutation']),
      leadName: Js.s(m['lead_name']),
      leadEmail: Js.s(m['lead_email']),
      leadSource: _source(m),
      leadCategory: Js.s(m['lead_category_id']),
      leadPriority: Js.s(m['lead_priority_id']),
      leadValue: Js.d(m['lead_value']),
      leadStatus: Js.s(m['lead_status_id']),
      attachments: files(m['attachments']),
      notes: Js.s(m['notes']),
      companyName: Js.opt(m['company_name']),
      clientName: Js.opt(m['client_name']),
      clientMobile: Js.opt(m['client_mobile']),
      createdBy: createdBy,
      workflow: {
        if (createdBy.uid.isNotEmpty) createdBy.uid,
        if (followUp.isNotEmpty) followUp,
      }.toList(),
      clientId: Js.opt(m['client_id']),
      dealId: deal.isEmpty ? null : Js.opt(deal['uid']),
      projectName: Js.opt(m['project_name']),
      projectDescription: Js.opt(m['project_description']),
      followUp: followUp.isEmpty ? null : followUp,
      leadsConverted: Js.b(m['leads_converted']),
      createdAt: Js.dt(m['created_at']),
      updatedAt: Js.dt(m['updated_at']),
    );
  }

  static LeadCommentModel leadComment(Map<String, dynamic> m) => LeadCommentModel(
        uid: Js.s(m['uid']),
        userId: Js.s(m['user_uid']),
        comment: Js.s(m['comment']),
        createdBy: UserDataModel(
          uid: Js.s(m['user_uid']),
          name: Js.s(m['user_name']),
          profilePic: ApiConfig.resolveFileUrl(Js.opt(m['user_photo'])),
          userType: UserType.employee,
        ),
        timestamp: Js.dt(m['created_at']),
      );

  static LeadHistoryModel leadHistory(Map<String, dynamic> m) => LeadHistoryModel(
        userId: Js.s(m['user_name']),
        updateDisposition: Js.s(m['action']),
        update: Js.opt(m['description']),
        timestamp: Js.dt(m['date_time']),
      );

  static LeadActivityModel leadActivity(Map<String, dynamic> m) {
    final ms = int.tryParse('${m['scheduled_at'] ?? ''}');
    final typeName = Js.s(m['type'], 'meeting');
    return LeadActivityModel(
      uid: Js.s(m['uid']),
      title: Js.s(m['title']),
      description: Js.s(m['description']),
      type: LeadActivityType.values.firstWhere(
        (t) => t.name == typeName,
        orElse: () => LeadActivityType.values.first,
      ),
      scheduledAt: ms != null
          ? DateTime.fromMillisecondsSinceEpoch(ms)
          : (Js.dt(m['scheduled_at']) ?? ServerClock.now()),
      createdBy: Js.s(m['created_by']),
      createdAt: Js.dt(m['created_at']) ?? ServerClock.now(),
      completed: Js.b(m['completed']),
    );
  }

  static DealModel deal(Map<String, dynamic> m) {
    final createdBy = ApiMappers.createdBy(m);
    final followUp = Js.s(m['follow_up']);
    final leadId = Js.s(m['lead_id']);
    return DealModel(
      uid: Js.s(m['uid']),
      dealNumber: Js.i(m['deal_number']),
      salutation: Js.opt(m['salutation']),
      dealName: Js.s(m['deal_name']),
      dealEmail: Js.s(m['deal_email']),
      dealValue: Js.d(m['deal_value']),
      allowFollowUp: Js.b(m['allow_follow_up']),
      dealStatus: Js.opt(m['deal_status_id']),
      attachments: files(m['attachments']),
      notes: Js.s(m['notes']),
      companyName: Js.opt(m['company_name']),
      clientName: Js.opt(m['client_name']),
      clientMobile: Js.opt(m['client_mobile']),
      createdBy: createdBy,
      workFlow: {
        if (createdBy.uid.isNotEmpty) createdBy.uid,
        if (followUp.isNotEmpty) followUp,
      }.toList(),
      clientId: Js.opt(m['client_id']),
      isLocked: Js.b(m['is_locked']),
      lastRequestStatus: Js.opt(m['last_request_status']),
      lastRequestRemarks: Js.opt(m['last_request_remarks']),
      lastRequestUsedAt: Js.opt(m['last_request_used_at']),
      projectName: Js.opt(m['project_name']),
      projectDescription: Js.opt(m['project_description']),
      followUp: followUp.isEmpty ? null : followUp,
      leadId: leadId.isEmpty ? null : leadId,
      createdAt: Js.dt(m['created_at']),
      updatedAt: Js.dt(m['updated_at']),
    );
  }

  static DealCommentModel dealComment(Map<String, dynamic> m) => DealCommentModel(
        uid: Js.s(m['uid']),
        userId: Js.s(m['user_uid']),
        comment: Js.s(m['comment']),
        createdBy: UserDataModel(
          uid: Js.s(m['user_uid']),
          name: Js.s(m['user_name']),
          profilePic: ApiConfig.resolveFileUrl(Js.opt(m['user_photo'])),
          userType: UserType.employee,
        ),
        timestamp: Js.dt(m['created_at']),
      );

  static DealHistoryModel dealHistory(Map<String, dynamic> m) => DealHistoryModel(
        userId: Js.s(m['user_name']),
        updateDisposition: Js.s(m['action']),
        update: Js.opt(m['description']),
        timestamp: Js.dt(m['date_time']),
      );

  static DealActivityModel dealActivity(Map<String, dynamic> m) {
    final ms = int.tryParse('${m['scheduled_at'] ?? ''}');
    final typeName = Js.s(m['type'], 'meeting');
    return DealActivityModel(
      uid: Js.s(m['uid']),
      title: Js.s(m['title']),
      description: Js.s(m['description']),
      type: DealActivityType.values.firstWhere(
        (t) => t.name == typeName,
        orElse: () => DealActivityType.values.first,
      ),
      scheduledAt: ms != null
          ? DateTime.fromMillisecondsSinceEpoch(ms)
          : (Js.dt(m['scheduled_at']) ?? ServerClock.now()),
      createdBy: Js.s(m['created_by']),
      createdAt: Js.dt(m['created_at']) ?? ServerClock.now(),
      completed: Js.b(m['completed']),
    );
  }

  // ── locations: server stores plain names (no numeric ids) ──
  static RegionModel? country(dynamic n) => Js.s(n).isEmpty
      ? null
      : RegionModel(id: 0, currencySymbol: '', name: Js.s(n), emoji: '');
  static StateModel? stateOf(dynamic n) =>
      Js.s(n).isEmpty ? null : StateModel(id: 0, name: Js.s(n), type: '');
  static DistrictModel? district(dynamic n) =>
      Js.s(n).isEmpty ? null : DistrictModel(id: 0, name: Js.s(n));
  static CityModel? city(dynamic n) =>
      Js.s(n).isEmpty ? null : CityModel(id: 0, name: Js.s(n));

  static ClientModel client(Map<String, dynamic> m) => ClientModel(
        uid: Js.s(m['uid']),
        clientName: Js.s(m['contact_name']),
        email: Js.s(m['email']),
        mobileNumber: Js.s(m['mobile_number']),
        companyName: Js.s(m['company_name']),
        gstVatNumber: Js.opt(m['gst_vat_number']),
        officePhoneNo: Js.opt(m['office_phone_no']),
        country: country(m['country']),
        state: stateOf(m['state']),
        district: district(m['district']),
        city: city(m['city']),
        postalCode: Js.opt(m['postal_code']),
        companyAddress: Js.opt(m['company_address']),
        shippingAddress: Js.opt(m['shipping_address']),
        notes: Js.opt(m['notes']),
        isActive: true,
        isCompany: true,
        clientCategoryId: Js.opt(m['client_category_id']),
        clientCategoryName: Js.opt(m['category_name']),
        createdBy: ApiMappers.createdBy(m),
        createdAt: Js.dt(m['created_at']),
        updatedAt: Js.dt(m['updated_at']),
      );

  static MasterCompanyModel masterCompany(Map<String, dynamic> m) => MasterCompanyModel(
        uid: Js.s(m['uid']),
        companyName: Js.s(m['company_name']),
        logoUrl: Js.s(m['logo_url']).isEmpty ? null : ApiConfig.resolveFileUrl(Js.s(m['logo_url'])),
        gstVatNumber: Js.opt(m['gst_vat_number']),
        contactName: Js.s(m['contact_name']),
        mobileNumber: Js.s(m['mobile_number']),
        email: Js.opt(m['email']),
        companyAddress: Js.opt(m['company_address']),
        country: country(m['country']),
        state: stateOf(m['state']),
        district: district(m['district']),
        city: city(m['city']),
        postalCode: Js.opt(m['postal_code']),
        createdBy: ApiMappers.createdBy(m),
        createdAt: Js.dt(m['created_at']),
        updatedAt: Js.dt(m['updated_at']),
      );

  static DateTime? _ts(dynamic v) {
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    return Js.dt(v);
  }

  static TaskModel task(Map<String, dynamic> m) {
    final createdByUid = Js.s(m['created_by']);
    final status = Js.opt(m['status']);
    return TaskModel(
      uid: Js.s(m['uid']),
      taskNumber: Js.i(m['task_number']),
      taskName: Js.s(m['task_name']),
      description: Js.s(m['description']),
      deadline: Js.dt(m['deadline']),
      deadlineRequired: Js.b(m['deadline_required']),
      highPriority: Js.b(m['high_priority']),
      statusSummaryRequired: Js.b(m['status_summary_required']),
      assignees: Js.strList(m['assignees_list'] ?? m['assignees']),
      createdBy: createdByUid.isEmpty ? [] : [createdByUid],
      observers: Js.strList(m['observers_list'] ?? m['observers']),
      participants: Js.strList(m['participants_list'] ?? m['participants']),
      tags: Js.strList(m['tags_list'] ?? m['tags']),
      reminder: Js.dt(m['reminder']),
      plannedStartDate: Js.dt(m['planned_start_date']),
      plannedEndDate: Js.dt(m['planned_end_date']),
      // Exact End - Start (the server still stores the old 8h/day value
      // until the backend formula is changed); falls back to the stored one.
      plannedHours: TaskModel.plannedHoursFor(
            Js.dt(m['planned_start_date']),
            Js.dt(m['planned_end_date']),
          ) ??
          ((m['planned_hours'] == null ||
                  '${m['planned_hours']}'.trim().isEmpty)
              ? null
              : Js.d(m['planned_hours'])),
      project: Js.opt(m['project']),
      lead: Js.opt(m['lead']),
      subTaskOf: Js.opt(m['sub_task_of']),
      // tasks.php stores has_started = 0 for On Hold (it only sets 1 for
      // started / inProgress / completed), which made held tasks reload as
      // "Pending". A task that has a started time or an active status is started.
      hasStarted: Js.b(m['has_started']) ||
          const {'started', 'inprogress', 'onhold'}
              .contains(Js.s(m['status']).replaceAll(RegExp(r'[\s_-]'), '').toLowerCase()) ||
          (Js.dt(m['started_time']) != null && !Js.b(m['completed']) && status == null),
      startedTime: Js.dt(m['started_time']),
      status: status,
      completed: Js.b(m['completed']),
      completedTime: Js.dt(m['completed_time']),
      spentSeconds: Js.i(m['spent_seconds']) ?? 0,
      statusLabel: Js.opt(m['status_label']),
      statusColor: Js.opt(m['status_color']) == null
          ? null
          : ApiMappers.colorFromServer(m['status_color']),
      isCancelled: Js.b(m['is_cancelled']),
      cancelRemarks: Js.opt(m['cancel_remarks']),
      statusHasChanged: Js.b(m['status_has_changed']),
      attachments: files(m['attachments']),
      taskCreatedBy: UserDataModel(
        uid: createdByUid,
        name: Js.s(m['created_by_name']),
        userType: UserType.employee,
      ),
      createdAt: Js.dt(m['created_at']),
      updatedAt: Js.dt(m['updated_at']),
    );
  }

  static TaskCommentModel taskComment(Map<String, dynamic> m) => TaskCommentModel(
        uid: Js.opt(m['uid'] ?? m['comment_uid'] ?? m['id']),
        userId: Js.s(m['user_uid']),
        comment: Js.s(m['comment']),
        timestamp: Js.dt(m['created_at']),
      );

  /// Handles both shapes the server sends: raw time-log rows (`start_time` /
  /// `end_time` in epoch ms, end null while open) and the computed `sessions`
  /// of tasks.php / tickets.php (`start_ms` / `end_ms`, `live: true` while the
  /// timer is running; its end_ms is just "now", so it is treated as open).
  static TaskTimeLogModel taskTimeLog(Map<String, dynamic> m) {
    final live = Js.b(m['live']);
    return TaskTimeLogModel(
      userId: Js.s(m['user_uid']),
      startTime:
          _ts(m['start_ms'] ?? m['start_time'] ?? m['started_at'] ?? m['start']) ??
              ServerClock.now(),
      endTime: live
          ? null
          : _ts(m['end_ms'] ?? m['end_time'] ?? m['ended_at'] ?? m['end']),
    );
  }

  /// The server writes raw record ids into the activity text, e.g.
  /// "Added comment to ticket tkt_7413d8f5ac533934" or
  /// "... status changed from A to B (task_da0da918861e22ff)".
  /// Those ids mean nothing to the user, so they are removed / reworded here
  /// (display only - the API and the stored log are untouched).
  static String? _cleanHistoryText(String? text) {
    if (text == null) return null;
    var t = text.trim();
    // "Added comment to task task_xxx"  ->  "Added a comment on this task"
    t = t.replaceAllMapped(
      RegExp(r'^Added comment to (task|ticket)\s+\S+\s*$', caseSensitive: false),
      (m) => 'Added a comment on this ${m[1]!.toLowerCase()}',
    );
    // "(task_xxx)" / "(tkt_xxx)" suffixes.
    t = t.replaceAll(
      RegExp(r'\s*\(\s*(?:task|tkt|ticket)_[A-Za-z0-9]+\s*\)', caseSensitive: false),
      '',
    );
    // Any id still left in the sentence.
    t = t.replaceAll(RegExp(r'\b(?:task|tkt)_[A-Za-z0-9]{6,}\b'), '');
    t = t.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    return t.isEmpty ? null : t;
  }

  /// activity_history rows (activity_logs joined with the user) of
  /// tasks.php / tickets.php `get`.
  static TaskHistoryModel taskHistory(Map<String, dynamic> m) => TaskHistoryModel(
        userId: Js.s(m['user_uid']),
        updateDisposition: Js.s(m['action']),
        update: _cleanHistoryText(Js.opt(m['details'] ?? m['description'])),
        timestamp: Js.dt(m['date_time'] ?? m['created_at']),
      );

  static TicketHistoryModel ticketHistory(Map<String, dynamic> m) => TicketHistoryModel(
        userId: Js.s(m['user_uid']),
        updateDisposition: Js.s(m['action']),
        update: _cleanHistoryText(Js.opt(m['details'] ?? m['description'])),
        timestamp: Js.dt(m['date_time'] ?? m['created_at']),
      );

  /// Same matching as tickets.php normalizeTicketStatus, so custom master
  /// keys (e.g. "ticket_progress", "hold") drive the timer like on the web.
  static TicketStatus _ticketStatus(dynamic v) {
    final k = Js.s(v).replaceAll(RegExp(r'[\s_-]'), '').toLowerCase();
    if (k == 'customerresponse') return TicketStatus.pendingCustomerResponse;
    if (const {'working', 'doing'}.contains(k)) return TicketStatus.inProgress;
    for (final e in TicketStatus.values) {
      if (e.name.toLowerCase() == k) return e;
    }
    if (k.contains('hold')) return TicketStatus.onHold;
    if (k.contains('progress')) return TicketStatus.inProgress;
    return TicketStatus.open;
  }

  static T _enumByName<T extends Enum>(List<T> values, dynamic v, T fallback, [String Function(T)? label]) {
    final t = Js.s(v).replaceAll(RegExp(r'[\s_-]'), '').toLowerCase();
    for (final e in values) {
      if (e.name.toLowerCase() == t) return e;
      if (label != null && label(e).replaceAll(RegExp(r'[\s_-]'), '').toLowerCase() == t) return e;
    }
    return fallback;
  }

  static TicketCategory ticketCategory(dynamic v) =>
      _enumByName(TicketCategory.values, v, TicketCategory.technicalSupport, (e) => e.label);

  static CustomerTicketModel ticket(Map<String, dynamic> m) {
    final createdByUid = Js.s(m['created_by']);
    return CustomerTicketModel(
      uid: Js.s(m['uid']),
      ticketNumber: Js.i(m['ticket_number']),
      masterClientId: Js.opt(m['master_client_id']),
      clientName: Js.s(m['display_client_name'] ?? m['client_name']),
      clientCompanyName: Js.opt(m['client_company_name']),
      modeOfContact: _enumByName(TicketModeOfContact.values, m['mode_of_contact'], TicketModeOfContact.mail),
      ticketTitle: Js.s(m['ticket_title']),
      ticketDescription: Js.s(m['ticket_description']),
      assignTo: Js.strList(m['assign_list'] ?? m['assign_to']),
      participants: Js.strList(m['participants_list'] ?? m['participants']),
      observers: Js.strList(m['observers_list'] ?? m['observers']),
      createdBy: createdByUid.isEmpty ? [] : [createdByUid],
      attachments: files(m['attachments']),
      priorityLevel: _enumByName(TicketPriority.values, m['priority_level'] ?? m['priority'], TicketPriority.medium),
      deadline: Js.dt(m['deadline']),
      reminder: Js.dt(m['reminder']),
      plannedStartDate: Js.dt(m['planned_start_date']),
      plannedEndDate: Js.dt(m['planned_end_date']),
      // Exact End - Start (the server still stores the old 8h/day value
      // until the backend formula is changed); falls back to the stored one.
      plannedHours: TaskModel.plannedHoursFor(
            Js.dt(m['planned_start_date']),
            Js.dt(m['planned_end_date']),
          ) ??
          ((m['planned_hours'] == null ||
                  '${m['planned_hours']}'.trim().isEmpty)
              ? null
              : Js.d(m['planned_hours'])),
      startedTime: Js.dt(m['started_time']),
      completedTime: Js.dt(m['completed_time']),
      spentSeconds: Js.i(m['spent_seconds']) ?? 0,
      category: ticketCategory(m['category']),
      status: _ticketStatus(m['status']),
      statusKey: Js.opt(m['status']),
      statusLabel: Js.opt(m['status_label']),
      statusColor: Js.opt(m['status_color']) == null
          ? null
          : ApiMappers.colorFromServer(m['status_color']),
      isCancelled: Js.b(m['is_cancelled']),
      cancelRemarks: Js.opt(m['cancel_remarks']),
      statusHasChanged: Js.b(m['status_has_changed']),
      ticketCreatedBy: UserDataModel(
        uid: createdByUid,
        name: Js.s(m['created_by_name']),
        userType: UserType.employee,
      ),
      createdAt: Js.dt(m['created_at']),
      updatedAt: Js.dt(m['updated_at']),
      project: Js.opt(m['project']),
      task: Js.opt(m['task']),
    );
  }

  static TicketCommentModel ticketComment(Map<String, dynamic> m) => TicketCommentModel(
        uid: Js.opt(m['uid'] ?? m['comment_uid'] ?? m['id']),
        userId: Js.s(m['user_uid']),
        comment: Js.s(m['comment']),
        timestamp: Js.dt(m['created_at']),
      );

  static ProjectModel project(Map<String, dynamic> m) => ProjectModel(
        uid: Js.s(m['uid']),
        projectName: Js.s(m['project_name']),
        projectDescription: Js.s(m['project_description']),
        projectOwner: Js.s(m['project_owner']),
        teamLead: Js.s(m['team_lead']),
        projectOwnerName: Js.s(m['owner_name']),
        teamLeadName: Js.s(m['lead_name']),
        members: Js.strList(m['members_list'] ?? m['members']),
        client: Js.opt(m['client_name']),
        clientId: Js.opt(m['client_id']),
        dealId: Js.opt(m['deal_id']),
        projectCode: Js.opt(m['project_code']),
        category: Js.opt(m['category']),
        startDate: Js.dt(m['start_date']),
        endDate: Js.dt(m['end_date']),
        deadline: Js.dt(m['deadline']),
        totalHours: (m['total_hours'] == null || '${m['total_hours']}'.trim().isEmpty)
            ? null
            : Js.d(m['total_hours']),
        tags: Js.opt(m['tags']),
        createdBy: ApiMappers.createdBy(m),
        createdAt: Js.dt(m['created_at']),
        updatedAt: Js.dt(m['updated_at']),
      );

  static ProjectUpdationModel updation(Map<String, dynamic> m) {
    final assignee = Js.s(m['assignee_id']);
    return ProjectUpdationModel(
      uid: Js.s(m['uid']),
      updationNumber: Js.i(m['updation_number']),
      projectId: Js.s(m['project_id']),
      projectName: Js.s(m['project_name']),
      clientId: Js.opt(m['client_id']),
      companyName: Js.opt(m['company_name']),
      contactName: Js.opt(m['contact_name']),
      contactMobile: Js.opt(m['contact_mobile']),
      title: Js.s(m['title']),
      description: Js.s(m['description']),
      requestedDate: Js.dt(m['requested_date']) ?? ServerClock.now(),
      status: UpdationStatusX.fromName(Js.s(m['status'])),
      value: Js.d(m['value']),
      deadline: Js.dt(m['deadline']),
      assigneeId: assignee.isEmpty ? null : assignee,
      assigneeName: Js.opt(m['assignee_name']),
      attachments: files(m['attachments']),
      notes: Js.s(m['notes']),
      followUp: assignee.isEmpty ? null : assignee,
      createdBy: ApiMappers.createdBy(m),
      createdAt: Js.dt(m['created_at']),
      updatedAt: Js.dt(m['updated_at']),
      isCancelled: Js.b(m['is_cancelled']) || Js.s(m['status']).toLowerCase() == 'cancelled',
      cancelRemarks: Js.s(m['cancel_remarks']),
    );
  }

  static PaymentModel payment(Map<String, dynamic> m) => PaymentModel(
        uid: Js.s(m['uid']),
        clientId: Js.s(m['client_id']),
        clientLabel: Js.s(m['client_label']),
        projectId: Js.s(m['project_id']),
        projectName: Js.s(m['project_name']),
        dealValue: Js.d(m['deal_value']),
        companyId: Js.s(m['master_company_id']),
        companyName: Js.s(m['master_company_name']),
        allocatedValue: Js.d(m['allocated_value']),
        paymentMode: Js.s(m['payment_mode']),
        upiNumber: Js.opt(m['upi_number']),
        updationId: Js.opt(m['updation_id']),
        updationLabel: Js.opt(m['updation_label']),
        updationValue: Js.d(m['updation_value']),
        attachments: files(m['attachments']),
        createdBy: ApiMappers.createdBy(m),
        createdAt: Js.dt(m['created_at']),
        updatedAt: Js.dt(m['updated_at']),
      );

  static NotificationModel notification(Map<String, dynamic> m, {String? myUid}) {
    final typeName = Js.s(m['type']).toLowerCase();
    NotificationType? type;
    for (final t in NotificationType.values) {
      if (t.name.toLowerCase() == typeName) type = t;
    }
    var payload = <String, dynamic>{};
    final raw = m['payload'];
    if (raw is Map) {
      payload = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.trim().startsWith('{')) {
      try {
        payload = Map<String, dynamic>.from(jsonDecode(raw));
      } catch (_) {}
    }
    // Keep the server's original type name when it is not in the enum
    // (e.g. "event"), so taps can still be routed to the right page.
    if (type == null && typeName.isNotEmpty) {
      payload.putIfAbsent('rawType', () => typeName);
    }
    final recipient = Js.s(m['recipient_uid']);
    return NotificationModel(
      uid: Js.s(m['uid']),
      title: Js.s(m['title']),
      body: Js.s(m['body']),
      type: type ?? NotificationType.info,
      createdAt: Js.dt(m['created_at']),
      toUids: recipient.isEmpty || recipient == 'all' ? [] : [recipient],
      readBy: Js.b(m['is_read']) && myUid != null ? [myUid] : [],
      senderId: Js.opt(m['sender_uid']),
      payload: payload,
    );
  }

  static EventModel event(Map<String, dynamic> m) {
    final start = Js.dt(m['start_date_time']) ?? ServerClock.now();
    final rt = Js.s(m['repeat_type'], 'none');
    return EventModel(
      uid: Js.s(m['uid']),
      eventName: Js.s(m['title']),
      eventDateTime: start,
      eventEndDateTime: Js.dt(m['end_date_time']) ?? start.add(const Duration(hours: 1)),
      eventDescription: Js.s(m['description']),
      eventRepeatType: EventRepeatType.values.firstWhere(
        (e) => e.name == rt,
        orElse: () => EventRepeatType.none,
      ),
      eventAttendes: Js.strList(m['assignees_list'] ?? m['assignees']),
      createdBy: UserDataModel(
        uid: Js.s(m['created_by']),
        name: Js.s(m['created_by_name']),
        userType: UserType.employee,
      ),
      createdAt: Js.dt(m['created_at']),
      updatedAt: Js.dt(m['updated_at']),
    );
  }
}