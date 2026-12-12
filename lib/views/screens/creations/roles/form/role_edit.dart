import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:leadcapture/views/screens/creations/roles/listing/role_permission_table.dart';
import '/constants/constants.dart';
import '/models/models.dart';
import '/services/services.dart';
import '/theme/theme.dart';
import '/views/views.dart';

class RoleEdit extends StatefulWidget {
  final String uid;
  const RoleEdit({super.key, required this.uid});

  @override
  State<RoleEdit> createState() => _RoleEditState();
}

class _RoleEditState extends State<RoleEdit> {
  final TextEditingController _roleNameController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  List<PermissionModel> _rows = [];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  RoleModel? _roleModel;
  late Future<void> _future;
  final ScrollController _scrollController = ScrollController();
  

  @override
  void initState() {
    super.initState();
    _future = _init();
  }

  Future<void> _init() async {
    _roleModel = await RoleService.getRole(uid: widget.uid);
    _roleNameController.text = _roleModel?.name ?? '';
    _descriptionController.text = _roleModel?.description ?? '';
    _allLeads = _roleModel?.allLeads ?? false;
    _allDeals = _roleModel?.allDeals ?? false;
    _allMasterClients = _roleModel?.allMasterClients ?? false;
    _rows = AppStrings.accessPagesList
        .map((page) => PermissionModel(page: page))
        .toList();

    if (_roleModel?.permissions.isNotEmpty ?? false) {
      for (var element in _rows) {
        final permission = _roleModel?.permissions.firstWhereOrNull(
          (e) => e.page == element.page,
        );
        if (permission != null) {
          element.canCreate = permission.canCreate;
          element.canDelete = permission.canDelete;
          element.canEdit = permission.canEdit;
          element.canView = permission.canView;
          element.canExport = permission.canExport;
          element.canImport = permission.canImport;

          bool allSelected =
              element.canEdit &&
              element.canDelete &&
              element.canCreate &&
              element.canView;
          if (AppStrings.pagesWithExport.contains(element.page)) {
            allSelected = allSelected && element.canExport;
          }
          if (AppStrings.pagesWithImport.contains(element.page)) {
            allSelected = allSelected && element.canImport;
          }
          element.selectAll = allSelected;
        }
      }
    }

    setState(() {});
  }

  @override
  void dispose() {
    _roleNameController.dispose();
    _descriptionController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(16),
        bottomLeft: Radius.circular(16),
      ),
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: FutureBuilder(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const WaitingLoading();
            } else if (snapshot.hasError) {
              return Center(
                child: Text(
                  'Error: ${snapshot.error}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context),
                Expanded(
                  child:Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: Scrollbar(
                      controller: _scrollController,
                      thumbVisibility: true,
                      interactive: true,
                      trackVisibility: true,
                      radius: const Radius.circular(8),
                      thickness: 8,
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            _sectionCard(
                              context,
                              icon: Iconsax.info_circle,
                              title: "Role Information",
                              subtitle:
                                  "Give this role a clear name and description",
                              child: LayoutBuilder(
                                builder: (context, constraints) =>
                                    _buildFormFields(constraints),
                              ),
                            ),
                            const SizedBox(height: 20),
                            _sectionCard(
                              context,
                              icon: Iconsax.security_safe,
                              title: "Permissions",
                              subtitle:
                                  "Choose what this role can view, create, edit or delete on each page",
                              child: RolePermissionTable(rows: _rows),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        bottomNavigationBar: FormWidgets.buildBottomBar(
          context: context,
          onSubmit: _submitForm,
          isEdit: true,
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0052D4), Color(0xFF4364F7), Color(0xFF6FB1FC)],
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(Iconsax.edit, color: AppColors.white, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Update Role",
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  "Modify the role's details and access permissions",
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

  Widget _sectionCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color ??
            Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Divider(color: AppColors.grey200, thickness: 1),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }

  // ── Data scope (All Leads / All Deals) ─────────────────────────────────
  bool _allLeads = false;
  bool _allDeals = false;
  bool _allMasterClients = false;

  Widget _scopeCheck(String label, bool value, ValueChanged<bool> onChanged) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() => onChanged(!value)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(
              value: value,
              onChanged: (v) => setState(() => onChanged(v ?? false)),
              visualDensity: VisualDensity.compact,
            ),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  /// Checked -> staff of this role see every lead / deal / master client of the company.
  /// Unchecked -> only the ones they created (leads/deals: or follow up).
  Widget _buildScopeAccess() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Data Scope Access',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 0,
            children: [
              _scopeCheck('All Leads', _allLeads, (v) => _allLeads = v),
              _scopeCheck('All Deals', _allDeals, (v) => _allDeals = v),
              _scopeCheck(
                'All Master Clients',
                _allMasterClients,
                (v) => _allMasterClients = v,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFormFields(BoxConstraints constraints) {
    final double currentWidth = constraints.maxWidth;
    const double horizontalSpacing = 16.0;
    const double verticalSpacing = 8.0;

    const double minColumnWidth = 220.0;

    final bool canShowGrid =
        currentWidth >= (minColumnWidth * 2 + horizontalSpacing);

    final double itemWidth = canShowGrid
        ? (currentWidth - horizontalSpacing) / 2
        : currentWidth;

    return Form(
      key: _formKey,
      child: Wrap(
        spacing: horizontalSpacing,
        runSpacing: verticalSpacing,
        children: [
          SizedBox(
            width: itemWidth,
            child: FormFields(
              label: 'Role Name',
              controller: _roleNameController,
              hintText: 'Enter Role Name',
              isRequired: true,
              prefixIcon: const Icon(Iconsax.shield, size: 18),
              valid: (val) =>
                  val == null || val.isEmpty ? 'Role name is required' : null,
            ),
          ),
          SizedBox(width: itemWidth, child: _buildScopeAccess()),
          SizedBox(
            width: currentWidth,
            child: FormFields(
              label: 'Description',
              controller: _descriptionController,
              hintText: 'Enter Description',
              maxLines: 3,
            ),
          ),
        ],
      ),
    );
  }

  void _submitForm() async {
    if (_formKey.currentState!.validate()) {
      try {
        futureLoading(context);

        final duplicateError = await RoleService.checkRoleNameExists(
          name: _roleNameController.text.trim(),
          excludeUid: widget.uid,
        );
        if (duplicateError != null) {
          if (Navigator.canPop(context)) Navigator.pop(context);
          FlushBar.show(context, duplicateError, isSuccess: false);
          return;
        }

        var reducedRows = _rows
            .where(
              (row) =>
                  row.canView ||
                  row.canCreate ||
                  row.canEdit ||
                  row.canDelete ||
                  row.canExport ||
                  row.canImport,
            )
            .toList();
        RoleModel roleModel = RoleModel(
          name: _roleNameController.text.trim(),
          description: _descriptionController.text.trim(),
          permissions: reducedRows,
          allLeads: _allLeads,
          allDeals: _allDeals,
          allMasterClients: _allMasterClients,
          createdBy: await Spdb.getUser(),
        );

        await RoleService.editRole(uid: widget.uid, role: roleModel);
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
        Navigator.pop(context, true);

        FlushBar.show(context, 'Role updated successfully', isSuccess: true);
      } catch (e, st) {
        await ErrorService.recordError(e, st);
        debugPrint("${e.toString()}, ${st.toString()}");
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
        FlushBar.show(
          context,
          e.toString(),
          isSuccess: false,
          error: e,
          stackTrace: st,
        );
      }
    }
  }
}