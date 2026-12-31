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
import '/views/screens/project_updations/project_updation_form.dart'
    show masterClientLabel;
import 'bloc/tickets_bloc.dart';

const String _pageTitle = "Tickets";
const double _wideBreakpoint = 1000;

/// Which ticket date the "Date Range" filter applies to.
enum _DateBasis { created, deadline }

class TicketsListing extends StatelessWidget {
  const TicketsListing({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => TicketBloc()..add(StreamTickets()),
      child: const TicketListView(),
    );
  }
}

class TicketListView extends StatelessWidget {
  const TicketListView({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => PaginatedDataController<CustomerTicketModel>(
        // Ticket No descending (latest created first) by default (column 0).
        initialSortColumnIndex: 0,
        initialSortAscending: false,
        filterLogic: (ticket, query) {
          final q = query.toLowerCase();
          return ticket.ticketTitle.toLowerCase().contains(q) ||
              ticket.clientName.toLowerCase().contains(q) ||
              ticket.ticketNumber?.toString().contains(q) == true;
        },
        // Column indexes follow the DataTable columns:
        // 0 Ticket No, 1 Title, 2 Status.
        sortLogic: (a, b, col, asc) {
          int byNumber() {
            final c = (a.ticketNumber ?? -1).compareTo(b.ticketNumber ?? -1);
            return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
          }
          int compare;
          switch (col) {
            case 0: // Ticket No (tickets without a number go last)
              compare = byNumber();
              break;
            case 1: // Title
              compare = a.ticketTitle.toLowerCase().compareTo(
                b.ticketTitle.toLowerCase(),
              );
              break;
            case 2: // Status
              compare = a.status.index.compareTo(b.status.index);
              break;
            default:
              compare = 0;
          }
          // Stable, predictable order when the main key is equal.
          if (compare == 0) compare = byNumber();
          return asc ? compare : -compare;
        },
        getItemId: (ticket) => ticket.uid ?? '',
      ),
      child: const TicketListingView(),
    );
  }
}

class TicketListingView extends StatefulWidget {
  const TicketListingView({super.key});

  @override
  State<TicketListingView> createState() => _TicketListingViewState();
}

class _TicketListingViewState extends State<TicketListingView> {
  late final ColumnPrefs _cols = ColumnPrefs(
    'tickets',
    const [
      'Ticket No',
      'Title',
      'Status',
      'Master Client',
      'Priority',
      'Category',
      'Project',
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
      'Action',
    ],
    fixed: const {'Action'},
    exportAliases: const {'Ticket Title': 'Title'},
  );
  final List<CustomerTicketModel> _selectedTickets = [];
  PermissionModel? permissions;
  bool _permissionsLoaded = false;
  bool _exporting = false;
  String? _currentUid;
  bool _isAdmin = false;
  final ScrollController _hScrollController = ScrollController();
  final ScrollController _vScrollController = ScrollController();

  // ---------------------------------------------------------------------
  // Filters: Status, Priority, Assigned To, Created By, Master Client, Project, Date range
  // ---------------------------------------------------------------------
  String? _fStatus; // status label (master name or Cancelled)
  TicketPriority? _fPriority;
  String? _fAssigneeUid;
  String? _fAssigneeName;
  String? _fCreatedByUid;
  String? _fCreatedByName;
  String? _fMasterClientId;
  String? _fMasterClientName;
  String? _fProjectUid;
  String? _fProjectName;
  DateTimeRange? _fDate;
  _DateBasis _dateBasis = _DateBasis.created;
  // Bumped by "Clear filters" so the dropdowns rebuild with no selection.
  int _filterEpoch = 0;

  // Project / task names. The local cache only refreshes on a periodic sync,
  // so a project or task created moments ago is missing from it. These maps
  // are filled straight from Firestore when that happens.
  final Map<String, String> _projectNames = {};
  final Map<String, String> _taskNames = {};
  bool _namesLoading = false;
  List<CustomerTicketModel>? _namesCheckedFor;

  String? _projectNameOf(String uid) =>
      _projectNames[uid] ?? CacheService.getProjectByUid(uid)?.projectName;

  String? _taskNameOf(String uid) =>
      _taskNames[uid] ?? CacheService.getTaskByUid(uid)?.taskName;

  // All master clients from master_clients.php?action=dropdown (uid -> label).
  final Map<String, String> _allMasterClients = {};

  Future<void> _refreshNames() async {
    if (_namesLoading) return;
    _namesLoading = true;
    try {
      try {
        final clients = await ClientService.getDropdownClients();
        _allMasterClients
          ..clear()
          ..addAll({
            for (final c in clients)
              if ((c.uid ?? '').isNotEmpty) c.uid!: masterClientLabel(c),
          });
      } catch (_) {
        // Falls back to the clients found on the tickets.
      }
      final projects = await ProjectService.getAllProjects();
      final tasks = await TaskService.getAllTasks();
      _projectNames
        ..clear()
        ..addAll({
          for (final p in projects)
            if (p.uid != null) p.uid!: p.projectName,
        });
      _taskNames
        ..clear()
        ..addAll({
          for (final t in tasks)
            if (t.uid != null) t.uid!: t.taskName,
        });
      if (!mounted) return;
      // Forces the filter options to be rebuilt with the fresh names.
      setState(() => _optionsSource = null);
    } catch (_) {
      // Names simply stay as "-" if this fails.
    } finally {
      _namesLoading = false;
    }
  }

  // Rebuilt only when the ticket list itself changes, so the dropdowns keep
  // their state across unrelated rebuilds.
  List<CustomerTicketModel>? _optionsSource;
  Map<String, String> _assigneeOpts = {}; // display name -> uid
  Map<String, String> _creatorOpts = {};
  Map<String, String> _masterClientOpts = {};
  Map<String, String> _projectOpts = {};
  List<String> _assigneeItems = const [];
  List<String> _creatorItems = const [];
  List<String> _masterClientItems = const [];
  List<String> _projectItems = const [];

  // Status filter options come from the Ticket Status master (+ Cancelled).
  List<String> _statusItems = [
    for (final s in TicketStatus.values) s.label,
    'Cancelled',
  ];

  Future<void> _loadStatusOptions() async {
    try {
      final l = await TicketService.getStatuses();
      if (!mounted || l.isEmpty) return;
      setState(() => _statusItems = [...l.map((e) => e.name), 'Cancelled']);
    } catch (_) {}
  }
  static final Map<String, TicketPriority> _priorityOpts = {
    for (final p in TicketPriority.values) p.label: p,
  };
  static final List<String> _priorityItems = _priorityOpts.keys.toList();

  int get _activeFilterCount =>
      (_fStatus != null ? 1 : 0) +
      (_fPriority != null ? 1 : 0) +
      (_fAssigneeUid != null ? 1 : 0) +
      (_fCreatedByUid != null ? 1 : 0) +
      (_fMasterClientId != null ? 1 : 0) +
      (_fProjectUid != null ? 1 : 0) +
      (_fDate != null ? 1 : 0);

  bool get _hasActiveFilters => _activeFilterCount > 0;

  /// Same rule the "Created By" column uses to decide who to show.
  static List<String> _creatorUids(CustomerTicketModel t) =>
      t.ticketCreatedBy.uid.isNotEmpty ? [t.ticketCreatedBy.uid] : t.createdBy;

  bool _matchesFilters(CustomerTicketModel t) {
    if (_fStatus != null &&
        t.statusText.toLowerCase() != _fStatus!.toLowerCase()) {
      return false;
    }
    if (_fPriority != null && t.priorityLevel != _fPriority) return false;
    if (_fAssigneeUid != null && !t.assignTo.contains(_fAssigneeUid)) {
      return false;
    }
    if (_fCreatedByUid != null && !_creatorUids(t).contains(_fCreatedByUid)) {
      return false;
    }
    if (_fMasterClientId != null && t.masterClientId != _fMasterClientId) {
      return false;
    }
    if (_fProjectUid != null && t.project != _fProjectUid) return false;
    final range = _fDate;
    if (range != null) {
      final d = _dateBasis == _DateBasis.created ? t.createdAt : t.deadline;
      if (!dateInRange(d, range)) return false; // no deadline => not in range
    }
    return true;
  }

  void _buildOptions(List<CustomerTicketModel> tickets) {
    if (identical(tickets, _optionsSource)) return;
    _optionsSource = tickets;

    final assignees = <String, String>{}; // uid -> name
    final creators = <String, String>{};
    final projects = <String, String>{};
    final masterClients = <String, String>{..._allMasterClients}; // id -> label
    for (final t in tickets) {
      final mid = t.masterClientId;
      if (mid != null &&
          mid.isNotEmpty &&
          !masterClients.containsKey(mid) &&
          t.clientName.trim().isNotEmpty) {
        masterClients[mid] = t.clientName.trim();
      }
      for (final uid in t.assignTo) {
        final name = CacheService.getUserByUid(uid)?.name ?? '';
        if (name.isNotEmpty) assignees[uid] = name;
      }
      for (final uid in _creatorUids(t)) {
        final name = uid == t.ticketCreatedBy.uid
            ? t.ticketCreatedBy.name
            : (CacheService.getUserByUid(uid)?.name ?? '');
        if (name.isNotEmpty) creators[uid] = name;
      }
      final pid = t.project;
      if (pid != null && pid.isNotEmpty) {
        final name = _projectNameOf(pid) ?? '';
        if (name.isNotEmpty) projects[pid] = name;
      }
    }
    _assigneeOpts = nameToUidOptions(assignees);
    _creatorOpts = nameToUidOptions(creators);
    _masterClientOpts = nameToUidOptions(masterClients);
    _projectOpts = nameToUidOptions(projects);
    _assigneeItems = _assigneeOpts.keys.toList();
    _creatorItems = _creatorOpts.keys.toList();
    _masterClientItems = _masterClientOpts.keys.toList();
    _projectItems = _projectOpts.keys.toList();

    // A ticket points at a project/task that isn't cached yet: load names once
    // for this ticket list, then rebuild.
    final missing = tickets.any(
      (t) =>
          ((t.project ?? '').isNotEmpty && _projectNameOf(t.project!) == null) ||
          ((t.task ?? '').isNotEmpty && _taskNameOf(t.task!) == null),
    );
    if (missing && !identical(tickets, _namesCheckedFor)) {
      _namesCheckedFor = tickets;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshNames();
      });
    }
  }

  /// Re-applies the filters. Selection is cleared because ticked rows may no
  /// longer be visible (and must not be bulk-deleted unseen).
  void _applyFilters(PaginatedDataController<CustomerTicketModel> c) {
    _selectedTickets.clear();
    c.clearSelection();
    c.setFilter(_hasActiveFilters ? _matchesFilters : null);
  }

  void _clearFilters(PaginatedDataController<CustomerTicketModel> c) {
    setState(() {
      _fStatus = null;
      _fPriority = null;
      _fAssigneeUid = _fAssigneeName = null;
      _fCreatedByUid = _fCreatedByName = null;
      _fMasterClientId = _fMasterClientName = null;
      _fProjectUid = _fProjectName = null;
      _fDate = null;
      _filterEpoch++;
    });
    _applyFilters(c);
  }

  Future<void> _pickDateRange(
    PaginatedDataController<CustomerTicketModel> c,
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

  Widget _buildFilterBar(
    PaginatedDataController<CustomerTicketModel> controllerRead,
    List<CustomerTicketModel> allTickets,
  ) {
    _buildOptions(allTickets);
    return ListFilterCard(
      activeCount: _activeFilterCount,
      onClear: () => _clearFilters(controllerRead),
      fields: [
        FormDropdownSearch(
          key: ValueKey('f_status_$_filterEpoch'),
          label: 'Status',
          initialItem: _fStatus,
          items: _statusItems,
          onChanged: (v) {
            setState(
              () => _fStatus = v as String?,
            );
            _applyFilters(controllerRead);
          },
        ),
        FormDropdownSearch(
          key: ValueKey('f_priority_$_filterEpoch'),
          label: 'Priority',
          initialItem: _fPriority?.label,
          items: _priorityItems,
          onChanged: (v) {
            setState(
              () => _fPriority = v == null ? null : _priorityOpts[v as String],
            );
            _applyFilters(controllerRead);
          },
        ),
        FormDropdownSearch(
          key: ValueKey('f_assignee_${_filterEpoch}_${_assigneeItems.length}'),
          label: 'Assigned To',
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
          key: ValueKey('f_creator_${_filterEpoch}_${_creatorItems.length}'),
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
          key: ValueKey(
            'f_master_client_${_filterEpoch}_${_masterClientItems.length}',
          ),
          label: 'Master Client',
          initialItem: _fMasterClientName,
          items: _masterClientItems,
          onChanged: (v) {
            setState(() {
              _fMasterClientName = v as String?;
              _fMasterClientId = v == null ? null : _masterClientOpts[v];
            });
            _applyFilters(controllerRead);
          },
        ),
        FormDropdownSearch(
          key: ValueKey('f_project_${_filterEpoch}_${_projectItems.length}'),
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
        DateRangeFilterField(
          label: 'Date Range',
          range: _fDate,
          onTap: () => _pickDateRange(controllerRead),
          onClear: () {
            setState(() => _fDate = null);
            _applyFilters(controllerRead);
          },
          // Which date the range applies to (defaults to when it was raised).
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
      ],
    );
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
    _loadStatusOptions();
    // Loads every master client for the Master Client filter.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshNames();
    });
  }

  @override
  void dispose() {
    _vScrollController.dispose();
    _cols.dispose();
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

  Future<void> _refreshTickets(BuildContext context) async {
    context.read<TicketBloc>().add(StreamTickets());
  }

  bool _isWide(BuildContext context) =>
      !kIsMobile && MediaQuery.of(context).size.width >= _wideBreakpoint;

  @override
  Widget build(BuildContext context) {
    final controllerRead = context
        .read<PaginatedDataController<CustomerTicketModel>>();
    final controllerWatch = context
        .watch<PaginatedDataController<CustomerTicketModel>>();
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
      body: BlocListener<TicketBloc, TicketState>(
        listenWhen: (previous, current) => current is TicketLoaded,
        listener: (context, state) {
          if (state is TicketLoaded) {
            controllerRead.setData(state.tickets);
          }
        },
        child: BlocBuilder<TicketBloc, TicketState>(
          builder: (context, state) {
            if (state is TicketLoading) return const WaitingLoading();

            if (state is TicketLoaded) {
              if (!_permissionsLoaded) {
                return const WaitingLoading();
              }
              if (!(permissions?.canView ?? false)) {
                return buildNoPermissionView(context);
              }
              return RefreshIndicator(
                onRefresh: () => _refreshTickets(context),
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: Scrollbar(
                    controller: _vScrollController,
                    thumbVisibility: true,
                    interactive: true,
                    trackVisibility: true,
                    radius: const Radius.circular(8),
                    thickness: 8,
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
                        _buildFilterBar(controllerRead, state.tickets),
                        const SizedBox(height: 18),
                        if (controllerWatch.paginatedItems.isEmpty)
                          NoData(
                            text: state.tickets.isEmpty
                                ? "No tickets available"
                                : "No matching records found",
                          )
                        else
                          _buildTableCard(
                            context,
                            controllerWatch,
                            controllerRead,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }

            if (state is TicketError) {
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
  Widget _buildHeaderBanner(BuildContext context, int totalTickets) {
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
            child: const Icon(Iconsax.ticket, color: AppColors.white, size: 30),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Support Tickets",
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  "Track and resolve every customer request in one place",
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
                  '$totalTickets',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  totalTickets == 1 ? "Ticket" : "Tickets",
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
  // Toolbar: search + add + delete + refresh
  // ---------------------------------------------------------------------
  /// Exports exactly what the table shows: search box + every filter applied.
  /// Asks CSV / Excel / PDF, then exports exactly what the table shows.
  static String _plannedText(CustomerTicketModel t) =>
      t.plannedHours == null ? '—' : TaskModel.fmtHours(t.plannedHours);

  static String _extraText(CustomerTicketModel t) =>
      t.extraSeconds > 0 ? ListingExport.duration(t.extraSeconds) : '—';

  Future<void> _exportTickets(
    PaginatedDataController<CustomerTicketModel> controller,
  ) async {
    if (_exporting) return;
    final fmt = await ExportFormatPicker.show(context);
    if (fmt == null || !mounted) return;
    if (fmt == ExportFormat.pdf) {
      await _exportTicketsPdf(controller);
    } else {
      await _exportTicketsSheet(controller, fmt);
    }
  }

  Future<void> _exportTicketsSheet(
    PaginatedDataController<CustomerTicketModel> controller,
    ExportFormat fmt,
  ) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      String createdBy(CustomerTicketModel t) {
        if (t.ticketCreatedBy.uid.isNotEmpty) return t.ticketCreatedBy.name;
        return t.createdBy
            .map((uid) => CacheService.getUserByUid(uid)?.name ?? '')
            .where((n) => n.isNotEmpty)
            .join(', ');
      }

      String assigneeNames(CustomerTicketModel t) {
        final names = t.assignTo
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
            t.ticketNumber ?? '',
            t.ticketTitle,
            t.statusText,
            t.clientName,
            t.priorityLevel.label,
            t.category.label,
            t.project != null ? (_projectNameOf(t.project!) ?? '') : '',
            ListingExport.date(t.createdAt),
            ListingExport.dateTimeDisplay(t.plannedStartDate),
            ListingExport.dateTimeDisplay(t.plannedEndDate),
            _plannedText(t),
            ListingExport.dateTimeDisplay(t.startedTime),
            ListingExport.dateTimeDisplay(t.completedTime),
            ListingExport.duration(t.spentSeconds),
            _extraText(t),
            ListingExport.dateTimeDisplay(t.deadline),
            createdBy(t),
            assigneeNames(t),
          ],
        [
          'TOTAL', // 0 Ticket No
          '${list.length} Ticket(s)', // 1 Title
          '', // 2 Status
          '', // 3 Master Client
          '', // 4 Priority
          '', // 5 Category
          '', // 6 Project
          '', // 7 Created Date
          '', // 8 Planned Start
          '', // 9 Planned End
          TaskModel.fmtHours(totalPlannedH), // 10 Planned Hours
          '', // 11 Working Start
          '', // 12 Working End
          ListingExport.duration(totalSec), // 13 Working Hours
          ListingExport.duration(totalExtraSec), // 14 Extra Hours
          '', // 15 Deadline
          '', // 16 Created By
          '', // 17 Assignee
        ],
      ];
      await ListingExport.runAs(
        context,
        fmt,
        label: 'Tickets',
        filePrefix: 'Tickets',
        filterSummary: _ticketFilterSummary(controller),
        headers: [
          'Ticket No',
          'Ticket Title',
          'Status',
          'Master Client',
          'Priority',
          'Category',
          'Project',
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
        ],
        widths: [11, 34, 16, 26, 12, 22, 26, 20, 22, 22, 14, 22, 22, 16, 14, 22, 24, 26],
        rows: rows,
        columns: _cols,
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _ticketFilterSummary(
    PaginatedDataController<CustomerTicketModel> controller,
  ) {
    final parts = <String>[];
    if (controller.searchQuery.trim().isNotEmpty) {
      parts.add('Search: "${controller.searchQuery.trim()}"');
    }
    if (_fStatus != null && _fStatus!.isNotEmpty) parts.add('Status: $_fStatus');
    if (_fPriority != null) parts.add('Priority: ${_fPriority!.label}');
    if (_fAssigneeName != null && _fAssigneeName!.isNotEmpty) {
      parts.add('Assigned To: $_fAssigneeName');
    }
    if (_fCreatedByName != null && _fCreatedByName!.isNotEmpty) {
      parts.add('Created By: $_fCreatedByName');
    }
    if (_fMasterClientName != null && _fMasterClientName!.isNotEmpty) {
      parts.add('Client: $_fMasterClientName');
    }
    if (_fProjectName != null && _fProjectName!.isNotEmpty) {
      parts.add('Project: $_fProjectName');
    }
    if (_fDate != null) {
      parts.add(
        'Date: ${ListingExport.dateOnly(_fDate!.start)} - ${ListingExport.dateOnly(_fDate!.end)}',
      );
    }
    return parts.isEmpty ? 'Filters: All Tickets' : parts.join('   |   ');
  }

  Future<void> _exportTicketsPdf(
    PaginatedDataController<CustomerTicketModel> controller,
  ) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      String assigneeNames(CustomerTicketModel t) {
        final names = t.assignTo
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
            list[i].ticketNumber != null ? '#${list[i].ticketNumber}' : '—',
            list[i].ticketTitle,
            list[i].statusText,
            list[i].clientName,
            list[i].project != null
                ? (_projectNameOf(list[i].project!) ?? '—')
                : '—',
            ListingExport.dateTimeDisplay(list[i].plannedStartDate),
            ListingExport.dateTimeDisplay(list[i].plannedEndDate),
            _plannedText(list[i]),
            ListingExport.dateTimeDisplay(list[i].startedTime),
            ListingExport.dateTimeDisplay(list[i].completedTime),
            ListingExport.duration(list[i].spentSeconds),
            _extraText(list[i]),
            ListingExport.dateTimeDisplay(list[i].deadline),
            assigneeNames(list[i]),
            if (_cols.isCustomized) ...[
              list[i].priorityLevel.label,
              list[i].category.label,
              list[i].ticketCreatedBy.uid.isNotEmpty
                  ? list[i].ticketCreatedBy.name
                  : list[i].createdBy
                        .map((uid) => CacheService.getUserByUid(uid)?.name ?? '')
                        .where((n) => n.isNotEmpty)
                        .join(', '),
            ],
          ],
      ];
      await ListingExport.runPdf(
        context,
        title: 'TICKETS REPORT',
        label: 'Tickets',
        filePrefix: 'Tickets',
        filterSummary: _ticketFilterSummary(controller),
        summaryRightText:
            'Planned: $totalPlannedStr   |   Working: $totalWorkStr   |   Extra: $totalExtraStr',
        headers: [
          'S.No',
          'Ticket No',
          'Title',
          'Status',
          'Master Client',
          'Project',
          'Planned Start',
          'Planned End',
          'Planned Hours',
          'Working Start',
          'Working End',
          'Working Hours',
          'Extra Hours',
          'Deadline',
          'Assignee',
          if (_cols.isCustomized) ...['Priority', 'Category', 'Created By'],
        ],
        rows: rows,
        footerRow: [
          'Total', // 0 S.No
          '${list.length} Tickets', // 1 Ticket No
          '', // 2 Title
          '', // 3 Status
          '', // 4 Master Client
          '', // 5 Project
          '', // 6 Planned Start
          '', // 7 Planned End
          totalPlannedStr, // 8 Planned Hours
          '', // 9 Working Start
          '', // 10 Working End
          totalWorkStr, // 11 Working Hours
          totalExtraStr, // 12 Extra Hours
          '', // 13 Deadline
          '', // 14 Assignee
          if (_cols.isCustomized) ...['', '', ''],
        ],
        columns: _cols,
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _buildToolbar(
    BuildContext context,
    PaginatedDataController<CustomerTicketModel> controllerRead,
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
                  Sheet.showSheet(context, widget: const TicketCreate());
                } else {
                  GeneralDialog.showRTLSheet(context, const TicketCreate());
                }
              },
            ),
      if (_selectedTickets.isNotEmpty && (permissions?.canDelete ?? false))
        _gradientButton(
          context: context,
          icon: Iconsax.trash,
          label: "Cancel (${_selectedTickets.length})",
          colors: const [Color(0xFFDC3545), Color(0xFFFF6B6B)],
          onPressed: _bulkDelete,
        ),
      ColumnsButton(prefs: _cols),
      if (permissions?.canExport ?? false)
        OutlinedButton.icon(
          onPressed: _exporting ? null : () => _exportTickets(controllerRead),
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
      if (isWide)
        _iconCircleButton(
          context,
          icon: Iconsax.refresh,
          tooltip: "Refresh",
          background: Theme.of(
            context,
          ).colorScheme.primary.withValues(alpha: 0.1),
          iconColor: Theme.of(context).colorScheme.primary,
          onPressed: () => _refreshTickets(context),
        ),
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

  Widget _searchBox(
    PaginatedDataController<CustomerTicketModel> controllerRead,
  ) {
    return _TicketSearchField(onChanged: controllerRead.setSearch);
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
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Icon(icon, size: 18, color: iconColor),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Table card
  // ---------------------------------------------------------------------
  Widget _buildTableCard(
    BuildContext context,
    PaginatedDataController<CustomerTicketModel> controllerWatch,
    PaginatedDataController<CustomerTicketModel> controllerRead,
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
                    sortColumnIndex: _cols.visibleSortIndex(controllerWatch.sortColumnIndex),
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
                        label: const Text("Ticket No"),
                        onSort: _cols.sort(controllerRead.setSort),
                      ),
                      DataColumn(
                        label: const Text("Title"),
                        onSort: _cols.sort(controllerRead.setSort),
                      ),
                      DataColumn(
                        label: const Text("Status"),
                        onSort: _cols.sort(controllerRead.setSort),
                      ),
                      const DataColumn(label: Text("Master Client")),
                      const DataColumn(label: Text("Priority")),
                      const DataColumn(label: Text("Category")),
                      const DataColumn(label: Text("Project")),
                      const DataColumn(label: Text("Created Date")),
                      const DataColumn(label: Text("Planned Start")),
                      const DataColumn(label: Text("Planned End")),
                      const DataColumn(label: Text("Planned Hours")),
                      const DataColumn(label: Text("Working Start")),
                      const DataColumn(label: Text("Working End")),
                      const DataColumn(label: Text("Working Hours")),
                      const DataColumn(label: Text("Extra Hours")),
                      const DataColumn(label: Text("Deadline")),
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
            child: PaginationControls<CustomerTicketModel>(),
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

  Widget _statusPill(BuildContext context, CustomerTicketModel ticket) {
    final color = ticket.isCancelled
        ? AppColors.danger
        : ticket.statusColor != null
        ? Color(ticket.statusColor!)
        : _getStatusColor(ticket.status);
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
            ticket.statusText,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _priorityPill(BuildContext context, TicketPriority priority) {
    final color = _getPriorityColor(priority);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        priority.label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  DataRow _buildDataRow(
    BuildContext context,
    CustomerTicketModel ticket,
    PaginatedDataController<CustomerTicketModel> controllerWatch,
    PaginatedDataController<CustomerTicketModel> controllerRead,
    int index,
  ) {
    final width = MediaQuery.of(context).size.width;
    final isSelected = controllerWatch.selectedIds.contains(ticket.uid);

    void openTicket(BuildContext context, String uid) {
      if (kIsMobile || width < _wideBreakpoint) {
        Sheet.showSheet(context, widget: TicketView(uid: uid));
      } else {
        GeneralDialog.showRTLSheet(context, TicketView(uid: uid));
      }
    }

    DataCell dataCell(Widget child, String uid) {
      return DataCell(
        InkWell(
          onTap: () => openTicket(context, uid),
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
        controllerRead.onSelected(ticket.uid ?? '', selected);
        if (selected ?? false) {
          _selectedTickets.add(ticket);
        } else {
          _selectedTickets.remove(ticket);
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
                ticket.ticketNumber?.toString() ?? '-',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              // Cancelled tickets stay in the list, flagged under the number.
              if (ticket.isCancelled)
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
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            ticket.ticketTitle,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          ticket.uid ?? '',
        ),
        dataCell(_statusPill(context, ticket), ticket.uid ?? ''),
        dataCell(
          Text(ticket.clientName, style: Theme.of(context).textTheme.bodySmall),
          ticket.uid ?? '',
        ),
        dataCell(
          _priorityPill(context, ticket.priorityLevel),
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            ticket.category.label,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            ticket.project != null
                ? _projectNameOf(ticket.project!) ?? '-'
                : '-',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            ListingExport.dateTimeDisplay(ticket.createdAt),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            ListingExport.dateTimeDisplay(ticket.plannedStartDate),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            ListingExport.dateTimeDisplay(ticket.plannedEndDate),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            _plannedText(ticket),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            ListingExport.dateTimeDisplay(ticket.startedTime),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            ListingExport.dateTimeDisplay(ticket.completedTime),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              ListingExport.duration(ticket.spentSeconds),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            _extraText(ticket),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: ticket.extraSeconds > 0 ? Theme.of(context).colorScheme.error : null,
              fontWeight: ticket.extraSeconds > 0 ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          Text(
            ticket.deadline == null
                ? '—'
                : ListingExport.dateTimeDisplay(ticket.deadline),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ticket.uid ?? '',
        ),
        dataCell(
          ticket.ticketCreatedBy.uid.isNotEmpty
              ? CreatedByWidget(userData: ticket.ticketCreatedBy)
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: ticket.createdBy
                      .map((uid) => CacheService.getUserByUid(uid))
                      .where((user) => user != null)
                      .map((user) => CreatedByWidget(userData: user!))
                      .toList(),
                ),
          ticket.uid ?? '',
        ),
        dataCell(
          SizedBox(
            width: 120,
            child: Text(
              (() {
                final names = ticket.assignTo
                    .map((e) => CacheService.getUserByUid(e)?.name ?? '')
                    .where((name) => name.isNotEmpty)
                    .toList();
                return names.isEmpty ? '—' : names.join(',\n');
              })(),
              softWrap: true,
              maxLines: null,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          ticket.uid ?? '',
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
                  onPressed: () => openTicket(context, ticket.uid ?? ''),
                ),
                const SizedBox(width: 8),
              ],
              if ((permissions?.canEdit ?? false) && !ticket.isCancelled)
                _iconCircleButton(
                  context,
                  icon: Iconsax.edit,
                  tooltip: "Edit",
                  background: AppColors.info.withValues(alpha: 0.12),
                  iconColor: AppColors.info,
                  onPressed: () {
                    final form = TicketEdit(uid: ticket.uid ?? '');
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
                  tooltip: ticket.isCancelled
                      ? "Already cancelled"
                      : ticket.canCancel
                      ? "Cancel $_pageTitle"
                      : "Status already changed – can't be cancelled",
                  background: AppColors.danger.withValues(
                    alpha: ticket.canCancel ? 0.12 : 0.05,
                  ),
                  iconColor: ticket.canCancel
                      ? AppColors.danger
                      : AppColors.danger.withValues(alpha: 0.35),
                  onPressed: () => _onDeleteTap(ticket),
                ),
              ],
            ],
          ),
        ),
      ]),
    );
  }

  /// "Delete" = Cancel with remarks. Not possible once the status changed.
  Future<void> _onDeleteTap(CustomerTicketModel ticket) async {
    if (ticket.isCancelled) {
      FlushBar.show(context, 'This ticket is already cancelled.', isSuccess: false);
      return;
    }
    if (!ticket.canCancel) {
      FlushBar.show(
        context,
        "Status has already been changed – this ticket can't be cancelled.",
        isSuccess: false,
      );
      return;
    }
    final remarks = await showCancelRemarksDialog(context, entity: 'ticket');
    if (remarks == null || !mounted) return;

    try {
      await TicketService.cancelTicket(uid: ticket.uid ?? '', remarks: remarks);
      if (!mounted) return;
      FlushBar.show(context, '$_pageTitle cancelled successfully');
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (!mounted) return;
      FlushBar.show(context, e.toString(), isSuccess: false);
    }
  }

  Future<void> _bulkDelete() async {
    if (_selectedTickets.isEmpty) return;
    final eligible = _selectedTickets.where((t) => t.canCancel).toList();
    final skipped = _selectedTickets.length - eligible.length;
    if (eligible.isEmpty) {
      FlushBar.show(
        context,
        "Selected tickets are already cancelled or their status has changed – they can't be cancelled.",
        isSuccess: false,
      );
      return;
    }

    final remarks = await showCancelRemarksDialog(
      context,
      entity: 'ticket',
      count: eligible.length,
    );
    if (remarks == null || !mounted) return;

    try {
      futureLoading(context);
      final msg = await TicketService.cancelTickets(
        uids: eligible.map((t) => t.uid ?? '').toList(),
        remarks: remarks,
      );
      if (Navigator.canPop(context)) Navigator.pop(context);

      _selectedTickets.clear();
      context
          .read<PaginatedDataController<CustomerTicketModel>>()
          .clearSelection();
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

  Color _getPriorityColor(TicketPriority priority) {
    switch (priority) {
      case TicketPriority.low:
        return AppColors.info;
      case TicketPriority.medium:
        return AppColors.warning;
      case TicketPriority.high:
        return AppColors.danger;
      case TicketPriority.urgent:
        return Colors.red;
    }
  }

  Color _getStatusColor(TicketStatus status) {
    switch (status) {
      case TicketStatus.open:
        return AppColors.info;
      case TicketStatus.assigned:
        return AppColors.secondary;
      case TicketStatus.inProgress:
        return AppColors.warning;
      case TicketStatus.onHold:
        return Colors.orange;
      case TicketStatus.pendingCustomerResponse:
        return Colors.purple;
      case TicketStatus.resolved:
        return AppColors.success;
      case TicketStatus.closed:
        return AppColors.grey;
    }
  }
}

// ---------------------------------------------------------------------
// A more polished, colorful search field for the Tickets toolbar.
// ---------------------------------------------------------------------
class _TicketSearchField extends StatefulWidget {
  final ValueChanged<String> onChanged;
  const _TicketSearchField({required this.onChanged});

  @override
  State<_TicketSearchField> createState() => _TicketSearchFieldState();
}

class _TicketSearchFieldState extends State<_TicketSearchField> {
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
          hintText: 'Search tickets',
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