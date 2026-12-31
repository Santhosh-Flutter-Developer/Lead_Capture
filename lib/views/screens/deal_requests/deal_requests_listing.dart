import '/utils/src/server_clock.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '/models/models.dart';
import '/services/services.dart';
import '/theme/theme.dart';
import '/utils/utils.dart';
import '/views/views.dart';
import 'deal_request_dialogs.dart';

/// Deal Requests - Super Admin, or roles with the "Deal Requests" permission
/// (View = open page, Edit = approve / reject, Export = export). Approve / reject deal edit requests
/// raised by staff. The menu entry is hidden for everyone else and the page
/// refuses to load for non Super Admins.
class DealRequestsListing extends StatelessWidget {
  final bool showAppBar;
  const DealRequestsListing({super.key, this.showAppBar = false});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => PaginatedDataController<DealRequestModel>(
        // 0 Id, 1 Name, 2 Remarks, 3 Created, 4 Created By, 5 Status
        initialSortColumnIndex: null,
        initialSortAscending: false, // newest raised request first
        getItemId: (r) => '${r.id}',
        filterLogic: (r, query) {
          final q = query.toLowerCase();
          return r.dealName.toLowerCase().contains(q) ||
              '${r.dealNumber}'.contains(q) ||
              r.clientCompany.toLowerCase().contains(q) ||
              r.remarks.toLowerCase().contains(q) ||
              r.createdByName.toLowerCase().contains(q);
        },
        sortLogic: (a, b, col, asc) {
          int c;
          switch (col) {
            case 1:
              c = a.dealName.toLowerCase().compareTo(b.dealName.toLowerCase());
              break;
            case 2:
              c = a.remarks.toLowerCase().compareTo(b.remarks.toLowerCase());
              break;
            case 3:
              c = (a.createdAt ?? DateTime(2000)).compareTo(
                b.createdAt ?? DateTime(2000),
              );
              break;
            case 4:
              c = a.createdByName.toLowerCase().compareTo(
                b.createdByName.toLowerCase(),
              );
              break;
            default:
              // Newest raised request first (id breaks ties).
              c = (a.createdAt ?? DateTime(2000)).compareTo(
                b.createdAt ?? DateTime(2000),
              );
              if (c == 0) c = a.id.compareTo(b.id);
          }
          return asc ? c : -c;
        },
      ),
      child: _DealRequestsView(showAppBar: showAppBar),
    );
  }
}

class _DealRequestsView extends StatefulWidget {
  final bool showAppBar;
  const _DealRequestsView({required this.showAppBar});

  @override
  State<_DealRequestsView> createState() => _DealRequestsViewState();
}

class _DealRequestsViewState extends State<_DealRequestsView> {
  late final ColumnPrefs _cols = ColumnPrefs(
    'deal_requests',
    const [
      'Id',
      'Name',
      'Remarks',
      'Created',
      'Created By',
      'Status',
    ],
    fixed: const {},
    exportAliases: const {
      'Deal No': 'Id',
      'Deal Name': 'Name',
      'Created At': 'Created',
    },
  );
  static const double _wideBreakpoint = 900;

  final _searchController = TextEditingController();
  final _vScroll = ScrollController();
  final _hScroll = ScrollController();

  bool _loading = true;
  bool _allowed = true;
  bool _canDecide = false; // Super Admin or role Edit access
  bool _canExport = false;
  bool _exporting = false;
  bool _filtersExpanded = false;
  String? _error;
  int? _busyId;

  List<DealRequestModel> _all = [];
  List<ClientModel> _clients = [];
  String? _status; // pending | approved | rejected
  String? _clientName;
  DateTime? _fromDate;
  DateTime? _toDate;

  double _boxWidth = 1200;
  bool get _compact => _boxWidth < _wideBreakpoint;
  double get _filterWidth {
    if (!_compact) return 180;
    final available = _boxWidth - 28 - 32;
    final cols = available >= 2 * 170 + 10 ? 2 : 1;
    return (available - (cols - 1) * 10) / cols;
  }

  static const List<Color> _brandGradient = [
    Color(0xFF0052D4),
    Color(0xFF4364F7),
    Color(0xFF6FB1FC),
  ];

  static final _fmt = DateFormat('dd MMM yy hh:mm a');

  @override
  void initState() {
    super.initState();
    _cols.addListener(() {
      if (mounted) setState(() {});
    });
    _cols.load();
    _init();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _vScroll.dispose();
    _hScroll.dispose();
    _cols.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ DATA

  Future<void> _init() async {
    final perms = await DealRequestService.permissions();
    final isSuper = await DealRequestService.isSuperAdmin();
    _allowed = isSuper || (perms?.canView ?? false);
    _canDecide = isSuper || (perms?.canEdit ?? false);
    _canExport = isSuper || (perms?.canExport ?? false);
    if (!_allowed) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      _clients = await ClientService.getAllClients();
    } catch (_) {}
    await _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _error = null);
    try {
      _all = await DealRequestService.getRequests();
      if (mounted) {
        context.read<PaginatedDataController<DealRequestModel>>().setData(_all);
        _applyFilters();
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  int _count(String s) => _all.where((r) => r.status == s).length;

  void _applyFilters() {
    final controller = context.read<PaginatedDataController<DealRequestModel>>();
    controller.setSearch(_searchController.text.trim());
    final from = _fromDate == null
        ? null
        : DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day);
    final toExcl = _toDate == null
        ? null
        : DateTime(_toDate!.year, _toDate!.month, _toDate!.day + 1);
    final company = _clientName?.trim().toLowerCase();
    controller.setFilter((r) {
      if (_status != null && r.status != _status) return false;
      if (company != null && r.clientCompany.trim().toLowerCase() != company) {
        return false;
      }
      final d = r.createdAt;
      if (from != null && (d == null || d.isBefore(from))) return false;
      if (toExcl != null && (d == null || !d.isBefore(toExcl))) return false;
      return true;
    });
  }

  void _resetFilters() {
    setState(() {
      _searchController.clear();
      _status = null;
      _clientName = null;
      _fromDate = null;
      _toDate = null;
    });
    _applyFilters();
  }

  // --------------------------------------------------------------- ACTIONS

  Future<void> _decide(DealRequestModel r, bool approve) async {
    final ok = await DealRequestDecisionDialog.show(context, r, approve: approve);
    if (!ok || !mounted) return;
    setState(() => _busyId = r.id);
    try {
      approve
          ? await DealRequestService.approve(r.id)
          : await DealRequestService.reject(r.id);
      if (mounted) {
        FlushBar.show(
          context,
          approve ? 'Request approved successfully' : 'Request rejected successfully',
        );
      }
    } catch (e) {
      if (mounted) FlushBar.show(context, e.toString(), isSuccess: false);
    }
    _busyId = null;
    await _load();
  }

  Future<void> _openDeal(DealRequestModel r) async {
    try {
      final deal = await DealService.getDeal(uid: r.dealUid);
      if (!mounted) return;
      await ShellNavigator.openPage(context, DealsViewPage(deal: deal));
    } catch (e) {
      if (mounted) FlushBar.show(context, 'Deal not found', isSuccess: false);
    }
  }

  Future<void> _exportPdf() async {
    if (_exporting) return;
    final rows = context
        .read<PaginatedDataController<DealRequestModel>>()
        .filteredItems;
    if (rows.isEmpty) {
      FlushBar.show(context, 'No deal requests to export', isSuccess: false);
      return;
    }
    final fmt = await ExportFormatPicker.show(context);
    if (fmt == null || !mounted) return;
    setState(() => _exporting = true);
    try {
      String decision(DealRequestModel r) => r.isPending
          ? 'Pending'
          : '${r.isApproved ? 'Approved' : 'Rejected'} by ${r.decidedByName ?? ''}'
                '${r.decidedAt == null ? '' : ' on ${DateFormat('yyyy-MM-dd HH:mm:ss').format(r.decidedAt!)}'}';
      await ListingExport.runAs(
        context,
        fmt,
        label: 'Deal Requests',
        filePrefix: 'DealRequests_Report',
        pdfTitle: 'DEAL REQUESTS REPORT',
        filterSummary: [
          if (_searchController.text.trim().isNotEmpty)
            'Search: "${_searchController.text.trim()}"',
          if (_status != null) 'Status: $_status',
          if (_clientName != null) 'Client: $_clientName',
          if (_fromDate != null)
            'From: ${DateFormat('dd MMM yyyy').format(_fromDate!)}',
          if (_toDate != null)
            'To: ${DateFormat('dd MMM yyyy').format(_toDate!)}',
        ].join('   |   '),
        headers: const [
          'S.No',
          'Deal No',
          'Deal Name',
          'Client',
          'Status',
          'Remarks',
          'Created At',
          'Created By',
          'Decision',
        ],
        rows: [
          for (var i = 0; i < rows.length; i++)
            [
              '${i + 1}',
              '#${rows[i].dealNumber}',
              rows[i].dealName,
              rows[i].clientCompany,
              rows[i].status,
              rows[i].remarks,
              rows[i].createdAt == null ? '' : _fmt.format(rows[i].createdAt!),
              rows[i].createdByName,
              decision(rows[i]),
            ],
        ],
        widths: const [8, 12, 28, 28, 12, 30, 22, 22, 40],
        pdfFlex: const [0.6, 0.9, 1.6, 1.6, 1, 1.6, 1.5, 1.2, 2],
        columns: _cols,
      );
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (mounted) FlushBar.show(context, 'Export failed: $e', isSuccess: false);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  // ----------------------------------------------------------------- BUILD

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: widget.showAppBar &&
              (kIsMobile || MediaQuery.of(context).size.width < 1000)
          ? AppBar(
              title: const Text('Deal Requests'),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              elevation: 0,
            )
          : null,
      body: LayoutBuilder(
        builder: (context, box) {
          _boxWidth = box.maxWidth;
          if (_loading) return const WaitingLoading();
          if (!_allowed) {
            return const Center(
              child: Text('You do not have permission to view deal requests.'),
            );
          }
          if (_error != null) return ErrorDisplay(error: _error!);
          final controller = context.watch<PaginatedDataController<DealRequestModel>>();
          return RefreshIndicator(
            onRefresh: _load,
            child: Scrollbar(
              controller: _vScroll,
              thumbVisibility: true,
              interactive: true,
              trackVisibility: true,
              radius: const Radius.circular(8),
              thickness: 8,
              child: ListView(
                controller: _vScroll,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.all(_compact ? 14.0 : 24.0),
                children: [
                  if (!_compact) ...[
                    _buildHeaderBanner(),
                    const SizedBox(height: 18),
                  ],
                  _buildFilterCard(),
                  const SizedBox(height: 12),
                  _buildActionRow(),
                  const SizedBox(height: 18),
                  if (controller.paginatedItems.isEmpty)
                    const NoData(text: "No matching records found")
                  else
                    _buildListView(controller),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // --------------------------------------------------------------- BANNER

  Widget _buildHeaderBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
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
              Iconsax.shield_tick,
              color: AppColors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Deal Requests",
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  "Approve or reject deal edit requests from staff",
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          _bannerStat(DealRequestModel.pending, "Pending"),
          const SizedBox(width: 10),
          _bannerStat(DealRequestModel.approved, "Approved"),
          const SizedBox(width: 10),
          _bannerStat(DealRequestModel.rejected, "Rejected"),
        ],
      ),
    );
  }

  Widget _bannerStat(String key, String label) {
    final selected = _status == key;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        setState(() => _status = selected ? null : key);
        _applyFilters();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.white.withValues(alpha: selected ? 0.30 : 0.16),
          borderRadius: BorderRadius.circular(14),
          border: selected
              ? Border.all(color: AppColors.white.withValues(alpha: 0.8))
              : null,
        ),
        child: Column(
          children: [
            Text(
              '${_count(key)}',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: AppColors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.white.withValues(alpha: 0.85),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------------- FILTERS

  Widget _buildFilterCard() {
    final scheme = Theme.of(context).colorScheme;
    final names = _clients
        .map((c) => (c.companyName ?? '').trim())
        .where((n) => n.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final filters = <Widget>[
      _filterDropdown(
        label: 'Status',
        value: _status == null ? 'All' : _cap(_status!),
        items: const ['All', 'Pending', 'Approved', 'Rejected'],
        onChanged: (v) {
          setState(
            () => _status = (v == null || v == 'All') ? null : v.toLowerCase(),
          );
          _applyFilters();
        },
      ),
      _filterDropdown(
        label: 'Master Client',
        value: _clientName ?? 'All',
        items: ['All', ...names],
        onChanged: (v) {
          setState(() => _clientName = (v == null || v == 'All') ? null : v);
          _applyFilters();
        },
      ),
      _dateFilter('From Date', _fromDate, () async {
        final d = await _pick(_fromDate);
        if (d != null) {
          setState(() => _fromDate = d);
          _applyFilters();
        }
      }),
      _dateFilter('To Date', _toDate, () async {
        final d = await _pick(_toDate);
        if (d != null) {
          setState(() => _toDate = d);
          _applyFilters();
        }
      }),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_compact) ...[
            _searchField(),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          setState(() => _filtersExpanded = !_filtersExpanded),
                      icon: Icon(
                        _filtersExpanded
                            ? Icons.keyboard_arrow_up
                            : Iconsax.filter,
                        size: 18,
                      ),
                      label: Text(_filtersExpanded ? 'Hide Filters' : 'Filters'),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: _resetButton()),
              ],
            ),
            if (_filtersExpanded) ...[
              const SizedBox(height: 14),
              Wrap(spacing: 10, runSpacing: 10, children: filters),
            ],
          ] else ...[
            Row(
              children: [
                SizedBox(width: 280, child: _searchField()),
                const Spacer(),
                _resetButton(),
              ],
            ),
            const SizedBox(height: 16),
            Scrollbar(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final f in filters) ...[f, const SizedBox(width: 10)],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _cap(String s) => s[0].toUpperCase() + s.substring(1);

  Future<DateTime?> _pick(DateTime? initial) => showDatePicker(
    context: context,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
    initialDate: initial ?? ServerClock.now(),
  );

  Widget _resetButton() {
    return SizedBox(
      height: 40,
      child: ElevatedButton.icon(
        onPressed: _resetFilters,
        icon: const Icon(Icons.refresh, size: 18),
        label: const Text("Reset Filters"),
        style: ElevatedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          backgroundColor: Theme.of(
            context,
          ).colorScheme.errorContainer.withValues(alpha: 0.5),
          foregroundColor: Theme.of(context).colorScheme.error,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
      ),
    );
  }

  Widget _searchField() {
    final scheme = Theme.of(context).colorScheme;
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c, width: w),
    );
    return SizedBox(
      height: 48,
      child: TextField(
        controller: _searchController,
        onChanged: (_) {
          setState(() {});
          _applyFilters();
        },
        decoration: InputDecoration(
          hintText: 'Search deal...',
          prefixIcon: Padding(
            padding: const EdgeInsets.all(12),
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF0052D4), Color(0xFF4364F7)],
                ),
                shape: BoxShape.circle,
              ),
              child: const Padding(
                padding: EdgeInsets.all(5),
                child: Icon(
                  Iconsax.search_normal_1,
                  size: 12,
                  color: AppColors.white,
                ),
              ),
            ),
          ),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    setState(() {});
                    _applyFilters();
                  },
                )
              : null,
          filled: true,
          fillColor: scheme.surface,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          border: border(scheme.outlineVariant),
          enabledBorder: border(scheme.outlineVariant),
          focusedBorder: border(scheme.primary, 1.3),
        ),
      ),
    );
  }

  Widget _filterDropdown({
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return SizedBox(
      width: _filterWidth,
      child: FormDropdownSearch(
        label: label,
        items: items,
        initialItem: value,
        allowClear: true,
        onChanged: (dynamic v) => onChanged(v as String?),
      ),
    );
  }

  Widget _dateFilter(String label, DateTime? value, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: _filterWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: onTap,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: Border.all(color: scheme.outlineVariant),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  Icon(Iconsax.calendar_1, size: 18, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      value == null
                          ? 'Select $label'
                          : DateFormat('dd/MM/yyyy').format(value),
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(Icons.arrow_drop_down, color: scheme.onSurface, size: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------- ACTION ROW

  Widget _buildActionRow() {
    final export = OutlinedButton.icon(
      onPressed: _exporting ? null : _exportPdf,
      icon: _exporting
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.file_upload_outlined, size: 16),
      label: const Text("Export"),
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
    final refresh = Container(
      height: 42,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: IconButton(
        tooltip: "Refresh",
        icon: const Icon(Iconsax.refresh),
        iconSize: 18,
        onPressed: _load,
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ColumnsButton(prefs: _cols),
            if (_canExport) ...[const SizedBox(width: 10), export],
          ],
        ),
        refresh,
      ],
    );
  }

  // ----------------------------------------------------------------- TABLE

  DataColumn _header(String label, int index, int? active, {bool sortable = true}) {
    return DataColumn(
      label: IntrinsicWidth(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            if (sortable && index != active) ...[
              const SizedBox(width: 4),
              Icon(Icons.arrow_upward, size: 14, color: AppColors.grey400),
            ],
          ],
        ),
      ),
      onSort: sortable
          ? _cols.sort(
              context.read<PaginatedDataController<DealRequestModel>>().setSort,
            )
          : null,
    );
  }

  Widget _buildListView(PaginatedDataController<DealRequestModel> controller) {
    final scheme = Theme.of(context).colorScheme;
    final active = controller.sortColumnIndex;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          HScrollTable(
            controller: _hScroll,
            child: withSerialNo(DataTable(
              showCheckboxColumn: false,
              columnSpacing: 12,
              horizontalMargin: 8,
              dataRowMinHeight: 72,
              dataRowMaxHeight: 88,
              sortColumnIndex: _cols.visibleSortIndex(active),
              sortAscending: controller.sortAscending,
              headingRowColor: WidgetStateProperty.all(
                scheme.primary.withValues(alpha: 0.06),
              ),
              headingTextStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: scheme.primary,
              ),
              columns: _cols.pick([
                _header('Id', 0, active),
                _header('Name', 1, active),
                _header('Remarks', 2, active),
                _header('Created', 3, active),
                _header('Created By', 4, active),
                _header('Status', 5, active, sortable: false),
              ]),
              rows: controller.paginatedItems.map(_buildRow).toList(),
            ), first: (controller.currentPage - 1) * controller.rowsPerPage + 1),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            child: PaginationControls<DealRequestModel>(),
          ),
        ],
      ),
    );
  }

  Color _color(String s) => s == DealRequestModel.approved
      ? const Color(0xFF16A34A)
      : s == DealRequestModel.rejected
          ? const Color(0xFFDC2626)
          : const Color(0xFFD97706);

  Widget _statusChip(DealRequestModel r) {
    final color = _color(r.status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        _cap(r.status),
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }

  DataRow _buildRow(DealRequestModel r) {
    final text = Theme.of(context).textTheme.bodySmall;
    final scheme = Theme.of(context).colorScheme;
    final busy = _busyId == r.id;

    DataCell cell(Widget child) => DataCell(
      InkWell(
        onTap: () => _openDeal(r),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: child),
      ),
    );

    return DataRow(
      cells: _cols.pick([
        cell(Text('${r.id}', style: text?.copyWith(fontWeight: FontWeight.w500))),
        cell(
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(r.dealName, style: text?.copyWith(fontWeight: FontWeight.w600)),
              Text(
                '#${r.dealNumber}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (r.clientCompany.trim().isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Iconsax.building, size: 12, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Text(
                      r.clientCompany.trim(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        cell(
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Text(r.remarks, style: text, maxLines: 3, overflow: TextOverflow.ellipsis),
          ),
        ),
        cell(
          Text(
            r.createdAt == null ? '' : _fmt.format(r.createdAt!),
            style: text,
          ),
        ),
        cell(Text(r.createdByName, style: text)),
        DataCell(
          (r.isPending && _canDecide)
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _statusChip(r),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: busy ? null : () => _decide(r, true),
                      icon: const Icon(Icons.check, size: 16),
                      label: const Text('Approve'),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: busy ? null : () => _decide(r, false),
                      icon: const Icon(Icons.close, size: 16),
                      label: const Text('Reject'),
                    ),
                  ],
                )
              : InkWell(
                  onTap: () => _openDeal(r),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _statusChip(r),
                      // "by <name>" only once someone has decided; a pending
                      // request (no Edit access to decide) shows just the chip.
                      if (!r.isPending) ...[
                      const SizedBox(width: 10),
                      Text.rich(
                        TextSpan(
                          style: text?.copyWith(color: _color(r.status)),
                          children: [
                            const TextSpan(text: 'by '),
                            TextSpan(
                              text: r.decidedByName ?? '',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            if (r.decidedAt != null)
                              TextSpan(text: ' on ${_fmt.format(r.decidedAt!)}'),
                          ],
                        ),
                      ),
                      ],
                    ],
                  ),
                ),
        ),
      ]),
    );
  }
}