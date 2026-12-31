import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:provider/provider.dart';
import '/utils/src/download_io.dart'
    if (dart.library.html) '/utils/src/download_web.dart'
    show saveFileToDownloads;
import '/services/services.dart';
import '/utils/utils.dart';
import '/views/views.dart';
import '/models/models.dart';
import '/views/screens/project_updations/project_updation_form.dart'
    show masterClientLabel;
import '/theme/theme.dart';
import 'package:intl/intl.dart';

const double _wideBreakpoint = 900;

final NumberFormat _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
);

/// Payment list: one row per allocation (Master Client, Project, Deal Value,
/// Allocated Value, Payment Mode). Create / edit / delete / export / view
/// follow the role; superadmin has everything.
class PaymentListing extends StatefulWidget {
  const PaymentListing({super.key});

  @override
  State<PaymentListing> createState() => _PaymentListingState();
}

class _PaymentListingState extends State<PaymentListing> {
  late final ColumnPrefs _cols = ColumnPrefs(
    'payments',
    const [
      'Master Client',
      'Projects',
      'Deal Value',
      'Payment Value',
      'Payment Mode',
      'Our Company',
      'Created By',
      'Actions',
    ],
    fixed: const {'Actions'},
    exportAliases: const {'Project': 'Projects'},
  );
  static const List<Color> _brandGradient = [
    Color(0xFF0052D4),
    Color(0xFF4364F7),
    Color(0xFF6FB1FC),
  ];

  late final PaginatedDataController<PaymentGroup> _controller;
  final ScrollController _hScroll = ScrollController();
  final ScrollController _vScroll = ScrollController();

  List<PaymentGroup> _all = [];
  List<PaymentGroup> _filtered = [];
  List<ClientModel> _clients = [];
  List<DealModel> _deals = [];
  String? _fClient; // master client uid
  String? _fProject; // deal uid
  String? _fMode;
  String? _fCompany; // our company (master company) name
  DateTime? _fFrom; // payment date range (inclusive)
  DateTime? _fTo;
  final _fromCtrl = TextEditingController();
  final _toCtrl = TextEditingController();
  List<MasterCompanyModel> _masterCompanies = []; // Our Company master
  List<String> _companyNames = []; // names from the Our Company master only
  List<String> _modeNames = []; // every Payment Mode master item
  double? _fValue;
  String _search = '';
  final _valueCtrl = TextEditingController();
  int _filterTick = 0;
  PermissionModel? _permissions;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cols.addListener(() {
      if (mounted) setState(() {});
    });
    _cols.load();
    _controller = PaginatedDataController<PaymentGroup>(
      initialSortColumnIndex: null,
      initialSortAscending: false,
      filterLogic: (c, query) {
        final q = query.toLowerCase();
        return c.clientLabel.toLowerCase().contains(q) ||
            c.projectName.toLowerCase().contains(q) ||
            _companiesText(c).toLowerCase().contains(q) ||
            c.modesText.toLowerCase().contains(q);
      },
      sortLogic: (a, b, col, asc) {
        int compare;
        switch (col) {
          case 0:
            compare = a.clientLabel.toLowerCase().compareTo(
              b.clientLabel.toLowerCase(),
            );
            break;
          case 1:
            compare = a.projectName.toLowerCase().compareTo(
              b.projectName.toLowerCase(),
            );
            break;
          case 2:
            compare = a.totalValue.compareTo(b.totalValue);
            break;
          case 3:
            compare = a.allocatedValue.compareTo(b.allocatedValue);
            break;
          case 4:
            compare = a.modesText.toLowerCase().compareTo(
              b.modesText.toLowerCase(),
            );
            break;
          default:
            compare = a.createdAt.compareTo(b.createdAt);
        }
        return asc ? compare : -compare;
      },
      getItemId: (c) => c.uid,
    );
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    _hScroll.dispose();
    _vScroll.dispose();
    _valueCtrl.dispose();
    _fromCtrl.dispose();
    _toCtrl.dispose();
    _cols.dispose();
    super.dispose();
  }

  /// Refresh button: show the loader, then reload clients, stats and
  /// permissions (the search text stays as typed).
  Future<void> _refresh() async {
    setState(() => _loading = true);
    await _load();
  }

  Future<void> _load() async {
    try {
      _permissions = await PermissionService.getPermissions('Payment');
      final results = await Future.wait([
        PaymentService.getAll(),
        ClientService.getDropdownClients(),
        DealService.getAllDeals(),
        PaymentModeService.getAllPaymentMode(),
        MasterCompanyService.getAll(),
      ]);
      _masterCompanies = results[4] as List<MasterCompanyModel>;
      _companyNames = _masterCompanies
          .map((m) => m.companyName.trim())
          .where((n) => n.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
      _modeNames = (results[3] as List<PaymentModeModel>)
          .map((m) => m.name.trim())
          .where((n) => n.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
      final clients = PaymentGroup.group(results[0] as List<PaymentModel>);
      _clients = results[1] as List<ClientModel>;
      _deals = results[2] as List<DealModel>;
      if (!mounted) return;
      _all = clients;
      _applyFilters();
      setState(() {
        _loading = false;
        _error = null;
      });
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  bool _isWide(BuildContext context) =>
      !kIsMobile && MediaQuery.of(context).size.width >= _wideBreakpoint;

  Future<void> _openView(BuildContext context, PaymentGroup c) async {
    final scheme = Theme.of(context).colorScheme;
    final total = c.totalValue;
    final pct = total <= 0 ? 0.0 : (c.allocatedValue / total).clamp(0.0, 1.0);
    final r = await RecordViewSheet.show(
      context,
      RecordViewSheet(
        title: c.projectName.isNotEmpty ? c.projectName : 'Payment',
        subtitle: c.clientLabel,
        icon: Iconsax.wallet_3,
        canEdit: _permissions?.canEdit ?? false,
        editLabel: 'Edit Payments',
        summary: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0052D4), Color(0xFF4364F7)],
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'DEAL ALLOCATION STATUS',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _money.format(c.allocatedValue),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '${(pct * 100).round()}% Paid',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1D4ED8),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Allocated of ${_money.format(total)} Deal Value',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: pct,
                  minHeight: 6,
                  backgroundColor: Colors.white.withValues(alpha: 0.25),
                  color: const Color(0xFF22C55E),
                ),
              ),
            ],
          ),
        ),
        extra: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Payment Allocations',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${c.lines.length} Allocation(s)',
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final l in c.lines)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _viewChip(l.companyName, scheme.primary),
                            _viewChip(l.paymentMode, scheme.onSurfaceVariant),
                            if ((l.upiNumber ?? '').isNotEmpty)
                              _viewChip('UPI ${l.upiNumber}', scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                      Text(
                        _money.format(l.allocatedValue),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                  if ((l.updationLabel ?? '').isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Project Updation: ${l.updationLabel}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.createdBy.name,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                      Text(
                        DateFormat('dd MMM yyyy').format(l.createdAt),
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (r == 'edit' && context.mounted) _openForm(context, uid: c.first.uid);
  }

  Widget _viewChip(String text, Color color) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Future<void> _openForm(BuildContext context, {String? uid}) async {
    final form = PaymentForm(uid: uid);
    dynamic val;
    if (_isWide(context)) {
      val = await GeneralDialog.showRTLSheet(context, form);
    } else {
      val = await Sheet.showSheet(context, widget: form);
    }
    if (val is Map && val['status'] == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final isWide = _isWide(context);
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: isWide
          ? null
          : AppBar(
              leading: const Back(),
              title: const Text('Payment'),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              elevation: 0,
            ),
      body: Builder(
        builder: (context) {
          if (_loading) return const WaitingLoading();
          if (_error != null) {
            return Center(
              child: Text(_error!, style: Theme.of(context).textTheme.bodySmall),
            );
          }
          if (!(_permissions?.canView ?? false)) {
            return buildNoPermissionView(context);
          }
          return ChangeNotifierProvider<PaginatedDataController<PaymentGroup>>.value(
            value: _controller,
            child: Consumer<PaginatedDataController<PaymentGroup>>(
              builder: (context, controller, _) => RefreshIndicator(
                onRefresh: _load,
                child: Scrollbar(
                  controller: _vScroll,
                  thumbVisibility: true,
                  child: ListView(
                    controller: _vScroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.all(isWide ? 24.0 : 14.0),
                    children: [
                      if (isWide) ...[
                        _banner(context, controller),
                        const SizedBox(height: 20),
                      ],
                      _toolbar(context, controller, isWide),
                      const SizedBox(height: 18),
                      controller.paginatedItems.isEmpty
                          ? NoData(
                              text: _all.isEmpty
                                  ? 'No payments available'
                                  : 'No matching records found',
                            )
                          : _tableCard(context, controller),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _banner(BuildContext context, PaginatedDataController<PaymentGroup> controller) {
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
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Iconsax.wallet_3, color: AppColors.white, size: 30),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Payment',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Allocate completed deals to our companies and track payment modes',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                Text(
                  '${controller.totalEntries}',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Payments',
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

  Widget _toolbar(
    BuildContext context,
    PaginatedDataController<PaymentGroup> controller,
    bool isWide,
  ) {
    final selected = controller.selectedIds.length;
    final buttons = <Widget>[
      if (_permissions?.canCreate ?? false)
        FilledButton.icon(
          onPressed: () => _openForm(context),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add Payment'),
        ),
      ColumnsButton(prefs: _cols),
      if ((_permissions?.canExport ?? false) &&
          controller.filteredItems.isNotEmpty)
        OutlinedButton.icon(
          onPressed: () => _export(context, controller),
          icon: const Icon(Iconsax.export_3, size: 18),
          label: const Text('Export'),
        ),
      if (selected > 0 && (_permissions?.canDelete ?? false))
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => _bulkDelete(context, controller),
          icon: const Icon(Iconsax.trash, size: 18),
          label: Text('Delete ($selected)'),
        ),
      IconButton(
        tooltip: 'Refresh',
        onPressed: _refresh,
        icon: const Icon(Iconsax.refresh),
      ),
    ];

    final search = SizedBox(
      width: isWide ? 300 : double.infinity,
      child: TextField(
        onChanged: (v) {
          _search = v;
          controller.setSearch(v);
        },
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Search client, project, company, mode',
          prefixIcon: const Icon(Iconsax.search_normal_1, size: 18),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          isWide
              ? Row(
                  children: [
                    search,
                    const Spacer(),
                    Wrap(spacing: 10, runSpacing: 10, children: buttons),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    search,
                    const SizedBox(height: 12),
                    Wrap(spacing: 10, runSpacing: 10, children: buttons),
                  ],
                ),
          const SizedBox(height: 14),
          _filters(context, isWide),
        ],
      ),
    );
  }

  List<String> _distinct(Iterable<String> v) =>
      (v.where((e) => e.trim().isNotEmpty).toSet().toList()..sort());

  /// Current Our Company name of one payment line. The name saved on the
  /// payment is only a snapshot (it can be old / renamed), so the Our Company
  /// master is the source of truth: matched by id first, then by name.
  String _companyOf(PaymentModel l) {
    final byId = _masterCompanies
        .where((m) => (m.uid ?? '').isNotEmpty && m.uid == l.companyId)
        .firstOrNull;
    if (byId != null) return byId.companyName.trim();
    final saved = l.companyName.trim();
    final byName = _masterCompanies
        .where((m) => m.companyName.trim().toLowerCase() == saved.toLowerCase())
        .firstOrNull;
    return (byName?.companyName ?? saved).trim();
  }

  List<String> _companiesOf(PaymentGroup g) =>
      g.lines.map(_companyOf).where((n) => n.isNotEmpty).toSet().toList();

  String _companiesText(PaymentGroup g) => _companiesOf(g).join(', ');

  void _applyFilters() {
    var list = _all.where((p) {
      if (_fClient != null && p.clientId != _fClient) return false;
      if (_fProject != null && p.projectId != _fProject) return false;
      if (_fMode != null && !p.modes.contains(_fMode)) return false;
      if (_fCompany != null && !_companiesOf(p).contains(_fCompany)) {
        return false;
      }
      if (_fFrom != null || _fTo != null) {
        // Keep the project when any of its payment lines falls in the range.
        final inRange = p.lines.any((l) {
          final d = DateTime(
            l.createdAt.year,
            l.createdAt.month,
            l.createdAt.day,
          );
          if (_fFrom != null && d.isBefore(_fFrom!)) return false;
          if (_fTo != null && d.isAfter(_fTo!)) return false;
          return true;
        });
        if (!inRange) return false;
      }
      if (_fValue != null && (p.totalValue - _fValue!).abs() > 0.0001) {
        return false;
      }
      return true;
    }).toList();
    _filtered = list;
    _controller.setData(list);
    if (_search.isNotEmpty) _controller.setSearch(_search);
    if (mounted) setState(() {});
  }

  void _resetFilters() {
    _fClient = null;
    _fProject = null;
    _fMode = null;
    _fCompany = null;
    _fFrom = null;
    _fTo = null;
    _fromCtrl.clear();
    _toCtrl.clear();
    _fValue = null;
    _valueCtrl.clear();
    _filterTick++;
    _applyFilters();
  }

  Future<void> _pickDate(BuildContext context, {required bool isFrom}) async {
    final current = isFrom ? _fFrom : _fTo;
    final v = await pickDate(
      context,
      initialDate: current,
      // "To" cannot be before "From" and vice versa.
      firstDate: isFrom ? null : _fFrom,
      lastDate: isFrom ? _fTo : null,
    );
    if (v == null) return;
    final picked = DateFormat('dd-MM-yyyy').parse(v);
    if (isFrom) {
      _fFrom = picked;
      _fromCtrl.text = v;
    } else {
      _toCtrl.text = v;
      _fTo = picked;
    }
    _applyFilters();
  }

  Widget _filters(BuildContext context, bool isWide) {
    final width = isWide ? 220.0 : double.infinity;
    Widget dateField(String label, TextEditingController c, bool isFrom) {
      final has = (isFrom ? _fFrom : _fTo) != null;
      return SizedBox(
        width: width,
        child: FormFields(
          label: label,
          controller: c,
          hintText: 'dd-mm-yyyy',
          readOnly: true,
          onTap: () => _pickDate(context, isFrom: isFrom),
          suffixIcon: has
              ? InkWell(
                  onTap: () {
                    if (isFrom) {
                      _fFrom = null;
                    } else {
                      _fTo = null;
                    }
                    c.clear();
                    _applyFilters();
                  },
                  child: const Icon(Icons.close_rounded, size: 18),
                )
              : const Icon(Iconsax.calendar_1, size: 18),
        ),
      );
    }

    Widget dd(String label, String? value, List<String> items,
        ValueChanged<String?> onChanged) {
      return SizedBox(
        width: width,
        child: FormDropdownSearch(
          key: ValueKey('${label}_$_filterTick'),
          label: label,
          items: items,
          initialItem: value,
          allowClear: true,
          onChanged: (dynamic v) {
            _fClientSafe(() => onChanged(v as String?));
          },
          validator: (v) => null,
        ),
      );
    }

    return Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        dateField('From Date', _fromCtrl, true),
        dateField('To Date', _toCtrl, false),
        dd(
          'Our Company',
          _fCompany,
          _companyNames,
          (v) => _fCompany = v,
        ),
        dd(
          'Master Clients',
          _clients.where((c) => c.uid == _fClient).map(masterClientLabel).firstOrNull,
          _distinct(_clients.map(masterClientLabel)),
          (v) {
            _fClient = _clients
                .where((c) => masterClientLabel(c) == v)
                .firstOrNull
                ?.uid;
            // A project that belongs to another client no longer applies.
            if (_fProject != null &&
                _fClient != null &&
                (_deals.where((d) => d.uid == _fProject).firstOrNull?.clientId ??
                        _all
                            .where((g) => g.projectId == _fProject)
                            .firstOrNull
                            ?.clientId) !=
                    _fClient) {
              _fProject = null;
            }
            _filterTick++;
          },
        ),
        dd(
          'Projects',
          _projectLabels().entries
              .where((e) => e.value == _fProject)
              .map((e) => e.key)
              .firstOrNull,
          _projectLabels().keys.toList()..sort(),
          (v) => _fProject = v == null ? null : _projectLabels()[v],
        ),
        SizedBox(
          width: width,
          child: FormFields(
            label: 'Deal Value',
            controller: _valueCtrl,
            hintText: 'Exact deal value',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (v) {
              _fValue = double.tryParse(v.trim());
              _applyFilters();
            },
          ),
        ),
        dd(
          'Payment Mode',
          _fMode,
          {..._modeNames, ..._all.expand((p) => p.modes)}.toList()..sort(),
          (v) => _fMode = v,
        ),
        OutlinedButton.icon(
          onPressed: _resetFilters,
          icon: const Icon(Iconsax.refresh, size: 16),
          label: const Text('Reset Filters'),
        ),
      ],
    );
  }

  /// label -> deal uid (== payment.projectId) for the Projects filter.
  ///
  /// Sources, merged: (1) the projects of the payments already listed, so the
  /// filter always matches the rows on screen even when deals.php scopes the
  /// deal list down for this user, and (2) every deal returned by deals.php.
  /// Narrowed to the selected Master Client when one is chosen.
  Map<String, String> _projectLabels() {
    final byUid = <String, ({String name, int? number, String? clientId})>{};

    // Deals first (they carry the deal number used to tell duplicates apart).
    for (final d in _deals) {
      final id = d.uid;
      if (id == null || id.isEmpty) continue;
      final name = (d.projectName ?? '').trim().isEmpty
          ? d.dealName
          : d.projectName!;
      byUid[id] = (name: name.trim(), number: d.dealNumber, clientId: d.clientId);
    }
    // Then payments: fills in anything the deal list did not return.
    for (final g in _all) {
      if (g.projectId.isEmpty || byUid.containsKey(g.projectId)) continue;
      byUid[g.projectId] =
          (name: g.projectName.trim(), number: null, clientId: g.clientId);
    }

    final entries = byUid.entries.where(
      (e) =>
          e.value.name.isNotEmpty &&
          (_fClient == null || e.value.clientId == _fClient),
    );
    final counts = <String, int>{};
    for (final e in entries) {
      counts[e.value.name] = (counts[e.value.name] ?? 0) + 1;
    }
    return {
      for (final e in entries)
        counts[e.value.name]! > 1 && e.value.number != null
            ? '${e.value.name} (#${e.value.number})'
            : e.value.name: e.key,
    };
  }

  void _fClientSafe(VoidCallback set) {
    set();
    _applyFilters();
  }

  Widget _tableCard(
    BuildContext context,
    PaginatedDataController<PaymentGroup> controller,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            child: LayoutBuilder(
              builder: (context, constraints) => HScrollTable(
                controller: _hScroll,
                child: withSerialNo(DataTable(
                  showCheckboxColumn: true,
                  sortColumnIndex: _cols.visibleSortIndex(controller.sortColumnIndex),
                  sortAscending: controller.sortAscending,
                  headingRowColor: WidgetStateProperty.all(
                    scheme.primary.withValues(alpha: 0.06),
                  ),
                  headingTextStyle: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: scheme.primary,
                      ),
                  columns: _cols.pick([
                    DataColumn(
                      label: const Text('Master Client'),
                      onSort: _cols.sort(controller.setSort),
                    ),
                    DataColumn(
                      label: const Text('Projects'),
                      onSort: _cols.sort(controller.setSort),
                    ),
                    DataColumn(
                      label: const Text('Deal Value'),
                      numeric: true,
                      onSort: _cols.sort(controller.setSort),
                    ),
                    DataColumn(
                      label: const Text('Payment Value'),
                      numeric: true,
                      onSort: _cols.sort(controller.setSort),
                    ),
                    DataColumn(
                      label: const Text('Payment Mode'),
                      onSort: _cols.sort(controller.setSort),
                    ),
                    const DataColumn(label: Text('Our Company')),
                    const DataColumn(label: Text('Created By')),
                    const DataColumn(label: Text('Actions')),
                  ]),
                  rows: controller.paginatedItems
                      .map((c) => _row(context, c, controller))
                      .toList(),
                ), first: (controller.currentPage - 1) * controller.rowsPerPage + 1),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            child: PaginationControls<PaymentGroup>(),
          ),
        ],
      ),
    );
  }

  DataRow _row(
    BuildContext context,
    PaymentGroup c,
    PaginatedDataController<PaymentGroup> controller,
  ) {
    final style = Theme.of(context).textTheme.bodySmall;
    return DataRow(
      selected: controller.selectedIds.contains(c.uid),
      onSelectChanged: (v) => controller.onSelected(c.uid, v),
      cells: _cols.pick([
        DataCell(
          Text(
            c.clientLabel.isNotEmpty ? c.clientLabel : '-',
            style: style?.copyWith(fontWeight: FontWeight.w600),
          ),
          onTap: (_permissions?.canEdit ?? false)
              ? () => _openForm(context, uid: c.first.uid)
              : null,
        ),
        DataCell(Text(c.projectName.isNotEmpty ? c.projectName : '-', style: style)),
        DataCell(Text(_money.format(c.totalValue), style: style)),
        DataCell(Text(_money.format(c.allocatedValue), style: style)),
        DataCell(Text(c.modesText.isNotEmpty ? c.modesText : '-', style: style)),
        DataCell(
          Text(
            _companiesText(c).isNotEmpty ? _companiesText(c) : '-',
            style: style,
          ),
        ),
        DataCell(CreatedByWidget(userData: c.createdBy)),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_permissions?.canView ?? false)
                IconButton(
                  tooltip: 'View',
                  color: Theme.of(context).colorScheme.primary,
                  icon: const Icon(Iconsax.eye),
                  onPressed: () => _openView(context, c),
                ),
              if (_permissions?.canEdit ?? false)
                IconButton(
                  tooltip: 'Edit',
                  color: AppColors.info,
                  icon: const Icon(Iconsax.edit),
                  onPressed: () => _openForm(context, uid: c.first.uid),
                ),
              if (_permissions?.canDelete ?? false)
                IconButton(
                  tooltip: 'Delete',
                  color: AppColors.danger,
                  icon: const Icon(Iconsax.trash),
                  onPressed: () => _delete(context, c),
                ),
            ],
          ),
        ),
      ]),
    );
  }

  Future<void> _export(
    BuildContext context,
    PaginatedDataController<PaymentGroup> controller,
  ) async {
    final fmt = await ExportFormatPicker.show(context);
    if (fmt == null || !context.mounted) return;
    try {
      final list = controller.filteredItems;
      final totalPaid = list.fold<double>(0, (a, c) => a + c.allocatedValue);
      await ListingExport.runAs(
        context,
        fmt,
        label: 'Payments',
        filePrefix: 'Payment_List',
        pdfTitle: 'PAYMENTS REPORT',
        filterSummary: [
          if (controller.searchQuery.trim().isNotEmpty)
            'Search: "${controller.searchQuery.trim()}"',
          if (_fCompany != null) 'Our Company: $_fCompany',
          if (_fClient != null)
            'Master Client: ${_clients.where((e) => e.uid == _fClient).map(masterClientLabel).firstOrNull ?? _fClient}',
          if (_fProject != null)
            'Project: ${_deals.where((d) => d.uid == _fProject).firstOrNull?.dealName ?? _fProject}',
          if (_fMode != null) 'Payment Mode: $_fMode',
          if (_fFrom != null)
            'From: ${DateFormat('dd MMM yyyy').format(_fFrom!)}',
          if (_fTo != null) 'To: ${DateFormat('dd MMM yyyy').format(_fTo!)}',
          if (_fValue != null) 'Value: $_fValue',
        ].join('   |   '),
        summaryRightText: 'Total Payment Value: ${totalPaid.toStringAsFixed(2)}',
        headers: const [
          'Master Client',
          'Project',
          'Deal Value',
          'Our Company',
          'Payment Value',
          'Payment Mode',
          'Payment Date',
          'Created By',
        ],
        rows: [
          for (final c in list)
            [
              c.clientLabel,
              c.projectName,
              c.totalValue,
              _companiesText(c),
              c.allocatedValue,
              c.modesText,
              DateFormat('dd-MM-yyyy').format(c.createdAt),
              c.createdBy.name,
            ],
        ],
        widths: const [30, 26, 16, 26, 16, 18, 16, 22],
        pdfRows: [
          for (final c in list)
            [
              c.clientLabel,
              c.projectName,
              c.totalValue.toStringAsFixed(2),
              _companiesText(c),
              c.allocatedValue.toStringAsFixed(2),
              c.modesText,
              DateFormat('dd-MM-yyyy').format(c.createdAt),
              c.createdBy.name,
            ],
        ],
        footerRow: [
          'Total',
          '${list.length} Payment(s)',
          '',
          '',
          totalPaid.toStringAsFixed(2),
          '',
          '',
          '',
        ],
        pdfFlex: const [2, 1.6, 1.1, 1.6, 1.1, 1.1, 1.1, 1.4],
        columns: _cols,
      );
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (!context.mounted) return;
      FlushBar.show(context, e.toString(), isSuccess: false);
    }
  }

  Future<bool> _confirmDelete(BuildContext context, int count) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmDialog(
        title: 'Delete Payment',
        content: count == 1
            ? 'Are you sure you want to delete this payment?'
            : 'Are you sure you want to delete $count payments?',
      ),
    );
    return ok == true;
  }

  Future<void> _delete(BuildContext context, PaymentGroup c) async {
    if (!context.mounted || !await _confirmDelete(context, 1)) return;
    try {
      final deleted = [...c.lines];
      futureLoading(context);
      try {
        for (final l in c.lines) {
          await PaymentService.delete(uid: l.uid ?? '');
        }
      } finally {
        if (context.mounted && Navigator.canPop(context)) Navigator.pop(context);
      }
      await _load();
      if (!context.mounted) return;
      FlushBar.show(
        context,
        'Payment deleted',
        actionLabel: 'UNDO',
        onActionPressed: () async {
          for (final l in deleted) {
            await PaymentService.restore(l);
          }
          await _load();
        },
      );
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (context.mounted) FlushBar.show(context, '$e', isSuccess: false);
    }
  }

  Future<void> _bulkDelete(
    BuildContext context,
    PaginatedDataController<PaymentGroup> controller,
  ) async {
    final chosen = _all
        .where((c) => controller.selectedIds.contains(c.uid))
        .toList();
    if (chosen.isEmpty) return;
    if (!context.mounted || !await _confirmDelete(context, chosen.length)) {
      return;
    }
    try {
      final deleted = chosen.expand((e) => e.lines).toList();
      futureLoading(context);
      try {
        for (final c in chosen) {
          for (final l in c.lines) {
            await PaymentService.delete(uid: l.uid ?? '');
          }
        }
      } finally {
        if (context.mounted && Navigator.canPop(context)) Navigator.pop(context);
      }
      controller.clearSelection();
      await _load();
      if (!context.mounted) return;
      FlushBar.show(
        context,
        'Payments deleted',
        actionLabel: 'UNDO',
        onActionPressed: () async {
          for (final c in deleted) {
            await PaymentService.restore(c);
          }
          await _load();
        },
      );
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (context.mounted) FlushBar.show(context, '$e', isSuccess: false);
    }
  }
}