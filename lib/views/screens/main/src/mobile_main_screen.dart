part of 'main_screen.dart';

class MobileMainScreen extends StatefulWidget {
  final bool isAdmin;

  const MobileMainScreen({super.key, required this.isAdmin});

  @override
  State<MobileMainScreen> createState() => _MobileMainScreenState();
}

class _MobileMainScreenState extends State<MobileMainScreen> {
  late Future _future;
  late String _currentUserUid;
  EmployeeModel? _employeeModel;
  AdminModel? _adminModel;
  int _currentIndex = 0;
  // Tabs visited before the current one, for the back button.
  final List<int> _tabHistory = [];
  String? _companyLogoUrl;

  // Every possible bottom-bar tab. `perm` is the role-permission page that
  // needs View access for the tab to show (null = always shown).
  static const _allItems = <Map<String, Object?>>[
    {"icon": Iconsax.status_up, "label": "Dashboard", "perm": "Dashboard"},
    {"icon": Iconsax.graph, "label": "Leads", "perm": "Leads"},
    {"icon": Iconsax.grid_lock, "label": "Deals", "perm": "Deals"},
    {"icon": Iconsax.menu, "label": "Menu", "perm": null},
  ];

  // Tabs this user may see (filled in _init; Menu is always there).
  List<Map<String, Object?>> items = [_allItems.last];

  int _syncToken = 0;

  @override
  void initState() {
    _future = _init();
    // Follow Make-as-Admin / role changes made on the server without a re-login.
    _syncToken = SessionSyncService.start(
      (isAdmin) => ShellNavigator.applySessionChange(context, isAdmin),
    );
    super.initState();
    // Reopen the chat if Android restarted the app during camera / file pick.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AttachRecovery.resume(context);
    });
  }

  @override
  void dispose() {
    SessionSyncService.stop(_syncToken);
    super.dispose();
  }

  Future<void> _init() async {
    try {
      if (mounted) {
        _currentUserUid = await Spdb.getUid() ?? '';
        var user = await Spdb.getUser();

        _companyLogoUrl = await Spdb.getCompanyLogo();

        if (user.userType == UserType.admin) {
          _adminModel = await Spdb.getAdmin();
        } else {
          _employeeModel = await Spdb.getEmployee();
        }

        // Bottom bar follows the role: a tab without View permission is hidden
        // (admins see everything).
        final perms = await MenuService.getUserPermissions();
        items = _allItems.where((i) {
          final perm = i['perm'] as String?;
          return perm == null || widget.isAdmin || perms.contains(perm);
        }).toList();
        if (_currentIndex >= items.length) _currentIndex = 0;
        setState(() {});
      }
    } catch (e, st) {
      await ErrorService.recordError(e, st);
    }
  }

  final String _selectedMenu = 'Dashboard';

  Widget _buildMainContentMobile() {
    final label = items[_currentIndex]['label'] as String;
    switch (label) {
      case 'Dashboard':
        return BlocProvider(
          create: (context) => DashboardBloc(
            dashboard: DashboardService(),
            userId: _currentUserUid,
            isAdmin: widget.isAdmin,
          )..add(LoadDashboardEvent(filter: 'all')),
          child: Dashboard(isAdmin: widget.isAdmin),
        );
      case 'Leads':
        return const LazyLeadsListing(showAppBar: false);
      case 'Deals':
        return const LazyDealsListing(showAppBar: false);
      case 'Menu':
        return const MobileMenu();
      default:
        return Center(
          child: Text(
            "Content for $_selectedMenu",
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        );
    }
  }

  void _selectTab(int index) {
    if (index == _currentIndex) return;
    _tabHistory.add(_currentIndex);
    recordBrowserStep();
    setState(() => _currentIndex = index);
  }

  /// Back button: previous tab, then the launcher (web / desktop) or the
  /// exit confirmation (phone app).
  void _onBack() {
    if (_tabHistory.isNotEmpty) {
      setState(() => _currentIndex = _tabHistory.removeLast());
    } else if (kIsMobile) {
      ShowDialogs().showExitConfirmationDialog(context);
    } else {
      Navigate.routeReplace(context, const RouteScreen());
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: kIsWindows,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _onBack();
      },
      child: _buildShell(context),
    );
  }

  Widget _buildShell(BuildContext context) {
    return FutureBuilder(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Splash();
        } else if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Text(
                'Error: ${snapshot.error}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(
            centerTitle: false,
            leadingWidth: 50,
            leading: InkWell(
              onTap: () async {
                final user = await Spdb.getUser();

                if (user.userType == UserType.admin) {
                  final admin = await Spdb.getAdmin();

                  if (admin != null && context.mounted) {
                    Navigate.route(context, AdminProfile(admin: admin));
                  }
                } else {
                  Navigate.route(context, const Profile());
                }
              },
              child: Padding(
                padding: const EdgeInsets.only(left: 8.0),
                child: Center(
                  child: CircleAvatar(
                    radius: 20, // Slightly smaller for standard AppBar leading
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    // 1. Try to load the Network Image
                    backgroundImage:
                        (_companyLogoUrl != null && _companyLogoUrl!.isNotEmpty)
                        ? NetworkImage(_companyLogoUrl!)
                        : null,
                    // 2. Fallback child if backgroundImage is null or loading
                    child: (_companyLogoUrl == null || _companyLogoUrl!.isEmpty)
                        ? Text(
                            _employeeModel?.name.isNotEmpty == true
                                ? _employeeModel!.name[0].toUpperCase()
                                : _adminModel?.name.isNotEmpty == true
                                ? _adminModel!.name[0].toUpperCase()
                                : 'U',
                            style: Theme.of(context).textTheme.bodySmall,
                          )
                        : null,
                  ),
                ),
              ),
            ),
            title: Text(items[_currentIndex]['label'] as String),
            actions: [
              IconButton(
                icon: Icon(Iconsax.logout),
                onPressed: () => logout(context),
                tooltip: 'Logout',
              ),
              IconButton(
                icon: Icon(Iconsax.notification),
                onPressed: () =>
                    Navigate.route(context, LazyNotificationsListing()),
                tooltip: 'Notifications',
              ),
            ],
          ),
          // drawer: const MobileSidebar(),
          body: _buildMainContentMobile(),
          bottomNavigationBar: SelectionContainer.disabled(
            child: BottomAppBar(
            elevation: 0,
            color: Theme.of(context).colorScheme.surface,
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: 64,
                child: Row(
                  children: List.generate(
                    items.length,
                    (index) => _navItem(index),
                  ),
                ),
              ),
            ),
          ),
          ),
        );
      },
    );
  }

  Widget _navItem(int index) {
    final bool selected = index == _currentIndex;
    final icon = items[index]["icon"] as IconData;
    final label = items[index]["label"] as String;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _selectTab(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Icon(
                icon,
                size: 24,
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: 8),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: selected
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            SizedBox(height: 6),
            Flexible(
              child: AnimatedOpacity(
                duration: Duration(milliseconds: 220),
                opacity: selected ? 1.0 : 0.0,
                child: AnimatedContainer(
                  duration: Duration(milliseconds: 200),
                  height: 6,
                  width: 6,
                  transform: Matrix4.diagonal3Values(
                    selected ? 1.0 : 0.4,
                    selected ? 1.0 : 0.4,
                    1.0,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}