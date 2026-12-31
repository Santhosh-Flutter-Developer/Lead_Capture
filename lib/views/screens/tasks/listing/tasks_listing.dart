import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:iconsax/iconsax.dart';
import 'package:provider/provider.dart';
import '/constants/constants.dart';
import '/models/models.dart';
import '/theme/theme.dart';
import '/utils/utils.dart';
import '/views/views.dart';
import '/services/services.dart';
import 'bloc/tasks_bloc.dart';

const String _pageTitle = "Tasks";
const double _wideBreakpoint = 1000;

/// Which task date the "Date Range" filter applies to.
enum _DateBasis { created, deadline }

class TasksListing extends StatelessWidget {
  const TasksListing({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => TaskBloc()..add(StreamTasks()),
      child: const TaskListView(),
    );
  }
}

class TaskListView extends StatelessWidget {
  const TaskListView({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => PaginatedDataController<TaskModel>(
        // Task No descending (latest created first) by default (column 0).
        initialSortColumnIndex: 0,
        initialSortAscending: false,
        filterLogic: (task, query) {
          final q = query.trim().toLowerCase();
          if (q.isEmpty) return true;
          // Task No: "4", "#4" (also finds 14, 24...)
          final numberQuery = q.startsWith('#') ? q.substring(1).trim() : q;
          final number = task.taskNumber?.toString();
          if (number != null &&
              numberQuery.isNotEmpty &&
              number.contains(numberQuery)) {
            return true;
          }
          return task.taskName.toLowerCase().contains(q) ||
              (task.tags.map((e) => e.toLowerCase()).contains(q));
        },
        // Column indexes follow the DataTable columns:
        // 0 Task No, 1 Name, 2 Project, 3 Project Lead, 4 Active, 5 Deadline.
        sortLogic: (a, b, col, asc) {
          int compare;
          switch (col) {
            case 0: // Task No (newest first when descending)
              compare = (a.taskNumber ?? -1).compareTo(b.taskNumber ?? -1);
              break;
            case 1: // Name
              compare = a.taskName.toLowerCase().compareTo(
                b.taskName.toLowerCase(),
              );
              break;
            case 5: // Created Date
              compare = a.createdAt.compareTo(b.createdAt);
              break;
            case 12: // Deadline (tasks without a deadline go last)
              compare = (a.deadline ?? DateTime(9999)).compareTo(
                b.deadline ?? DateTime(9999),
              );
              break;
            default:
              compare = 0;
          }
          // Stable, predictable order when the main key is equal.
          if (compare == 0) {
            compare = a.createdAt.compareTo(b.createdAt);
          }
          if (compare == 0) {
            compare = (a.taskNumber ?? -1).compareTo(b.taskNumber ?? -1);
          }
          return asc ? compare : -compare;
        },
        getItemId: (task) => task.uid ?? '',
      ),
      child: const TaskListingView(),
    );
  }
}

class TaskListingView extends StatefulWidget {
  const TaskListingView({super.key});

  @override
  State<TaskListingView> createState() => _TaskListingViewState();
}

class _TaskListingViewState extends State<TaskListingView> {
  late final ColumnPrefs _cols = ColumnPrefs(
    'tasks',
    const [
      'Task No', 'Name', 'Project', 'Project Lead', 'Active',
      'Created Date', 'Planned Start', 'Planned End', 'Planned Hours',
      'Working Start', 'Working End', 'Working Hours', 'Extra Hours',
      'Deadline', 'Created By', 'Assignee', 'Action',
    ],
    fixed: const {'Action'},
    exportAliases: const {'Task Name': 'Name', 'Status': 'Active'},
  );
  final List<TaskModel> _selectedTasks = [];
  PermissionModel? permissions;
  bool _permissionsLoaded = false;
  bool _exporting = false;
  String _selectedView = 'Grid';
  String? _currentUid;
  bool _isAdmin = false;
  final ScrollController _hScrollController = ScrollController();
  final ScrollController _vScrollController = ScrollController();

  // ---------------------------------------------------------------------
  // Filters: Status, Assignee, Created By, Date range (created / deadline)
  // ---------------------------------------------------------------------
  String? _fStatus; // status label (master name or Cancelled)
  String? _fAssigneeUid;
  String? _fAssigneeName;
  String? _fCreatedByUid;
  String? _fCreatedByName;
  DateTimeRange? _fDate;
  _DateBasis _dateBasis = _DateBasis.created;
  String? _fProjectUid;
  String? _fProjectName;
  String? _fLeadUid;
  String? _fLeadName;
  // Bumped by "Clear filters" so the dropdowns rebuild with no selection.
  int _filterEpoch = 0;

  // Option lists are rebuilt only when the task list itself changes, so the
  // dropdowns keep their state across unrelated rebuilds.
  List<TaskModel>? _optionsSource;
  Map<String, String> _assigneeOpts = {}; // display name -> uid
  Map<String, String> _creatorOpts = {}; // display name -> uid
  List<String> _assigneeItems = const [];
  List<String> _creatorItems = const [];
  Map<String, String> _projectOpts = {}; // display name -> uid
  Map<String, String> _leadOpts = {}; // display name -> uid
  List<String> _projectItems = const [];
  List<String> _leadItems = const [];

  // Lookups used by the Project column and the Project / Lead filters.
  Map<String, String> _projectNames = {}; // project uid -> name
  Map<String, String> _legacyLeadNames = {}; // old CRM lead uid -> name
  Map<String, String> _projectLeads = {}; // project uid -> Project Lead uid

  // Status filter options come from the Task Status master (+ Cancelled).
  // Built-in labels are the fallback until / unless the master loads.
  List<String> _statusItems = [
    for (final s in TaskStatus.values) s.label,
    'Cancelled',
  ];

  Future<void> _loadStatusOptions() async {
    try {
      final l = await TaskService.getStatuses();
      if (!mounted || l.isEmpty) return;
      setState(() => _statusItems = [...l.map((e) => e.name), 'Cancelled']);
    } catch (_) {}
  }

  int get _activeFilterCount =>
      (_fStatus != null ? 1 : 0) +
      (_fAssigneeUid != null ? 1 : 0) +
      (_fCreatedByUid != null ? 1 : 0) +
      (_fProjectUid != null ? 1 : 0) +
      (_fLeadUid != null ? 1 : 0) +
      (_fDate != null ? 1 : 0);

  bool get _hasActiveFilters => _activeFilterCount > 0;

  /// Same rule the "Created By" column uses to decide who to show.
  static List<String> _creatorUids(TaskModel t) =>
      t.taskCreatedBy.uid.isNotEmpty ? [t.taskCreatedBy.uid] : t.createdBy;

  bool _matchesFilters(TaskModel t) {
    if (_fStatus != null &&
        t.statusText.toLowerCase() != _fStatus!.toLowerCase()) {
      return false;
    }
    if (_fAssigneeUid != null && !t.assignees.contains(_fAssigneeUid)) {
      return false;
    }
    if (_fCreatedByUid != null && !_creatorUids(t).contains(_fCreatedByUid)) {
      return false;
    }
    if (_fProjectUid != null && t.project != _fProjectUid) return false;
    if (_fLeadUid != null && _taskLeadUid(t) != _fLeadUid) return false;
    final range = _fDate;
    if (range != null) {
      final d = _dateBasis == _DateBasis.created ? t.createdAt : t.deadline;
      if (!dateInRange(d, range)) return false; // no deadline => not in range
    }
    return true;
  }

  /// Builds "display name -> uid" maps for the Assignee / Created By
  /// dropdowns from the tasks currently loaded.
  void _buildUserOptions(List<TaskModel> tasks) {
    if (identical(tasks, _optionsSource)) return;
    _optionsSource = tasks;

    final assignees = <String, String>{}; // uid -> name
    final creators = <String, String>{};
    for (final t in tasks) {
      for (final uid in t.assignees) {
        final name = CacheService.getUserByUid(uid)?.name ?? '';
        if (name.isNotEmpty) assignees[uid] = name;
      }
      for (final uid in _creatorUids(t)) {
        final name = uid == t.taskCreatedBy.uid
            ? t.taskCreatedBy.name
            : (CacheService.getUserByUid(uid)?.name ?? '');
        if (name.isNotEmpty) creators[uid] = name;
      }
    }
    final projects = <String, String>{}; // uid -> name
    final leads = <String, String>{};
    for (final t in tasks) {
      final pid = t.project;
      if (pid != null && pid.isNotEmpty) {
        final name = _projectNames[pid] ?? '';
        if (name.isNotEmpty) projects[pid] = name;
      }
      final lid = _taskLeadUid(t);
      if (lid.isNotEmpty) {
        final name = _leadName(lid);
        if (name.isNotEmpty) leads[lid] = name;
      }
    }
    // Every project is selectable, even one that has no tasks yet.
    _projectNames.forEach((pid, name) {
      if (name.isNotEmpty) projects[pid] = name;
    });
    // Like the Projects page: every Project Lead is selectable.
    for (final lid in _projectLeads.values) {
      if (lid.isEmpty) continue;
      final name = _leadName(lid);
      if (name.isNotEmpty) leads[lid] = name;
    }
    _projectOpts = _nameToUid(projects);
    _leadOpts = _nameToUid(leads);
    _projectItems = _projectOpts.keys.toList();
    _leadItems = _leadOpts.keys.toList();

    _assigneeOpts = _nameToUid(assignees);
    _creatorOpts = _nameToUid(creators);
    _assigneeItems = _assigneeOpts.keys.toList();
    _creatorItems = _creatorOpts.keys.toList();
  }

  /// Lead = Project Lead (an employee/user). Older tasks may still hold a
  /// CRM lead id, so fall back to that name.
  String _leadName(String uid) =>
      CacheService.getUserByUid(uid)?.name ?? _legacyLeadNames[uid] ?? '';

  /// Project Lead of a task = the lead of its project. Falls back to the
  /// lead saved on the task itself (older tasks without a project).
  String _taskLeadUid(TaskModel t) {
    final pid = t.project;
    if (pid != null && pid.isNotEmpty) {
      final owner = _projectLeads[pid] ?? '';
      if (owner.isNotEmpty) return owner;
    }
    return t.lead ?? '';
  }

  String _projectName(String? uid) =>
      uid == null || uid.isEmpty ? '' : (_projectNames[uid] ?? '');

  /// uid->name  ==>  name->uid, sorted A-Z. Two people with the same name get
  /// a "(2)" suffix so picking one can never silently match the other.
  static Map<String, String> _nameToUid(Map<String, String> uidToName) {
    final entries = uidToName.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final out = <String, String>{};
    for (final e in entries) {
      var label = e.value;
      var n = 2;
      while (out.containsKey(label)) {
        label = '${e.value} ($n)';
        n++;
      }
      out[label] = e.key;
    }
    return out;
  }

  /// Re-applies the filters. Selection is cleared because rows that were
  /// ticked may no longer be visible (and must not be bulk-deleted unseen).
  void _applyFilters(PaginatedDataController<TaskModel> c) {
    _selectedTasks.clear();
    c.clearSelection();
    c.setFilter(_hasActiveFilters ? _matchesFilters : null);
  }

  void _clearFilters(PaginatedDataController<TaskModel> c) {
    setState(() {
      _fStatus = null;
      _fAssigneeUid = _fAssigneeName = null;
      _fCreatedByUid = _fCreatedByName = null;
      _fProjectUid = _fProjectName = null;
      _fLeadUid = _fLeadName = null;
      _fDate = null;
      _filterEpoch++;
    });
    _applyFilters(c);
  }

  Future<void> _pickDateRange(
    PaginatedDataController<TaskModel> c,
  ) async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDateRange: _fDate,
      helpText: _dateBasis == _DateBasis.created
          ? 'Select created date range'
          : 'Select deadline range',
      saveText: 'Apply',
    );
    if (picked == null || !mounted) return;
    setState(() => _fDate = picked);
    _applyFilters(c);
  }

  static const List<Color> _brandGradient = [
    Color(0xFF0052D4),
    Color(0xFF4364F7),
    Color(0xFF6FB1FC),
  ];

  @override
  void initState() {
    super.initState();
    _cols.addListener(() {
      if (mounted) setState(() {});
    });
    _cols.load();
    _loadPermissions();
    _loadLookups();
    _loadStatusOptions();
  }

  /// Project names (Project column / filter) and legacy lead names.
  Future<void> _loadLookups() async {
    try {
      final projects = await ProjectService.getAllProjects();
      final leads = await LeadService.getAllLeads();
      if (!mounted) return;
      setState(() {
        _projectNames = {
          for (final p in projects)
            if ((p.uid ?? '').isNotEmpty) p.uid!: p.projectName,
        };
        _projectLeads = {
          for (final p in projects)
            if ((p.uid ?? '').isNotEmpty) p.uid!: p.projectOwner,
        };
        _legacyLeadNames = {
          for (final l in leads)
            if ((l.uid ?? '').isNotEmpty) l.uid!: l.leadName,
        };
        _optionsSource = null; // rebuild filter options with the names
      });
    } catch (e, st) {
      await ErrorService.recordError(e, st);
    }
  }

  @override
  void dispose() {
    _cols.dispose();
    _vScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadPermissions() async {
    permissions = await PermissionService.getPermissions(_pageTitle);
    _currentUid = await Spdb.getUid();
    _isAdmin = await Spdb.isAdminLoggedIn();
    if (!mounted) return;
    _permissionsLoaded = true;
    setState(() {});
  }

  Future<void> _refreshTasks(BuildContext context) async {
    context.read<TaskBloc>().add(StreamTasks());
  }

  bool _isWide(BuildContext context) =>
      !kIsMobile && MediaQuery.of(context).size.width >= _wideBreakpoint;

  @override
  Widget build(BuildContext context) {
    final controllerRead = context.read<PaginatedDataController<TaskModel>>();
    final controllerWatch = context.watch<PaginatedDataController<TaskModel>>();
    final isWide = _isWide(context);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: isWide
          ? null
          : AppBar(
              leading: const Back(),
              title: const Text(_pageTitle),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              elevation: 0,
            ),
      body: BlocListener<TaskBloc, TaskState>(
        listenWhen: (previous, current) => current is TaskLoaded,
        listener: (context, state) {
          if (state is TaskLoaded) {
            controllerRead.setData(state.tasks);
          }
        },
        child: BlocBuilder<TaskBloc, TaskState>(
          builder: (context, state) {
            if (state is TaskLoading) return const WaitingLoading();

            if (state is TaskLoaded) {
              if (!_permissionsLoaded) {
                return const WaitingLoading();
              }
              if (!(permissions?.canView ?? false)) {
                return buildNoPermissionView(context);
              }
              return RefreshIndicator(
                onRefresh: () => _refreshTasks(context),
                child: Scrollbar(
                    controller: _vScrollController,
                    thumbVisibility: true,
                    interactive: true,
                    trackVisibility: true,
                    radius: const Radius.circular(8),
                    thickness: 8,
                    child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: ListView(
                      controller: _vScrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.all(isWide ? 24.0 : 14.0),
                      children: [
                        if (isWide) ...[
                          _buildHeaderBanner(context, controllerWatch.totalEntries),
                          const SizedBox(height: 20),
                        ],
                        _buildToolbar(context, controllerRead),
                        const SizedBox(height: 14),
                        _buildFilterBar(context, controllerRead, state.tasks),
                        const SizedBox(height: 18),
                        if (controllerWatch.paginatedItems.isEmpty)
                          const NoData(text: "No matching records found")
                        else if (_selectedView == 'Calendar') ...[
                          TaskCalendarListing(
                            tasks: controllerWatch.filteredItems,
                          ),
                        ] else ...[
                          _buildMainBody(
                            context,
                            controllerWatch,
                            controllerRead,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            }

            if (state is TaskError) {
              return Center(
                child: SelectableText(
                  state.message,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              );
            }
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Header banner (desktop only)
  // ---------------------------------------------------------------------
  Widget _buildHeaderBanner(BuildContext context, int totalTasks) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _brandGradient,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0052D4).withValues(alpha: 0.28),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(
              Iconsax.task_square,
              color: AppColors.white,
              size: 30,
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Tasks",
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  "Plan, assign and track work across your team",
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                Text(
                  '$totalTasks',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  totalTasks == 1 ? "Task" : "Tasks",
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Toolbar: search + add + delete + view toggle + refresh
  // ---------------------------------------------------------------------
  /// Exports exactly what the table shows: search box + every filter applied.
  /// Asks CSV / Excel / PDF, then exports exactly what the table shows.
  static String _plannedText(TaskModel t) =>
      t.plannedHours == null ? '—' : TaskModel.fmtHours(t.plannedHours);

  static String _extraText(TaskModel t) =>
      t.extraSeconds > 0 ? ListingExport.duration(t.extraSeconds) : '—';

  Future<void> _exportTasks(
    PaginatedDataController<TaskModel> controller,
  ) async {
    if (_exporting) return;
    final fmt = await ExportFormatPicker.show(context);
    if (fmt == null || !mounted) return;
    if (fmt == ExportFormat.pdf) {
      await _exportTasksPdf(controller);
    } else {
      await _exportTasksSheet(controller, fmt);
    }
  }

  Future<void> _exportTasksSheet(
    PaginatedDataController<TaskModel> controller,
    ExportFormat fmt,
  ) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      String createdBy(TaskModel t) {
        if (t.taskCreatedBy.uid.isNotEmpty) return t.taskCreatedBy.name;
        return t.createdBy
            .map((uid) => CacheService.getUserByUid(uid)?.name ?? '')
            .where((n) => n.isNotEmpty)
            .join(', ');
      }

      String assigneeNames(TaskModel t) {
        final names = t.assignees
            .map((uid) => CacheService.getUserByUid(uid)?.name ?? '')
            .where((n) => n.isNotEmpty)
            .toList();
        return names.isEmpty ? '—' : names.join(', ');
      }

      final list = controller.filteredItems;
      final totalSec = list.fold<int>(0, (acc, t) => acc + t.spentSeconds);
      final totalPlannedH = list.fold<double>(0, (a, t) => a + (t.plannedHours ?? 0));
      final totalExtraSec = list.fold<int>(0, (a, t) => a + t.extraSeconds);
      final rows = <List<Object?>>[
        for (final t in list)
          [
            t.taskNumber ?? '',
            t.taskName,
            _projectName(t.project),
            t.statusText,
            t.highPriority ? 'High' : 'Normal',
            ListingExport.date(t.createdAt),
            ListingExport.dateTimeDisplay(t.plannedStartDate),
            ListingExport.dateTimeDisplay(t.plannedEndDate),
            _plannedText(t),
            ListingExport.dateTimeDisplay(t.startedTime),
            ListingExport.dateTimeDisplay(t.completedTime),
            ListingExport.duration(t.spentSeconds),
            _extraText(t),
            ListingExport.date(t.deadline),
            createdBy(t),
            assigneeNames(t),
            if (_cols.isCustomized) ...[
              _leadName(_taskLeadUid(t)).isEmpty
                  ? '-'
                  : _leadName(_taskLeadUid(t)),
            ],
          ],
        [
          'TOTAL', // 0 Task No
          '${list.length} Task(s)', // 1 Name
          '', // 2 Project
          '', // 3 Status
          '', // 4 Priority
          '', // 5 Created Date
          '', // 6 Planned Start
          '', // 7 Planned End
          TaskModel.fmtHours(totalPlannedH), // 8 Planned Hours
          '', // 9 Working Start
          '', // 10 Working End
          ListingExport.duration(totalSec), // 11 Working Hours
          ListingExport.duration(totalExtraSec), // 12 Extra Hours
          '', // 13 Deadline
          '', // 14 Created By
          '', // 15 Assignee
          if (_cols.isCustomized) '', // Project Lead
        ],
      ];
      await ListingExport.runAs(
        context,
        fmt,
        label: 'Tasks',
        filePrefix: 'Tasks',
        filterSummary: _taskFilterSummary(controller),
        headers: [
          'Task No',
          'Task Name',
          'Project',
          'Status',
          'Priority',
          'Created Date',
          'Planned Start',
          'Planned End',
          'Planned Hours',
          'Working Start',
          'Working End',
          'Working Hours',
          'Extra Hours',
          'Deadline',
          'Created By',
          'Assignee',
          if (_cols.isCustomized) 'Project Lead',
        ],
        widths: [10, 34, 26, 16, 12, 20, 22, 22, 14, 22, 22, 16, 14, 20, 24, 26, if (_cols.isCustomized) 24],
        rows: rows,
        columns: _cols,
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _taskFilterSummary(PaginatedDataController<TaskModel> controller) {
    final parts = <String>[];
    if (controller.searchQuery.trim().isNotEmpty) {
      parts.add('Search: "${controller.searchQuery.trim()}"');
    }
    if (_fStatus != null && _fStatus!.isNotEmpty) parts.add('Status: $_fStatus');
    if (_fAssigneeName != null && _fAssigneeName!.isNotEmpty) {
      parts.add('Assignee: $_fAssigneeName');
    }
    if (_fCreatedByName != null && _fCreatedByName!.isNotEmpty) {
      parts.add('Created By: $_fCreatedByName');
    }
    if (_fProjectName != null && _fProjectName!.isNotEmpty) {
      parts.add('Project: $_fProjectName');
    }
    if (_fLeadName != null && _fLeadName!.isNotEmpty) {
      parts.add('Project Lead: $_fLeadName');
    }
    if (_fDate != null) {
      final basis = _dateBasis == _DateBasis.created ? 'Created' : 'Deadline';
      parts.add(
        '$basis: ${ListingExport.dateOnly(_fDate!.start)} - ${ListingExport.dateOnly(_fDate!.end)}',
      );
    }
    return parts.isEmpty ? 'Filters: All Tasks' : parts.join('   |   ');
  }

  Future<void> _exportTasksPdf(
    PaginatedDataController<TaskModel> controller,
  ) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      String createdBy(TaskModel t) {
        if (t.taskCreatedBy.uid.isNotEmpty) return t.taskCreatedBy.name;
        return t.createdBy
            .map((uid) => CacheService.getUserByUid(uid)?.name ?? '')
            .where((n) => n.isNotEmpty)
            .join(', ');
      }

      String assigneeNames(TaskModel t) {
        final names = t.assignees
            .map((uid) => CacheService.getUserByUid(uid)?.name ?? '')
            .where((n) => n.isNotEmpty)
            .toList();
        return names.isEmpty ? '—' : names.join(', ');
      }

      final list = controller.filteredItems;
      final totalSec = list.fold<int>(0, (acc, t) => acc + t.spentSeconds);
      final totalWorkStr = ListingExport.duration(totalSec);
      final totalPlannedStr = TaskModel.fmtHours(
        list.fold<double>(0, (a, t) => a + (t.plannedHours ?? 0)),
      );
      final totalExtraStr = ListingExport.duration(
        list.fold<int>(0, (a, t) => a + t.extraSeconds),
      );
      final rows = <List<String>>[
        for (var i = 0; i < list.length; i++)
          [
            '${i + 1}',
            list[i].taskNumber != null ? '#${list[i].taskNumber}' : '—',
            list[i].taskName,
            _projectName(list[i].project),
            list[i].statusText,
            ListingExport.dateTimeDisplay(list[i].plannedStartDate),
            ListingExport.dateTimeDisplay(list[i].plannedEndDate),
            _plannedText(list[i]),
            ListingExport.dateTimeDisplay(list[i].startedTime),
            ListingExport.dateTimeDisplay(list[i].completedTime),
            ListingExport.duration(list[i].spentSeconds),
            _extraText(list[i]),
            createdBy(list[i]),
            assigneeNames(list[i]),
            if (_cols.isCustomized) ...[
              ListingExport.date(list[i].deadline),
              _leadName(_taskLeadUid(list[i])).isEmpty
                  ? '-'
                  : _leadName(_taskLeadUid(list[i])),
            ],
          ],
      ];
      await ListingExport.runPdf(
        context,
        title: 'TASKS REPORT',
        label: 'Tasks',
        filePrefix: 'Tasks',
        filterSummary: _taskFilterSummary(controller),
        summaryRightText:
            'Planned: $totalPlannedStr   |   Working: $totalWorkStr   |   Extra: $totalExtraStr',
        headers: [
          'S.No',
          'Task No',
          'Task Name',
          'Project',
          'Status',
          'Planned Start',
          'Planned End',
          'Planned Hours',
          'Working Start',
          'Working End',
          'Working Hours',
          'Extra Hours',
          'Created By',
          'Assignee',
          if (_cols.isCustomized) ...['Deadline', 'Project Lead'],
        ],
        rows: rows,
        footerRow: [
          'Total', // 0 S.No
          '${list.length} Tasks', // 1 Task No
          '', // 2 Task Name
          '', // 3 Project
          '', // 4 Status
          '', // 5 Planned Start
          '', // 6 Planned End
          totalPlannedStr, // 7 Planned Hours
          '', // 8 Working Start
          '', // 9 Working End
          totalWorkStr, // 10 Working Hours
          totalExtraStr, // 11 Extra Hours
          '', // 12 Created By
          '', // 13 Assignee
          if (_cols.isCustomized) ...['', ''],
        ],
        columns: _cols,
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _buildToolbar(
    BuildContext context,
    PaginatedDataController<TaskModel> controllerRead,
  ) {
    final isWide = _isWide(context);

    final buttons = <Widget>[
      if (permissions?.canCreate ?? false) _gradientButton(
              context: context,
              icon: Icons.add_rounded,
              label: "Add $_pageTitle",
              colors: _brandGradient,
              onPressed: () {
                if (kIsMobile || !isWide) {
                  Sheet.showSheet(context, widget: const TaskCreate());
                } else {
                  GeneralDialog.showRTLSheet(context, const TaskCreate());
                }
              },
            ),
      if (_selectedTasks.isNotEmpty && (permissions?.canDelete ?? false))
        _gradientButton(
          context: context,
          icon: Iconsax.trash,
          label: "Cancel (${_selectedTasks.length})",
          colors: const [Color(0xFFDC3545), Color(0xFFFF6B6B)],
          onPressed: _bulkDelete,
        ),
      ColumnsButton(prefs: _cols),
      if (permissions?.canExport ?? false)
        OutlinedButton.icon(
          onPressed: _exporting ? null : () => _exportTasks(controllerRead),
          icon: _exporting
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.file_upload_outlined, size: 16),
          label: const Text("Export"),
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
        ),
      _buildViewToggle(context),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: isWide
          ? Row(
              children: [
                SizedBox(width: 260, child: _searchBox(controllerRead)),
                const Spacer(),
                Wrap(spacing: 10, runSpacing: 10, children: buttons),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _searchBox(controllerRead),
                const SizedBox(height: 12),
                Wrap(spacing: 10, runSpacing: 10, children: buttons),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------
  // Filter bar: Status / Assignee / Created By / Deadline range
  // ---------------------------------------------------------------------
  Widget _buildFilterBar(
    BuildContext context,
    PaginatedDataController<TaskModel> controllerRead,
    List<TaskModel> allTasks,
  ) {
    _buildUserOptions(allTasks);
    final scheme = Theme.of(context).colorScheme;

    final fields = <Widget>[
      FormDropdownSearch(
        key: ValueKey('f_status_$_filterEpoch'),
        label: 'Status',
        initialItem: _fStatus,
        items: _statusItems,
        onChanged: (v) {
          setState(() => _fStatus = v as String?);
          _applyFilters(controllerRead);
        },
      ),
      FormDropdownSearch(
        key: ValueKey('f_assignee_${_filterEpoch}_${_assigneeOpts.length}'),
        label: 'Assignee',
        initialItem: _fAssigneeName,
        items: _assigneeItems,
        onChanged: (v) {
          setState(() {
            _fAssigneeName = v as String?;
            _fAssigneeUid = v == null ? null : _assigneeOpts[v];
          });
          _applyFilters(controllerRead);
        },
      ),
      FormDropdownSearch(
        key: ValueKey('f_creator_${_filterEpoch}_${_creatorOpts.length}'),
        label: 'Created By',
        initialItem: _fCreatedByName,
        items: _creatorItems,
        onChanged: (v) {
          setState(() {
            _fCreatedByName = v as String?;
            _fCreatedByUid = v == null ? null : _creatorOpts[v];
          });
          _applyFilters(controllerRead);
        },
      ),
      FormDropdownSearch(
        key: ValueKey('f_project_${_filterEpoch}_${_projectOpts.length}'),
        label: 'Project',
        initialItem: _fProjectName,
        items: _projectItems,
        onChanged: (v) {
          setState(() {
            _fProjectName = v as String?;
            _fProjectUid = v == null ? null : _projectOpts[v];
          });
          _applyFilters(controllerRead);
        },
      ),
      FormDropdownSearch(
        key: ValueKey('f_lead_${_filterEpoch}_${_leadOpts.length}'),
        label: 'Project Lead',
        initialItem: _fLeadName,
        items: _leadItems,
        onChanged: (v) {
          setState(() {
            _fLeadName = v as String?;
            _fLeadUid = v == null ? null : _leadOpts[v];
          });
          _applyFilters(controllerRead);
        },
      ),
      DateRangeFilterField(
        label: 'Date Range',
        range: _fDate,
        onTap: () => _pickDateRange(controllerRead),
        onClear: () {
          setState(() => _fDate = null);
          _applyFilters(controllerRead);
        },
        // Which date the range applies to (defaults to when it was created).
        labelTrailing: PopupMenuButton<_DateBasis>(
          tooltip: 'Filter by',
          initialValue: _dateBasis,
          onSelected: (b) {
            setState(() => _dateBasis = b);
            if (_fDate != null) _applyFilters(controllerRead);
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: _DateBasis.created, child: Text('Created date')),
            PopupMenuItem(value: _DateBasis.deadline, child: Text('Deadline')),
          ],
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _dateBasis == _DateBasis.created ? 'Created' : 'Deadline',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              Icon(
                Icons.arrow_drop_down,
                size: 16,
                color: Theme.of(context).colorScheme.primary,
              ),
            ],
          ),
        ),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final cols = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 520 ? 2 : 1);
          const gap = 12.0;
          final w = (c.maxWidth - gap * (cols - 1)) / cols;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Iconsax.filter, size: 16, color: scheme.primary),
                  const SizedBox(width: 8),
                  Text(
                    _hasActiveFilters
                        ? 'Filters ($_activeFilterCount applied)'
                        : 'Filters',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _hasActiveFilters
                        ? () => _clearFilters(controllerRead)
                        : null,
                    icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                    label: const Text('Clear filters'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: gap,
                runSpacing: 12,
                children: [for (final f in fields) SizedBox(width: w, child: f)],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildViewToggle(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!kIsMobile)
            _iconCircleButton(
              context,
              icon: Iconsax.refresh,
              tooltip: "Refresh",
              background: Colors.transparent,
              iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
              onPressed: () => _refreshTasks(context),
            ),
          _viewToggleButton(
            context,
            icon: Icons.list_rounded,
            selected: _selectedView == 'List',
            onTap: () => setState(() => _selectedView = 'List'),
          ),
          _viewToggleButton(
            context,
            icon: Iconsax.calendar_1,
            selected: _selectedView == 'Calendar',
            onTap: () => setState(() => _selectedView = 'Calendar'),
          ),
        ],
      ),
    );
  }

  Widget _viewToggleButton(
    BuildContext context, {
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected
          ? Theme.of(context).colorScheme.primary
          : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(
            icon,
            size: 18,
            color: selected
                ? AppColors.white
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _searchBox(PaginatedDataController<TaskModel> controllerRead) {
    return _TaskSearchField(onChanged: controllerRead.setSearch);
  }

  Widget _gradientButton({
    required BuildContext context,
    required IconData icon,
    required String label,
    required List<Color> colors,
    required VoidCallback onPressed,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: colors),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: colors.first.withValues(alpha: 0.35),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: AppColors.white),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }


  Widget _iconCircleButton(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required Color background,
    required Color iconColor,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, size: 18, color: iconColor),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Table card
  // ---------------------------------------------------------------------
  Widget _buildMainBody(
    BuildContext context,
    PaginatedDataController<TaskModel> controllerWatch,
    PaginatedDataController<TaskModel> controllerRead,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return HScrollTable(
                  controller: _hScrollController,
                  child: withSerialNo(DataTable(
                    showCheckboxColumn: true,
                    columnSpacing: 20,
                    horizontalMargin: 16,
                    sortColumnIndex: _cols.visibleSortIndex(
                      controllerWatch.sortColumnIndex,
                    ),
                    sortAscending: controllerWatch.sortAscending,
                    headingRowColor: WidgetStateProperty.all(
                      Theme.of(
                        context,
                      ).colorScheme.primary.withValues(alpha: 0.06),
                    ),
                    headingTextStyle: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                    columns: _cols.pick([
                      DataColumn(
                        label: const Text("Task No"),
                        onSort: _cols.sort(controllerRead.setSort),
                      ),
                      DataColumn(
                        label: const Text("Name"),
                        onSort: _cols.sort(controllerRead.setSort),
                      ),
                      const DataColumn(label: Text("Project")),
                      const DataColumn(label: Text("Project Lead")),
                      const DataColumn(label: Text("Active")),
                      DataColumn(
                        label: const Text("Created Date"),
                        onSort: _cols.sort(controllerRead.setSort),
                      ),
                      const DataColumn(label: Text("Planned Start")),
                      const DataColumn(label: Text("Planned End")),
                      const DataColumn(label: Text("Planned Hours")),
                      const DataColumn(label: Text("Working Start")),
                      const DataColumn(label: Text("Working End")),
                      const DataColumn(label: Text("Working Hours")),
                      const DataColumn(label: Text("Extra Hours")),
                      DataColumn(
                        label: const Text("Deadline"),
                        onSort: _cols.sort(controllerRead.setSort),
                      ),
                      const DataColumn(label: Text("Created By")),
                      const DataColumn(label: Text("Assignee")),
                      const DataColumn(label: Text("Action")),
                    ]),
                    rows: List.generate(
                      controllerWatch.paginatedItems.length,
                      (index) => _buildDataRow(
                        context,
                        controllerWatch.paginatedItems[index],
                        controllerWatch,
                        controllerRead,
                        index,
                      ),
                    ),
                  ), first: (controllerWatch.currentPage - 1) * controllerWatch.rowsPerPage + 1),
                );
              },
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              border: Border(
                top: BorderSide(color: Colors.grey.shade200),
                bottom: BorderSide(color: Colors.grey.shade200),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 24,
              runSpacing: 8,
              children: [
                _footerTotal(
                  context,
                  'Planned Total Hours',
                  TaskModel.fmtHours(
                    controllerWatch.filteredItems.fold<double>(
                      0,
                      (acc, t) => acc + (t.plannedHours ?? 0),
                    ),
                  ),
                ),
                _footerTotal(
                  context,
                  'Working Total Hours',
                  ListingExport.duration(
                    controllerWatch.filteredItems.fold<int>(
                      0,
                      (acc, t) => acc + t.spentSeconds,
                    ),
                  ),
                ),
                _footerTotal(
                  context,
                  'Extra Total Hours',
                  ListingExport.duration(
                    controllerWatch.filteredItems.fold<int>(
                      0,
                      (acc, t) => acc + t.extraSeconds,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            child: PaginationControls<TaskModel>(),
          ),
        ],
      ),
    );
  }

  Widget _footerTotal(BuildContext context, String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _statusPill(BuildContext context, TaskModel task) {
    final status = task.currentStatus;
    final color = task.isCancelled
        ? AppColors.danger
        : task.statusColor != null
        ? Color(task.statusColor!)
        : switch (status) {
            TaskStatus.completed => AppColors.success,
            TaskStatus.onHold => AppColors.blueGrey,
            TaskStatus.inProgress => AppColors.primary,
            TaskStatus.started => AppColors.info,
            TaskStatus.pending => AppColors.warning,
          };
    final label = task.statusText;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  DataRow _buildDataRow(
    BuildContext context,
    TaskModel task,
    PaginatedDataController<TaskModel> controllerWatch,
    PaginatedDataController<TaskModel> controllerRead,
    int index,
  ) {
    final width = MediaQuery.of(context).size.width;
    final isSelected = controllerWatch.selectedIds.contains(task.uid);

    void openTask(BuildContext context, String uid) {
      if (kIsMobile || width < _wideBreakpoint) {
        Sheet.showSheet(context, widget: TaskView(uid: uid));
      } else {
        GeneralDialog.showRTLSheet(context, TaskView(uid: uid));
      }
    }

    DataCell dataCell(Widget child, String uid) {
      return DataCell(
        InkWell(
          onTap: () => openTask(context, uid),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: child,
          ),
        ),
      );
    }

    return DataRow(
      selected: isSelected,
      color: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return Theme.of(context).colorScheme.primary.withValues(alpha: 0.08);
        }
        return index.isEven
            ? Colors.transparent
            : Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35);
      }),
      onSelectChanged: (selected) {
        controllerRead.onSelected(task.uid ?? '', selected);
        if (selected ?? false) {
          _selectedTasks.add(task);
        } else {
          _selectedTasks.remove(task);
        }
        setState(() {});
      },
      cells: _cols.pick([
        dataCell(
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                task.taskNumber?.toString() ?? '-',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              // Cancelled tasks stay in the list, flagged under the number.
              if (task.isCancelled)
                Container(
                  margin: const EdgeInsets.only(top: 3),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'CANCEL',
                    style: TextStyle(
                      color: AppColors.danger,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          task.uid ?? '',
        ),
        dataCell(
          Text(
            task.taskName,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          task.uid ?? '',
        ),
        dataCell(
          SizedBox(
            width: 140,
            child: Text(
              _projectName(task.project).isEmpty
                  ? '-'
                  : _projectName(task.project),
              softWrap: true,
              maxLines: null,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          task.uid ?? '',
        ),
        dataCell(
          SizedBox(
            width: 140,
            child: Text(
              _leadName(_taskLeadUid(task)).isEmpty
                  ? '-'
                  : _leadName(_taskLeadUid(task)),
              softWrap: true,
              maxLines: null,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          task.uid ?? '',
        ),
        dataCell(_statusPill(context, task), task.uid ?? ''),
        dataCell(
          Text(
            task.createdAt.listingDateTime,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          task.uid ?? '',
        ),
        dataCell(
          Text(
            ListingExport.dateTimeDisplay(task.plannedStartDate),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          task.uid ?? '',
        ),
        dataCell(
          Text(
            ListingExport.dateTimeDisplay(task.plannedEndDate),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          task.uid ?? '',
        ),
        dataCell(
          Text(
            _plannedText(task),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          task.uid ?? '',
        ),
        dataCell(
          Text(
            ListingExport.dateTimeDisplay(task.startedTime),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          task.uid ?? '',
        ),
        dataCell(
          Text(
            ListingExport.dateTimeDisplay(task.completedTime),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          task.uid ?? '',
        ),
        dataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              ListingExport.duration(task.spentSeconds),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          task.uid ?? '',
        ),
        dataCell(
          Text(
            _extraText(task),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: task.extraSeconds > 0
                      ? Theme.of(context).colorScheme.error
                      : null,
                  fontWeight: task.extraSeconds > 0
                      ? FontWeight.w700
                      : FontWeight.w400,
                ),
          ),
          task.uid ?? '',
        ),
        dataCell(
          Text(
            task.deadline?.listingDateTime ?? '',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          task.uid ?? '',
        ),
        dataCell(
          task.taskCreatedBy.uid.isNotEmpty
              ? CreatedByWidget(userData: task.taskCreatedBy)
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: task.createdBy
                      .map((uid) => CacheService.getUserByUid(uid))
                      .where((user) => user != null)
                      .map((user) => CreatedByWidget(userData: user!))
                      .toList(),
                ),
          task.uid ?? '',
        ),
        dataCell(
          SizedBox(
            width: 120,
            child: Text(
              task.assignees
                  .map((e) => CacheService.getUserByUid(e)?.name ?? '')
                  .where((name) => name.isNotEmpty)
                  .join(',\n'),
              softWrap: true,
              maxLines: null,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          task.uid ?? '',
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (permissions?.canView ?? false) ...[
                _iconCircleButton(
                  context,
                  icon: Iconsax.eye,
                  tooltip: "View",
                  background: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.12),
                  iconColor: Theme.of(context).colorScheme.primary,
                  onPressed: () => openTask(context, task.uid ?? ''),
                ),
                const SizedBox(width: 8),
              ],
              if ((permissions?.canEdit ?? false) && !task.isCancelled)
                _iconCircleButton(
                  context,
                  icon: Iconsax.edit,
                  tooltip: "Edit",
                  background: AppColors.info.withValues(alpha: 0.12),
                  iconColor: AppColors.info,
                  onPressed: () {
                    final form = TaskEdit(uid: task.uid ?? '');
                    if (kIsMobile || width < _wideBreakpoint) {
                      Sheet.showSheet(context, widget: form);
                    } else {
                      GeneralDialog.showRTLSheet(context, form);
                    }
                  },
                ),
              if (permissions?.canDelete ?? false) ...[
                const SizedBox(width: 8),
                _iconCircleButton(
                  context,
                  icon: Iconsax.trash,
                  tooltip: task.isCancelled
                      ? "Already cancelled"
                      : task.canCancel
                      ? "Cancel $_pageTitle"
                      : "Status already changed – can't be cancelled",
                  background: AppColors.danger.withValues(
                    alpha: task.canCancel ? 0.12 : 0.05,
                  ),
                  iconColor: task.canCancel
                      ? AppColors.danger
                      : AppColors.danger.withValues(alpha: 0.35),
                  onPressed: () => _onDeleteTap(task),
                ),
              ],
            ],
          ),
        ),
      ]),
    );
  }

  /// "Delete" = Cancel with remarks. Not possible once the status changed.
  Future<void> _onDeleteTap(TaskModel task) async {
    if (task.isCancelled) {
      FlushBar.show(context, 'This task is already cancelled.', isSuccess: false);
      return;
    }
    if (!task.canCancel) {
      FlushBar.show(
        context,
        "Status has already been changed – this task can't be cancelled.",
        isSuccess: false,
      );
      return;
    }
    final remarks = await showCancelRemarksDialog(context, entity: 'task');
    if (remarks == null || !mounted) return;

    try {
      await TaskService.cancelTask(uid: task.uid ?? '', remarks: remarks);
      if (!mounted) return;
      FlushBar.show(context, '$_pageTitle cancelled successfully');
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (!mounted) return;
      FlushBar.show(context, e.toString(), isSuccess: false);
    }
  }

  Future<void> _bulkDelete() async {
    if (_selectedTasks.isEmpty) return;
    final eligible = _selectedTasks.where((t) => t.canCancel).toList();
    final skipped = _selectedTasks.length - eligible.length;
    if (eligible.isEmpty) {
      FlushBar.show(
        context,
        "Selected tasks are already cancelled or their status has changed – they can't be cancelled.",
        isSuccess: false,
      );
      return;
    }

    final remarks = await showCancelRemarksDialog(
      context,
      entity: 'task',
      count: eligible.length,
    );
    if (remarks == null || !mounted) return;

    try {
      futureLoading(context);
      final msg = await TaskService.cancelTasks(
        uids: eligible.map((t) => t.uid ?? '').toList(),
        remarks: remarks,
      );
      if (Navigator.canPop(context)) Navigator.pop(context);

      _selectedTasks.clear();
      context.read<PaginatedDataController<TaskModel>>().clearSelection();
      setState(() {});

      if (!mounted) return;
      FlushBar.show(
        context,
        skipped > 0 ? '$msg ($skipped skipped – status already changed)' : msg,
      );
    } catch (e) {
      if (Navigator.canPop(context)) Navigator.pop(context);
      if (!mounted) return;
      FlushBar.show(context, e.toString(), isSuccess: false);
    }
  }
}

// ---------------------------------------------------------------------
// A more polished, colorful search field for the Tasks toolbar.
// ---------------------------------------------------------------------
class _TaskSearchField extends StatefulWidget {
  final ValueChanged<String> onChanged;
  const _TaskSearchField({required this.onChanged});

  @override
  State<_TaskSearchField> createState() => _TaskSearchFieldState();
}

class _TaskSearchFieldState extends State<_TaskSearchField> {
  final TextEditingController _controller = TextEditingController();
  bool _hasText = false;
  bool _focused = false;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      setState(() => _focused = _focusNode.hasFocus);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      height: 46,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: _focused
              ? primary.withValues(alpha: 0.55)
              : Theme.of(context).colorScheme.outlineVariant,
          width: _focused ? 1.4 : 1,
        ),
        boxShadow: _focused
            ? [
                BoxShadow(
                  color: primary.withValues(alpha: 0.16),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        style: Theme.of(context).textTheme.bodySmall,
        onChanged: (val) {
          setState(() => _hasText = val.isNotEmpty);
          widget.onChanged(val);
        },
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Search tasks',
          hintStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          prefixIcon: Padding(
            padding: const EdgeInsets.all(9),
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF0052D4), Color(0xFF4364F7)],
                ),
                shape: BoxShape.circle,
              ),
              child: const Padding(
                padding: EdgeInsets.all(6.0),
                child: Icon(
                  Iconsax.search_normal_1,
                  size: 12,
                  color: AppColors.white,
                ),
              ),
            ),
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 40,
            minHeight: 40,
          ),
          suffixIcon: _hasText
              ? IconButton(
                  splashRadius: 16,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () {
                    _controller.clear();
                    setState(() => _hasText = false);
                    widget.onChanged('');
                  },
                )
              : null,
          contentPadding: const EdgeInsets.symmetric(
            vertical: 12,
            horizontal: 4,
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }
}