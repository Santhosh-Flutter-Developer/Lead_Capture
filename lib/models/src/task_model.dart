// ignore_for_file: public_member_api_docs, sort_constructors_first
import '/utils/src/server_clock.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '/constants/constants.dart';
import '/models/models.dart';

class TaskModel {
  final String? uid;
  final int? taskNumber;
  final String taskName;
  final String description;
  final DateTime? deadline;
  final bool deadlineRequired;
  final bool highPriority;
  final bool statusSummaryRequired;
  final List<String> assignees;
  final List<String> createdBy;
  final List<String> observers;
  final List<String> participants;
  final List<String> tags;
  final DateTime? reminder;

  /// Planning (not the real working time): planned window and planned hours
  /// (hours, exact End - Start).
  final DateTime? plannedStartDate;
  final DateTime? plannedEndDate;
  final double? plannedHours;
  final String? project;
  final String? lead;
  final String? subTaskOf;
  bool hasStarted;
  DateTime? startedTime;

  /// Stored workflow status: 'started' | 'inProgress' | 'onHold' | 'completed'.
  /// null for tasks that are pending, or created before this field existed.
  /// `hasStarted` / `completed` stay the source of truth for older code paths
  /// (listings, dashboard, active-task check) and are kept in sync with it.
  String? status;
  bool completed;
  DateTime? completedTime;
  int spentSeconds;

  /// Master status (Creation -> Task Status) shown for this task. null for
  /// older payloads; then the built-in labels are used.
  String? statusLabel;
  int? statusColor;

  /// Deleting a task cancels it (with remarks). Cancelled tasks stay in the
  /// list but are read-only.
  bool isCancelled;
  String? cancelRemarks;

  /// true once the status was moved off the initial one (no cancel after that).
  bool statusHasChanged;
  final List<FileModel> attachments;
  final List<TaskCommentModel> comments;
  final List<TaskHistoryModel> history;
  final UserDataModel taskCreatedBy;
  final DateTime createdAt;
  final DateTime updatedAt;

  TaskModel({
    String? uid,
    this.taskNumber,
    required this.taskName,
    required this.description,
    this.deadline,
    required this.deadlineRequired,
    required this.highPriority,
    required this.statusSummaryRequired,
    required this.assignees,
    required this.createdBy,
    required this.observers,
    required this.participants,
    required this.tags,
    this.reminder,
    this.plannedStartDate,
    this.plannedEndDate,
    this.plannedHours,
    this.project,
    this.lead,
    this.subTaskOf,
    this.hasStarted = false,
    this.startedTime,
    this.status,
    this.completed = false,
    this.completedTime,
    this.spentSeconds = 0,
    this.statusLabel,
    this.statusColor,
    this.isCancelled = false,
    this.cancelRemarks,
    this.statusHasChanged = false,
    this.attachments = const [],
    this.comments = const [],
    this.history = const [],
    required this.taskCreatedBy,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : uid = uid ?? const Uuid().v4(),
       createdAt = createdAt ?? ServerClock.now(),
       updatedAt = updatedAt ?? ServerClock.now();

  static DateTime? _toDateTime(dynamic value) {
    if (value == null) return null;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value.runtimeType.toString().contains('Timestamp')) {
      return (value as dynamic).toDate() as DateTime;
    }
    return null;
  }

  factory TaskModel.fromMap(String uid, Map<String, dynamic> map) {
    return TaskModel(
      uid: uid,
      taskNumber: map['taskNumber'] as int?,
      taskName: map['taskName'] as String,
      description: map['description'] as String,
      deadline: _toDateTime(map['deadline']),
      deadlineRequired: map['deadlineRequired'] as bool,
      highPriority: map['highPriority'] as bool,
      statusSummaryRequired: map['statusSummaryRequired'] as bool,
      assignees: List<String>.from(map['assignees'] ?? []),
      createdBy: List<String>.from(map['createdBy'] ?? []),
      observers: List<String>.from(map['observers'] ?? []),
      participants: List<String>.from(map['participants'] ?? []),
      tags: List<String>.from(map['tags'] ?? []),
      reminder: _toDateTime(map['reminder']),
      plannedStartDate: _toDateTime(map['plannedStartDate']),
      plannedEndDate: _toDateTime(map['plannedEndDate']),
      plannedHours: map['plannedHours'] is num
          ? (map['plannedHours'] as num).toDouble()
          : null,
      project: map['project'] as String?,
      lead: map['lead'] as String?,
      subTaskOf: map['subTaskOf'] as String?,
      hasStarted: map['hasStarted'] as bool? ?? false,
      startedTime: _toDateTime(map['startedTime']),
      status: map['status'] as String?,
      completedTime: _toDateTime(map['completedTime']),
      completed: map['completed'] as bool? ?? false,
      attachments: map['attachments'] != null
          ? List<FileModel>.from(
              (map['attachments'] as List).map((x) => FileModel.fromMap(x)),
            )
          : [],
      comments: map['comments'] != null
          ? List<TaskCommentModel>.from(
              (map['comments'] as List).map((c) => TaskCommentModel.fromMap(c)),
            )
          : [],
      history: map['history'] != null
          ? List<TaskHistoryModel>.from(
              (map['history'] as List).map((h) => TaskHistoryModel.fromMap(h)),
            )
          : [],
      taskCreatedBy:
          map['taskCreatedBy'] != null &&
              map['taskCreatedBy'] is Map<String, dynamic>
          ? UserDataModel.fromMap(map['taskCreatedBy'] as Map<String, dynamic>)
          : UserDataModel.fromEmptyMap(),
      createdAt: _toDateTime(map['createdAt']) ?? ServerClock.now(),
      updatedAt: _toDateTime(map['updatedAt']) ?? ServerClock.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'taskNumber': taskNumber,
      'taskName': taskName,
      'description': description,
      'deadline': deadline?.millisecondsSinceEpoch,
      'deadlineRequired': deadlineRequired,
      'highPriority': highPriority,
      'statusSummaryRequired': statusSummaryRequired,
      'assignees': assignees,
      'createdBy': createdBy,
      'observers': observers,
      'participants': participants,
      'tags': tags,
      'reminder': reminder?.millisecondsSinceEpoch,
      'plannedStartDate': plannedStartDate?.millisecondsSinceEpoch,
      'plannedEndDate': plannedEndDate?.millisecondsSinceEpoch,
      'plannedHours': plannedHours,
      'project': project,
      'lead': lead,
      'subTaskOf': subTaskOf,
      'hasStarted': hasStarted,
      'startedTime': startedTime?.millisecondsSinceEpoch,
      'completedTime': completedTime?.millisecondsSinceEpoch,
      'completed': completed,
      'status': status,
      'taskCreatedBy': taskCreatedBy.toMap(),
      'attachments': attachments.map((e) => e.toMap()).toList(),
      'comments': comments.map((c) => c.toMap()).toList(),
      'history': history.map((h) => h.toMap()).toList(),
      'createdAt': createdAt.millisecondsSinceEpoch,
      'updatedAt': updatedAt.millisecondsSinceEpoch,
    };
  }

  Map<String, dynamic> toUpdateMap() {
    return {
      'taskName': taskName,
      'description': description,
      'deadline': deadline?.millisecondsSinceEpoch,
      'deadlineRequired': deadlineRequired,
      'highPriority': highPriority,
      'statusSummaryRequired': statusSummaryRequired,
      'assignees': assignees,
      'createdBy': createdBy,
      'observers': observers,
      'participants': participants,
      'tags': tags,
      'reminder': reminder?.millisecondsSinceEpoch,
      'project': project,
      'lead': lead,
      'subTaskOf': subTaskOf,
      // NOTE: workflow fields (hasStarted, startedTime, completed,
      // completedTime, status) are intentionally NOT written here. The edit
      // form builds a fresh TaskModel without them, so including them would
      // reset a running/completed task back to "pending" on every edit.
      'taskCreatedBy': taskCreatedBy.toMap(),
      'attachments': attachments.map((e) => e.toMap()).toList(),
      'comments': comments.map((c) => c.toMap()).toList(),
      'history': history.map((h) => h.toMap()).toList(),
      'updatedAt': updatedAt.millisecondsSinceEpoch,
    };
  }

  /// Label to show: Cancelled, the master status name, or the built-in label.
  String get statusText => isCancelled
      ? 'Cancelled'
      : ((statusLabel ?? '').trim().isNotEmpty
            ? statusLabel!.trim()
            : currentStatus.label);

  /// Cancel is allowed only before the status was ever changed.
  bool get canCancel => !isCancelled && !statusHasChanged && !completed;

  /// Effective status, derived from the stored flags (works for legacy tasks).
  TaskStatus get currentStatus {
    if (completed) return TaskStatus.completed;
    if (!hasStarted) return TaskStatus.pending;
    // Same matching as tasks.php normalizeTaskStatus, so custom master keys
    // (e.g. "hold", "on_hold") are not treated as running.
    final key = (status ?? '').replaceAll(RegExp(r'[\s_-]'), '').toLowerCase();
    if (key == 'started' || key == 'start') return TaskStatus.started;
    if (key.contains('hold') || key == 'underreview' || key == 'review') {
      return TaskStatus.onHold;
    }
    // Legacy tasks (no status stored) were shown as "In Progress".
    return TaskStatus.inProgress;
  }

  /// Planned hours = exact difference between [start] and [end] (2 decimals).
  /// null when either is missing or end is not after start.
  static double? plannedHoursFor(DateTime? start, DateTime? end) {
    if (start == null || end == null) return null;
    final secs = end.difference(start).inSeconds;
    if (secs <= 0) return null;
    return (secs / 3600 * 100).round() / 100;
  }

  /// "8h 30m" style text for an hours value.
  static String fmtHours(double? hours) {
    if (hours == null) return '-';
    final mins = (hours * 60).round();
    return '${mins ~/ 60}h ${mins % 60}m';
  }

  int get plannedSeconds => ((plannedHours ?? 0) * 3600).round();

  /// Working time beyond the planned hours (0 when within plan / no plan).
  int get extraSeconds =>
      plannedHours == null || spentSeconds <= plannedSeconds
      ? 0
      : spentSeconds - plannedSeconds;

  double get totalHours {
    if (startedTime == null) return 0;

    final end = completedTime ?? ServerClock.now();
    final minutes = end.difference(startedTime!).inMinutes;

    return minutes / 60;
  }

  String toJson() => json.encode(toMap());

  factory TaskModel.fromJson(String uid, String source) =>
      TaskModel.fromMap(uid, json.decode(source) as Map<String, dynamic>);

  @override
  String toString() {
    return 'TaskModel(uid: $uid, taskName: $taskName, description: $description, deadline: $deadline, deadlineRequired: $deadlineRequired, highPriority: $highPriority, statusSummaryRequired: $statusSummaryRequired, assignees: $assignees, createdBy: $createdBy, observers: $observers, participants: $participants, tags: $tags, reminder: $reminder, project: $project, lead: $lead, subTaskOf: $subTaskOf, comments: hasStarted: $hasStarted, completed: $completed, createdAt: $createdAt, updatedAt: $updatedAt)';
  }

  @override
  bool operator ==(covariant TaskModel other) {
    if (identical(this, other)) return true;

    return other.uid == uid &&
        other.taskName == taskName &&
        other.description == description &&
        other.deadline == deadline &&
        other.deadlineRequired == deadlineRequired &&
        other.highPriority == highPriority &&
        other.statusSummaryRequired == statusSummaryRequired &&
        listEquals(other.assignees, assignees) &&
        listEquals(other.createdBy, createdBy) &&
        listEquals(other.observers, observers) &&
        listEquals(other.participants, participants) &&
        listEquals(other.tags, tags) &&
        other.reminder == reminder &&
        other.project == project &&
        other.lead == lead &&
        other.subTaskOf == subTaskOf &&
        other.hasStarted == hasStarted &&
        other.status == status &&
        other.completed == completed &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt;
  }

  @override
  int get hashCode {
    return uid.hashCode ^
        taskName.hashCode ^
        description.hashCode ^
        deadline.hashCode ^
        deadlineRequired.hashCode ^
        highPriority.hashCode ^
        statusSummaryRequired.hashCode ^
        assignees.hashCode ^
        createdBy.hashCode ^
        observers.hashCode ^
        participants.hashCode ^
        tags.hashCode ^
        reminder.hashCode ^
        project.hashCode ^
        lead.hashCode ^
        subTaskOf.hashCode ^
        hasStarted.hashCode ^
        status.hashCode ^
        completed.hashCode ^
        createdAt.hashCode ^
        updatedAt.hashCode;
  }
}

/// One work session on a task: from start/resume until hold/complete.
/// Written by TaskService into `tasks/{id}/taskTimeLogs`. [endTime] is null
/// while the session is still open.
class TaskTimeLogModel {
  final String userId;
  final DateTime startTime;
  final DateTime? endTime;

  const TaskTimeLogModel({
    required this.userId,
    required this.startTime,
    this.endTime,
  });

  factory TaskTimeLogModel.fromMap(Map<String, dynamic> map) {
    DateTime? ms(dynamic v) =>
        v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
    return TaskTimeLogModel(
      userId: (map['userId'] as String?) ?? '',
      startTime: ms(map['startTime']) ?? ServerClock.now(),
      endTime: ms(map['endTime']),
    );
  }
}

class TaskCommentModel {
  String? uid;
  String userId;
  String comment;
  DateTime timestamp;
  TaskCommentModel({
    this.uid,
    required this.userId,
    required this.comment,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? ServerClock.now();

  TaskCommentModel copyWith({
    String? uid,
    String? userId,
    String? comment,
    DateTime? timestamp,
  }) {
    return TaskCommentModel(
      uid: uid ?? this.uid,
      userId: userId ?? this.userId,
      comment: comment ?? this.comment,
      timestamp: timestamp ?? this.timestamp,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'uid': uid,
      'userId': userId,
      'comment': comment,
      'timestamp': timestamp.millisecondsSinceEpoch,
    };
  }

  factory TaskCommentModel.fromMap(Map<String, dynamic> map) {
    return TaskCommentModel(
      uid: map['uid'] as String?,
      userId: map['userId'] as String,
      comment: map['comment'] as String,
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int),
    );
  }

  String toJson() => json.encode(toMap());

  factory TaskCommentModel.fromJson(String source) =>
      TaskCommentModel.fromMap(json.decode(source) as Map<String, dynamic>);

  @override
  String toString() =>
      'TaskCommentModel(userId: $userId, comment: $comment, timestamp: $timestamp)';

  @override
  bool operator ==(covariant TaskCommentModel other) {
    if (identical(this, other)) return true;

    return other.uid == uid &&
        other.userId == userId &&
        other.comment == comment &&
        other.timestamp == timestamp;
  }

  @override
  int get hashCode => (uid?.hashCode ?? 0) ^ userId.hashCode ^ comment.hashCode ^ timestamp.hashCode;
}

class TaskHistoryModel {
  DateTime timestamp;
  String userId;
  String updateDisposition;
  String? update;
  TaskHistoryModel({
    required this.userId,
    required this.updateDisposition,
    this.update,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? ServerClock.now();

  TaskHistoryModel copyWith({
    DateTime? timestamp,
    String? userId,
    String? updateDisposition,
    String? update,
  }) {
    return TaskHistoryModel(
      timestamp: timestamp ?? this.timestamp,
      userId: userId ?? this.userId,
      updateDisposition: updateDisposition ?? this.updateDisposition,
      update: update ?? this.update,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'timestamp': timestamp.millisecondsSinceEpoch,
      'userId': userId,
      'updateDisposition': updateDisposition,
      'update': update,
    };
  }

  factory TaskHistoryModel.fromMap(Map<String, dynamic> map) {
    return TaskHistoryModel(
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int),
      userId: map['userId'] as String,
      updateDisposition: map['updateDisposition'] as String,
      update: map['update'] != null ? map['update'] as String : null,
    );
  }

  String toJson() => json.encode(toMap());

  factory TaskHistoryModel.fromJson(String source) =>
      TaskHistoryModel.fromMap(json.decode(source) as Map<String, dynamic>);

  @override
  String toString() {
    return 'TaskHistoryModel(timestamp: $timestamp, userId: $userId, updateDisposition: $updateDisposition, update: $update)';
  }

  @override
  bool operator ==(covariant TaskHistoryModel other) {
    if (identical(this, other)) return true;

    return other.timestamp == timestamp &&
        other.userId == userId &&
        other.updateDisposition == updateDisposition &&
        other.update == update;
  }

  @override
  int get hashCode {
    return timestamp.hashCode ^
        userId.hashCode ^
        updateDisposition.hashCode ^
        update.hashCode;
  }
}