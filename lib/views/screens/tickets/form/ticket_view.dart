import '/utils/src/server_clock.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '/constants/constants.dart';
import '/models/models.dart';
import '/services/services.dart';
import '/utils/utils.dart';
import '/views/views.dart';
import '/theme/theme.dart';

class TicketView extends StatefulWidget {
  final String uid;
  const TicketView({super.key, required this.uid});

  @override
  State<TicketView> createState() => _TicketViewState();
}

class _TicketViewState extends State<TicketView> with TickerProviderStateMixin {
  late Future<CustomerTicketModel> _future;
  StreamSubscription<CustomerTicketModel>? _liveSub;
  late CustomerTicketModel _ticketModel;
  late TabController _tabController;
  final TextEditingController _commentController = TextEditingController();
  final ScrollController _vScrollController = ScrollController();
  final ScrollController _vhScrollController = ScrollController();

  String? currentUid;
  bool _isAdmin = false;
  String _cid = '';
  Stream<List<TicketCommentModel>>? _commentsStream;
  Stream<List<TicketHistoryModel>>? _historyStream;
  Stream<List<TaskTimeLogModel>>? _timeLogsStream;
  bool _isSending = false;
  bool isParticipant = false;
  bool _isActionLoading = false;
  int _statusFieldNonce = 0; // forces the status dropdown to rebuild/reset
  // Ticket Status master (Creation -> Ticket Status). Until it loads the
  // built-in statuses are used so the dropdown never disappears.
  List<WorkflowStatus> _masters = [];

  static String _norm(String k) =>
      k.replaceAll(RegExp(r'[\s_-]'), '').toLowerCase();

  WorkflowStatus? get _currentMaster {
    final k = _norm(_ticketModel.statusKey ?? _ticketModel.status.name);
    for (final m in _masters) {
      if (_norm(m.statusKey) == k) return m;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _future = TicketService.getTicket(uid: widget.uid);
    // Picks up status changes made on the web (or another device) while
    // this screen is open, so the timer starts / pauses without reopening.
    _liveSub = ApiLive.watch(
      {'ticket_${widget.uid}'},
      () => TicketService.getTicket(uid: widget.uid),
      interval: const Duration(seconds: 10),
      slowWithSocket: false,
    ).listen(_applyLive, onError: (_) {});
    TicketService.getStatuses().then((l) {
      if (mounted) setState(() => _masters = l);
    }).catchError((_) {});
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(_onTabChanged);
    Spdb.isAdminLoggedIn().then((v) {
      if (mounted) setState(() => _isAdmin = v);
    });
    Spdb.getUid().then((uid) {
      if (mounted) setState(() => currentUid = uid);
    });
    Spdb.getCid().then((cid) {
      if (mounted) {
        setState(() {
          _cid = cid ?? '';
          _commentsStream = TicketService.streamComments(
            cid: _cid,
            ticketId: widget.uid,
          );
          _historyStream = TicketService.streamTicketHistory(
            cid: _cid,
            ticketId: widget.uid,
          );
          _timeLogsStream = TicketService.streamTimeLogs(
            cid: _cid,
            ticketId: widget.uid,
          );
        });
      }
    });
  }


  void _onTabChanged() {
    if (!_tabController.indexIsChanging) {
      setState(() {});
    }
  }

  Future<void> _applyLive(CustomerTicketModel fresh) async {
    final CustomerTicketModel model;
    try {
      model = await _future;
    } catch (_) {
      return;
    }
    if (!mounted || _isActionLoading) return;
    if (model.status == fresh.status &&
        model.statusKey == fresh.statusKey &&
        model.statusLabel == fresh.statusLabel &&
        model.statusColor == fresh.statusColor &&
        model.startedTime == fresh.startedTime &&
        model.completedTime == fresh.completedTime &&
        model.isCancelled == fresh.isCancelled &&
        model.statusHasChanged == fresh.statusHasChanged) {
      return;
    }
    setState(() {
      model.status = fresh.status;
      model.statusKey = fresh.statusKey;
      model.statusLabel = fresh.statusLabel;
      model.statusColor = fresh.statusColor;
      model.startedTime = fresh.startedTime;
      model.completedTime = fresh.completedTime;
      model.isCancelled = fresh.isCancelled;
      model.statusHasChanged = fresh.statusHasChanged;
      _statusFieldNonce++;
    });
    // Reload the work sessions at once, together with the new status.
    ApiLive.changed('ticket_${widget.uid}');
  }

  @override
  void dispose() {
    _liveSub?.cancel();
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _commentController.dispose();
    _vScrollController.dispose();
    _vhScrollController.dispose();
    super.dispose();
  }

  Future<void> _editComment(TicketCommentModel comment) async {
    if (comment.uid == null) {
      FlushBar.show(context, 'Comment id missing from server response', isSuccess: false);
      return;
    }
    final text = await showEditCommentDialog(
      context,
      initialText: comment.comment,
    );
    if (text == null || !mounted) return;
    try {
      await TicketService.editComment(
        ticketId: _ticketModel.uid!,
        commentUid: comment.uid!,
        comment: text,
      );
    } catch (e) {
      if (mounted) {
        FlushBar.show(context, 'Failed to edit comment', isSuccess: false);
      }
    }
  }

  Future<void> _deleteComment(TicketCommentModel comment) async {
    if (comment.uid == null) {
      FlushBar.show(context, 'Comment id missing from server response', isSuccess: false);
      return;
    }
    if (!await confirmDeleteComment(context) || !mounted) return;
    try {
      await TicketService.deleteComment(
        ticketId: _ticketModel.uid!,
        commentUid: comment.uid!,
      );
    } catch (e) {
      if (mounted) {
        FlushBar.show(context, 'Failed to delete comment', isSuccess: false);
      }
    }
  }

  Future<void> _addComment(String ticketId) async {
    final text = _commentController.text.trim();
    if (text.isEmpty) return;
    setState(() => _isSending = true);
    try {
      await TicketService.addComment(ticketId: ticketId, comment: text);
      _commentController.clear();
    } catch (e) {
      if (mounted) {
        FlushBar.show(context, 'Failed to add comment', isSuccess: false);
      }
    }
    if (mounted) setState(() => _isSending = false);
  }

  Future<void> _changeStatus(WorkflowStatus target) async {
    if (_ticketModel.uid == null || _ticketModel.isCancelled) return;
    if (_norm(target.statusKey) ==
        _norm(_ticketModel.statusKey ?? _ticketModel.status.name)) {
      return;
    }

    setState(() => _isActionLoading = true);
    try {
      await TicketService.changeStatus(
        ticketId: _ticketModel.uid!,
        target: target,
      );
      if (!mounted) return;
      setState(() {
        _ticketModel.statusKey = target.statusKey;
        _ticketModel.statusLabel = target.name;
        _ticketModel.statusColor = target.color;
        _ticketModel.statusHasChanged = true;
        for (final e in TicketStatus.values) {
          if (_norm(e.name) == _norm(target.statusKey)) {
            _ticketModel.status = e;
          }
        }
      });
      FlushBar.show(
        context,
        "Status updated to ${target.name}",
        isSuccess: true,
      );
    } catch (e) {
      if (!mounted) return;
      // Put the dropdown back to the real status.
      setState(() => _statusFieldNonce++);
      FlushBar.show(
        context,
        e.toString().replaceAll('Exception: ', ''),
        isSuccess: false,
      );
    } finally {
      if (mounted) setState(() => _isActionLoading = false);
    }
  }

  static const List<Color> _brandGradient = [
    Color(0xFF0052D4),
    Color(0xFF4364F7),
    Color(0xFF6FB1FC),
  ];

  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _brandGradient,
        ),
      ),
      child: Row(
        children: [
          Back(color: AppColors.white),
          const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(Iconsax.ticket, color: AppColors.white, size: 22),
          ),
          const SizedBox(width: 14),
          Text(
            "Ticket Details",
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: AppColors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_cid.isEmpty) return const WaitingLoading();

    return FutureBuilder<CustomerTicketModel>(
      future: _future,
      builder: (context, ticketSnap) {
        if (ticketSnap.connectionState == ConnectionState.waiting) {
          return const WaitingLoading();
        }
        if (!ticketSnap.hasData) return ErrorDisplay(error: "Ticket not found");

        _ticketModel = ticketSnap.data!;
        isParticipant =
            currentUid != null &&
            (_ticketModel.assignTo.contains(currentUid!) ||
                _ticketModel.participants.contains(currentUid!) ||
                _ticketModel.createdBy.contains(currentUid!));

        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: Column(
            children: [
              _buildHeader(context),
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1400),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 1000;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: isWide ? 7 : 1,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: Scrollbar(
                                                    controller: _vScrollController,
                                                    thumbVisibility: true,
                                                    interactive: true,
                                                    trackVisibility: true,
                                                    radius: const Radius.circular(8),
                                                    thickness: 8,
                                                    child: SingleChildScrollView(
                                    controller: _vScrollController,
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [_buildMainContent(isWide)],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (isWide)
                              Container(
                                width: 380,
                                decoration: BoxDecoration(
                                  border: Border(
                                    left: BorderSide(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.outlineVariant,
                                    ),
                                  ),
                                  color: Theme.of(context).colorScheme.surface,
                                ),
                                child: _buildSidePanel(),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMainContent(bool isWide) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTicketHeader(),
        const SizedBox(height: 24),
        // On narrow screens there is no side panel, so the status control
        // lives here, right under the title.
        if (!isWide && isParticipant) ...[
          _buildStatusSection(),
          const SizedBox(height: 24),
        ],
        _buildInfoGrid(),
        const SizedBox(height: 32),
        _buildSectionLabel("TICKET DESCRIPTION"),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Text(
            _ticketModel.ticketDescription.isNotEmpty
                ? _ticketModel.ticketDescription
                : "No description provided for this ticket.",
            style: TextStyle(
              fontSize: 15,
              height: 1.6,
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(height: 32),
        if (_ticketModel.attachments.isNotEmpty) ...[
          _buildSectionLabel("ATTACHMENTS"),
          const SizedBox(height: 12),
          _buildAttachmentsGrid(),
          const SizedBox(height: 32),
        ],
        // Narrow screens: people (assigned / participants / observers) are
        // shown inline because the side panel is hidden.
        if (!isWide) ...[_buildPeopleCard(), const SizedBox(height: 32)],
        _buildModernTabs(),
      ],
    );
  }

  Widget _buildTicketHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _getPriorityColor(
                  _ticketModel.priorityLevel,
                ).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _getPriorityColor(
                    _ticketModel.priorityLevel,
                  ).withValues(alpha: 0.2),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Iconsax.flash,
                    size: 14,
                    color: _getPriorityColor(_ticketModel.priorityLevel),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _ticketModel.priorityLevel.label.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: _getPriorityColor(_ticketModel.priorityLevel),
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _buildStatusBadge(),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          _ticketModel.ticketTitle,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w900,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            Chip(
              label: Text(_ticketModel.category.label),
              backgroundColor: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: 0.1),
            ),
            Chip(
              label: Text(_ticketModel.modeOfContact.label),
              backgroundColor: Theme.of(
                context,
              ).colorScheme.secondary.withValues(alpha: 0.1),
            ),
          ],
        ),
      ],
    );
  }

  Color get _badgeColor => _ticketModel.isCancelled
      ? AppColors.danger
      : (_ticketModel.statusColor != null
            ? Color(_ticketModel.statusColor!)
            : _getStatusColor(_ticketModel.status));

  Widget _buildStatusBadge() {
    final color = _badgeColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Text(
        _ticketModel.statusText.toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w900,
          color: color,
          letterSpacing: 1,
        ),
      ),
    );
  }

  Widget _buildInfoGrid() {
    // Get project and task names
    final projectName = _ticketModel.project != null
        ? CacheService.getProjectByUid(_ticketModel.project!)?.projectName
        : null;
    final taskName = _ticketModel.task != null
        ? CacheService.getTaskByUid(_ticketModel.task!)?.taskName
        : null;

    final topWrap = Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        _infoBox(Iconsax.user, "Master Client", _ticketModel.clientName),
        if (_ticketModel.clientCompanyName != null)
          _infoBox(
            Iconsax.building,
            "Company",
            _ticketModel.clientCompanyName!,
          ),
        if (projectName != null)
          _infoBox(Iconsax.folder, "Project", projectName),
        if (taskName != null) _infoBox(Iconsax.task, "Task", taskName),
        if (_ticketModel.deadline != null)
          _infoBox(
            Iconsax.calendar_1,
            "Deadline",
            _ticketModel.deadline!.listingDateTime,
          ),
        if (_ticketModel.reminder != null)
          _infoBox(
            Iconsax.notification,
            "Reminder",
            _ticketModel.reminder!.listingDateTime,
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [topWrap, const SizedBox(height: 16), _buildHoursBoxes()],
    );
  }

  /// Planned (start / end / hours) and working (start / end / hours / extra).
  /// Working hours are summed from the time logs, same as the list.
  Widget _buildHoursBoxes() {
    return StreamBuilder<List<TaskTimeLogModel>>(
      stream: _timeLogsStream,
      builder: (context, snap) {
        final now = ServerClock.now();
        var secs = 0;
        for (final l in snap.data ?? const <TaskTimeLogModel>[]) {
          final e = l.endTime ?? now;
          if (e.isAfter(l.startTime)) secs += e.difference(l.startTime).inSeconds;
        }
        // Working start / end come from the live time logs so they update
        // the moment the status changes; the loaded model is only a fallback.
        final logs = snap.data ?? const <TaskTimeLogModel>[];
        DateTime? st = _ticketModel.startedTime;
        DateTime? en = _ticketModel.completedTime;
        if (logs.isNotEmpty) {
          st = logs.map((l) => l.startTime).reduce((a, b) => a.isBefore(b) ? a : b);
          final running = logs.any((l) => l.endTime == null);
          en = running
              ? null
              : logs.map((l) => l.endTime!).reduce((a, b) => a.isAfter(b) ? a : b);
        }
        if (secs <= 0 && st != null && en != null && en.isAfter(st)) {
          secs = en.difference(st).inSeconds;
        }
        final planned = _ticketModel.plannedHours;
        final plannedSecs = planned == null ? 0 : (planned * 3600).round();
        final extra = planned != null && secs > plannedSecs ? secs - plannedSecs : 0;
        String dt(DateTime? d) => d == null ? '—' : d.listingDateTime;
        return Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            _infoBox(Iconsax.calendar_1, "Planned Start", dt(_ticketModel.plannedStartDate)),
            _infoBox(Iconsax.calendar_tick, "Planned End", dt(_ticketModel.plannedEndDate)),
            _infoBox(Iconsax.clock, "Planned Hours",
                planned == null ? '—' : TaskModel.fmtHours(planned)),
            _infoBox(Iconsax.timer_start, "Working Start", dt(st)),
            _infoBox(Iconsax.tick_circle, "Working End", dt(en)),
            _infoBox(Iconsax.timer_1, "Working Hours",
                secs > 0 ? ListingExport.duration(secs) : '—'),
            _infoBox(Iconsax.clock, "Extra Hours",
                extra > 0 ? ListingExport.duration(extra) : '—'),
          ],
        );
      },
    );
  }

  Widget _infoBox(IconData icon, String label, String val) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      constraints: const BoxConstraints(minWidth: 200),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              size: 20,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                val,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSectionLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w900,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        letterSpacing: 1.5,
      ),
    );
  }

  Widget _buildAttachmentsGrid() {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: _ticketModel.attachments.map((file) {
        return InkWell(
          onTap: () => previewAttachment(context, file),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            constraints: const BoxConstraints(minWidth: 200),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Iconsax.document_text,
                  color: Theme.of(context).colorScheme.primary,
                  size: 24,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        file.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        "${file.size} KB",
                        style: TextStyle(
                          fontSize: 10,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Iconsax.arrow_circle_down,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildModernTabs() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, c) => TabBar(
            isScrollable: c.maxWidth < 520,
            tabAlignment: c.maxWidth < 520 ? TabAlignment.start : null,
            controller: _tabController,
            labelColor: Theme.of(context).colorScheme.primary,
            unselectedLabelColor: Theme.of(
              context,
            ).colorScheme.onSurfaceVariant,
            indicatorColor: Theme.of(context).colorScheme.primary,
            indicatorWeight: 3,
            labelStyle: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
            tabs: const [
              Tab(text: "Comments"),
              Tab(text: "Activity History"),
              Tab(text: "Time Tracking"),
            ],
          ),
          ),
        ),
        const SizedBox(height: 20),
        // Only the visible tab is built: an IndexedStack sized every tab to
        // the tallest one (blank space) and would keep the live timer running
        // while hidden.
        switch (_tabController.index) {
          0 => _buildCommentsTab(),
          1 => _buildHistoryTab(),
          _ => _buildTimeTrackingTab(),
        },
      ],
    );
  }

  Widget _buildCommentsTab() {
    return StreamBuilder<List<TicketCommentModel>>(
      stream: _commentsStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: WaitingLoading(),
          );
        }
        final comments = snapshot.data ?? [];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildCommentInput(),
            const SizedBox(height: 20),
            if (comments.isEmpty)
              _buildEmptyState(Iconsax.slash, "No comments yet.")
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: comments.length,
                separatorBuilder: (_, _) => const SizedBox(height: 16),
                itemBuilder: (context, index) =>
                    _buildCommentItem(comments[index]),
              ),
          ],
        );
      },
    );
  }

  Widget _buildCommentItem(TicketCommentModel comment) {
    final user = CacheService.getUserByUid(comment.userId);
    var userData = UserDataModel.fromEmptyMap();

    if (user is EmployeeModel) {
      userData = UserDataModel(
        name: user.name,
        uid: user.uid ?? '',
        profilePic: user.profileImageUrl,
        desc: CacheService.designationByUid(user.designation)?.name,
        userType: UserType.employee,
      );
    } else if (user is AdminModel) {
      userData = UserDataModel(
        name: user.name,
        uid: user.uid ?? '',
        profilePic: user.profileImageUrl,
        desc: user.email,
        userType: UserType.admin,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UserAvatar(userData: userData, size: 32),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      user?.name ?? "Collaborator",
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          comment.timestamp.listingDateTime,
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        SizedBox(
                            width: 28,
                            height: 20,
                            child: CommentActionsMenu(
                              // Only the author edits; author or admin deletes.
                              canEdit:
                                  currentUid != null &&
                                  comment.userId == currentUid,
                              canDelete:
                                  _isAdmin ||
                                  (currentUid != null &&
                                      comment.userId == currentUid),
                              onEdit: () => _editComment(comment),
                              onDelete: () => _deleteComment(comment),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                RichCommentText(data: comment.comment),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCommentInput() {
    return RichCommentEditor(
      controller: _commentController,
      isSending: _isSending,
      onSend: () => _addComment(_ticketModel.uid!),
    );
  }

  Widget _buildTimeTrackingTab() {
    final status = _ticketModel.status;
    final TimeTrackingState state = _ticketModel.isCancelled
        ? TimeTrackingState.stopped
        : status.isTimerRunning
        ? TimeTrackingState.running
        : status.isTimerPaused
        ? TimeTrackingState.paused
        : status.isTimerStopped
        ? TimeTrackingState.stopped
        : TimeTrackingState.notStarted;
    return TimeTrackingPanel(
      logsStream: _timeLogsStream,
      state: state,
      stoppedLabel: status == TicketStatus.closed ? 'Closed' : 'Resolved',
      pausedNote: status == TicketStatus.pendingCustomerResponse
          ? 'Timer is paused while waiting for the customer'
          : 'Timer is paused while the ticket is on hold',
      notStartedText: 'Ticket work has not started yet.',
      trackingHint: 'Time is tracked while the ticket is In Progress.',
    );
  }

  Widget _buildHistoryTab() {
    return StreamBuilder<List<TicketHistoryModel>>(
      stream: _historyStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: WaitingLoading(),
          );
        }
        final history = snapshot.data ?? [];
        if (history.isEmpty) {
          return _buildEmptyState(Iconsax.activity, "No activity recorded.");
        }
        return ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: history.length,
          itemBuilder: (context, index) =>
              _buildHistoryItem(history[index], index == history.length - 1),
        );
      },
    );
  }

  Widget _buildHistoryItem(TicketHistoryModel item, bool isLast) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  shape: BoxShape.circle,
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.updateDisposition,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  Text(
                    "By ${CacheService.getUserByUid(item.userId)?.name ?? 'User'} • ${item.timestamp.listingDateTime}",
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (item.update != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.update!,
                      style: const TextStyle(
                        fontSize: 13,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Assigned to / Participants / Observers. Shared by the desktop side panel
  /// and the mobile inline card.
  List<Widget> _peopleSection() {
    return [
      _buildSectionLabel("ASSIGNED TO"),
      const SizedBox(height: 16),
      ..._ticketModel.assignTo.map(
        (u) => _buildProfileTile(u, "Assigned To"),
      ),
      const SizedBox(height: 32),
      _buildSectionLabel("PARTICIPANTS"),
      const SizedBox(height: 16),
      if (_ticketModel.participants.isEmpty)
        _buildEmptyStateSmall("No participants")
      else
        ..._ticketModel.participants.map(
          (u) => _buildProfileTile(u, "Participant"),
        ),
      const SizedBox(height: 32),
      _buildSectionLabel("OBSERVERS"),
      const SizedBox(height: 16),
      if (_ticketModel.observers.isEmpty)
        _buildEmptyStateSmall("No observers")
      else
        ..._ticketModel.observers.map(
          (u) => _buildProfileTile(u, "Observer"),
        ),
    ];
  }

  Widget _buildPeopleCard() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _peopleSection(),
      ),
    );
  }

  Widget _buildStatusSection() {
    if (_ticketModel.isCancelled) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionLabel("STATUS"),
          const SizedBox(height: 12),
          const Text(
            "Ticket cancelled.",
            style: TextStyle(
              color: AppColors.danger,
              fontWeight: FontWeight.bold,
            ),
          ),
          if ((_ticketModel.cancelRemarks ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text("Remarks: ${_ticketModel.cancelRemarks}"),
            ),
        ],
      );
    }
    final cur = _currentMaster;
    // Resolved / closed tickets are final (server rule).
    final locked =
        (cur?.isFinal ?? false) ||
        _ticketModel.status == TicketStatus.resolved ||
        _ticketModel.status == TicketStatus.closed;
    final decoration = InputDecoration(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      filled: true,
      fillColor: Theme.of(context).colorScheme.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
    Widget dot(Color c) => Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionLabel("STATUS"),
        const SizedBox(height: 12),
        if (_masters.isEmpty)
          Text(
            _ticketModel.statusText,
            style: const TextStyle(fontWeight: FontWeight.w600),
          )
        else
          DropdownScrollbarTheme(child: DropdownButtonFormField<String>(
            key: ValueKey('ticket-status-${cur?.uid}-$_statusFieldNonce'),
            initialValue: cur?.uid,
            isExpanded: true,
            hint: Text(_ticketModel.statusText),
            decoration: decoration,
            items: _masters.map((m) {
              return DropdownMenuItem<String>(
                value: m.uid,
                child: Row(
                  children: [
                    dot(m.colorValue),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        m.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
            onChanged: (_isActionLoading || locked)
                ? null
                : (value) {
                    final t = _masters.where((m) => m.uid == value);
                    if (t.isNotEmpty) _changeStatus(t.first);
                  },
          )),
        if (_isActionLoading) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(minHeight: 2),
        ],
      ],
    );
  }

  Widget _buildSidePanel() {
    return Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: Scrollbar(
                      controller: _vhScrollController,
                      thumbVisibility: true,
                      interactive: true,
                      trackVisibility: true,
                      radius: const Radius.circular(8),
                      thickness: 8,
                      child: ListView(
          controller: _vhScrollController,
          padding: const EdgeInsets.all(24),
          children: [
            ..._peopleSection(),
            if (isParticipant) ...[
              const SizedBox(height: 40),
              _buildStatusSection(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProfileTile(String uid, String role) {
    final user = CacheService.getUserByUid(uid);
    var userData = UserDataModel.fromEmptyMap();

    if (user is EmployeeModel) {
      userData = UserDataModel(
        name: user.name,
        uid: user.uid ?? '',
        profilePic: user.profileImageUrl,
        desc: CacheService.designationByUid(user.designation)?.name,
        userType: UserType.employee,
      );
    } else if (user is AdminModel) {
      userData = UserDataModel(
        name: user.name,
        uid: user.uid ?? '',
        profilePic: user.profileImageUrl,
        desc: user.email,
        userType: UserType.admin,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          UserAvatar(userData: userData, size: 36),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user?.name ?? "System User",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              Text(
                role,
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(IconData icon, String msg) => Center(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          icon,
          size: 40,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
        const SizedBox(height: 12),
        Text(
          msg,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
  Widget _buildEmptyStateSmall(String msg) => Text(
    msg,
    style: TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 12,
      fontStyle: FontStyle.italic,
    ),
  );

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