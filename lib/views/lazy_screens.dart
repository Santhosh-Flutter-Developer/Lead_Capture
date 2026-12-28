// Screens that the web app downloads only when they are first opened.
// Use Lazy<Name> instead of <Name> outside these screens: one direct
// reference from startup code puts that screen back into main.dart.js.
import 'package:flutter/material.dart';

import '/views/screens/creations/admin/listing/admin_listing.dart'
    deferred as admin_listing
    show AdminListing;
import '/views/screens/creations/roles/listing/roles_listing.dart'
    deferred as roles_listing
    show RolesListing;
import '/views/screens/creations/designation/listing/designation_listing.dart'
    deferred as designation_listing
    show DesignationListing;
import '/views/screens/creations/department/listing/department_listing.dart'
    deferred as department_listing
    show DepartmentListing;
import '/views/screens/creations/sub_department/listing/sub_department_listing.dart'
    deferred as sub_department_listing
    show SubDepartmentListing;
import '/views/screens/creations/employee/listing/employee_listing.dart'
    deferred as employee_listing
    show EmployeeListing;
import '/views/screens/creations/lead_category/listing/lead_category_listing.dart'
    deferred as lead_category_listing
    show LeadCategoryListing;
import '/views/screens/creations/lead_status/listing/lead_status_listing.dart'
    deferred as lead_status_listing
    show LeadStatusListing;
import '/views/screens/creations/lead_source/listing/lead_source_listing.dart'
    deferred as lead_source_listing
    show LeadSourceListing;
import '/views/screens/creations/payment_mode/listing/payment_mode_listing.dart'
    deferred as payment_mode_listing
    show PaymentModeListing;
import '/views/screens/creations/lead_priority/listing/lead_priority_listing.dart'
    deferred as lead_priority_listing
    show LeadPriorityListing;
import '/views/screens/creations/workflow_status/workflow_status_listing.dart'
    deferred as task_status_listing
    show TaskStatusListing;
import '/views/screens/creations/workflow_status/workflow_status_listing.dart'
    deferred as ticket_status_listing
    show TicketStatusListing;
import '/views/screens/creations/deal_status/listing/deal_status_listing.dart'
    deferred as deal_status_listing
    show DealStatusListing;
import '/views/screens/leads/listing/lead_listing.dart'
    deferred as leads_listing
    show LeadsListing;
import '/views/screens/deals/listing/deals_listing.dart'
    deferred as deals_listing
    show DealsListing;
import '/views/screens/deal_requests/deal_requests_listing.dart'
    deferred as deal_requests_listing
    show DealRequestsListing;
import '/views/screens/master_clients/master_client_listing.dart'
    deferred as master_client_listing
    show MasterClientListing;
import '/views/screens/master_companies/master_company_listing.dart'
    deferred as master_company_listing
    show MasterCompanyListing;
import '/views/screens/payments/payment_listing.dart'
    deferred as payment_listing
    show PaymentListing;
import '/views/screens/payment_report/payment_report_page.dart'
    deferred as payment_report_page
    show PaymentReportPage;
import '/views/screens/expense/expense_category_listing.dart'
    deferred as expense_category_listing
    show ExpenseCategoryListing;
import '/views/screens/expense/expense_listing.dart'
    deferred as expense_listing
    show ExpenseListing;
import '/views/screens/expense/expense_report_page.dart'
    deferred as expense_report_page
    show ExpenseReportPage;
import '/views/screens/project_updations/project_updation_listing.dart'
    deferred as project_updation_listing
    show ProjectUpdationListing;
import '/views/screens/projects/listing/projects_listing.dart'
    deferred as projects_listing
    show ProjectsListing;
import '/views/screens/tasks/listing/tasks_listing.dart'
    deferred as tasks_listing
    show TasksListing;
import '/views/screens/tickets/listing/tickets_listing.dart'
    deferred as tickets_listing
    show TicketsListing;
import '/views/screens/chat/listing/chat_listing.dart'
    deferred as chat_listing
    show ChatListing;
import '/views/screens/calendar/listing/calendar_event_screen.dart'
    deferred as calendar_event_screen
    show CalendarEventScreen;
import '/views/screens/notifications/notifications.dart'
    deferred as notifications_listing
    show NotificationsListing;
import '/views/screens/developer/src/developer.dart'
    deferred as developer
    show Developer;
import '/views/screens/settings/src/settings.dart'
    deferred as settings
    show Settings;
import '/views/screens/loginlogs/login_logs.dart'
    deferred as login_logs_listing
    show LoginLogsListing;
import '/views/screens/activitylogs/activity_logs.dart'
    deferred as activity_logs_listing
    show ActivityLogsListing;
import '/views/screens/download/download_history.dart'
    deferred as download_history
    show DownloadHistory;
import '/views/screens/feed/src/listing/feed_listing.dart'
    deferred as feed_listing
    show FeedListing;

/// Android / iOS / desktop: load everything before runApp, so screens there
/// open exactly as before. (The code is already inside the app.)
Future<void> preloadLazyScreens() => Future.wait([
  _load('AdminListing', admin_listing.loadLibrary),
  _load('RolesListing', roles_listing.loadLibrary),
  _load('DesignationListing', designation_listing.loadLibrary),
  _load('DepartmentListing', department_listing.loadLibrary),
  _load('SubDepartmentListing', sub_department_listing.loadLibrary),
  _load('EmployeeListing', employee_listing.loadLibrary),
  _load('LeadCategoryListing', lead_category_listing.loadLibrary),
  _load('LeadStatusListing', lead_status_listing.loadLibrary),
  _load('LeadSourceListing', lead_source_listing.loadLibrary),
  _load('PaymentModeListing', payment_mode_listing.loadLibrary),
  _load('LeadPriorityListing', lead_priority_listing.loadLibrary),
  _load('TaskStatusListing', task_status_listing.loadLibrary),
  _load('TicketStatusListing', ticket_status_listing.loadLibrary),
  _load('DealStatusListing', deal_status_listing.loadLibrary),
  _load('LeadsListing', leads_listing.loadLibrary),
  _load('DealsListing', deals_listing.loadLibrary),
  _load('DealRequestsListing', deal_requests_listing.loadLibrary),
  _load('MasterClientListing', master_client_listing.loadLibrary),
  _load('MasterCompanyListing', master_company_listing.loadLibrary),
  _load('PaymentListing', payment_listing.loadLibrary),
  _load('PaymentReportPage', payment_report_page.loadLibrary),
  _load('ExpenseCategoryListing', expense_category_listing.loadLibrary),
  _load('ExpenseListing', expense_listing.loadLibrary),
  _load('ExpenseReportPage', expense_report_page.loadLibrary),
  _load('ProjectUpdationListing', project_updation_listing.loadLibrary),
  _load('ProjectsListing', projects_listing.loadLibrary),
  _load('TasksListing', tasks_listing.loadLibrary),
  _load('TicketsListing', tickets_listing.loadLibrary),
  _load('ChatListing', chat_listing.loadLibrary),
  _load('CalendarEventScreen', calendar_event_screen.loadLibrary),
  _load('NotificationsListing', notifications_listing.loadLibrary),
  _load('Developer', developer.loadLibrary),
  _load('Settings', settings.loadLibrary),
  _load('LoginLogsListing', login_logs_listing.loadLibrary),
  _load('ActivityLogsListing', activity_logs_listing.loadLibrary),
  _load('DownloadHistory', download_history.loadLibrary),
  _load('FeedListing', feed_listing.loadLibrary),
]);

final Set<String> _loaded = {};

Future<void> _load(String id, Future<void> Function() load) async {
  await load();
  _loaded.add(id);
}

class _Deferred extends StatefulWidget {
  final String id;
  final Future<void> Function() load;
  final Widget Function() builder;
  const _Deferred(this.id, this.load, this.builder);

  @override
  State<_Deferred> createState() => _DeferredState();
}

class _DeferredState extends State<_Deferred> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (!_loaded.contains(widget.id)) _start();
  }

  Future<void> _start() async {
    try {
      await _load(widget.id, widget.load);
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Failed to load ${widget.id}: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loaded.contains(widget.id)) return widget.builder();
    return Material(
      child: Center(
        child: _failed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Could not load this page. Check your internet or reload.'),
                  TextButton(
                    onPressed: () {
                      setState(() => _failed = false);
                      _start();
                    },
                    child: const Text('Retry'),
                  ),
                ],
              )
            : const CircularProgressIndicator(),
      ),
    );
  }
}

class LazyAdminListing extends StatelessWidget {
  const LazyAdminListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'AdminListing',
    admin_listing.loadLibrary,
    () => admin_listing.AdminListing(),
  );
}

class LazyRolesListing extends StatelessWidget {
  const LazyRolesListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'RolesListing',
    roles_listing.loadLibrary,
    () => roles_listing.RolesListing(),
  );
}

class LazyDesignationListing extends StatelessWidget {
  const LazyDesignationListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'DesignationListing',
    designation_listing.loadLibrary,
    () => designation_listing.DesignationListing(),
  );
}

class LazyDepartmentListing extends StatelessWidget {
  const LazyDepartmentListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'DepartmentListing',
    department_listing.loadLibrary,
    () => department_listing.DepartmentListing(),
  );
}

class LazySubDepartmentListing extends StatelessWidget {
  const LazySubDepartmentListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'SubDepartmentListing',
    sub_department_listing.loadLibrary,
    () => sub_department_listing.SubDepartmentListing(),
  );
}

class LazyEmployeeListing extends StatelessWidget {
  const LazyEmployeeListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'EmployeeListing',
    employee_listing.loadLibrary,
    () => employee_listing.EmployeeListing(),
  );
}

class LazyLeadCategoryListing extends StatelessWidget {
  const LazyLeadCategoryListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'LeadCategoryListing',
    lead_category_listing.loadLibrary,
    () => lead_category_listing.LeadCategoryListing(),
  );
}

class LazyLeadStatusListing extends StatelessWidget {
  const LazyLeadStatusListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'LeadStatusListing',
    lead_status_listing.loadLibrary,
    () => lead_status_listing.LeadStatusListing(),
  );
}

class LazyLeadSourceListing extends StatelessWidget {
  const LazyLeadSourceListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'LeadSourceListing',
    lead_source_listing.loadLibrary,
    () => lead_source_listing.LeadSourceListing(),
  );
}

class LazyPaymentModeListing extends StatelessWidget {
  const LazyPaymentModeListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'PaymentModeListing',
    payment_mode_listing.loadLibrary,
    () => payment_mode_listing.PaymentModeListing(),
  );
}

class LazyLeadPriorityListing extends StatelessWidget {
  const LazyLeadPriorityListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'LeadPriorityListing',
    lead_priority_listing.loadLibrary,
    () => lead_priority_listing.LeadPriorityListing(),
  );
}

class LazyTaskStatusListing extends StatelessWidget {
  const LazyTaskStatusListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'TaskStatusListing',
    task_status_listing.loadLibrary,
    () => task_status_listing.TaskStatusListing(),
  );
}

class LazyTicketStatusListing extends StatelessWidget {
  const LazyTicketStatusListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'TicketStatusListing',
    ticket_status_listing.loadLibrary,
    () => ticket_status_listing.TicketStatusListing(),
  );
}

class LazyDealStatusListing extends StatelessWidget {
  const LazyDealStatusListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'DealStatusListing',
    deal_status_listing.loadLibrary,
    () => deal_status_listing.DealStatusListing(),
  );
}

class LazyLeadsListing extends StatelessWidget {
  final bool showAppBar;
  const LazyLeadsListing({super.key, this.showAppBar = true});

  @override
  Widget build(BuildContext context) => _Deferred(
    'LeadsListing',
    leads_listing.loadLibrary,
    () => leads_listing.LeadsListing(showAppBar: showAppBar),
  );
}

class LazyDealsListing extends StatelessWidget {
  final bool showAppBar;
  final String? focusDealUid;
  const LazyDealsListing({super.key, this.showAppBar = true, this.focusDealUid});

  @override
  Widget build(BuildContext context) => _Deferred(
    'DealsListing',
    deals_listing.loadLibrary,
    () => deals_listing.DealsListing(showAppBar: showAppBar, focusDealUid: focusDealUid),
  );
}

class LazyDealRequestsListing extends StatelessWidget {
  final bool showAppBar;
  const LazyDealRequestsListing({super.key, this.showAppBar = false});

  @override
  Widget build(BuildContext context) => _Deferred(
    'DealRequestsListing',
    deal_requests_listing.loadLibrary,
    () => deal_requests_listing.DealRequestsListing(showAppBar: showAppBar),
  );
}

class LazyMasterClientListing extends StatelessWidget {
  const LazyMasterClientListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'MasterClientListing',
    master_client_listing.loadLibrary,
    () => master_client_listing.MasterClientListing(),
  );
}

class LazyMasterCompanyListing extends StatelessWidget {
  const LazyMasterCompanyListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'MasterCompanyListing',
    master_company_listing.loadLibrary,
    () => master_company_listing.MasterCompanyListing(),
  );
}

class LazyPaymentListing extends StatelessWidget {
  const LazyPaymentListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'PaymentListing',
    payment_listing.loadLibrary,
    () => payment_listing.PaymentListing(),
  );
}

class LazyPaymentReportPage extends StatelessWidget {
  const LazyPaymentReportPage({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'PaymentReportPage',
    payment_report_page.loadLibrary,
    () => payment_report_page.PaymentReportPage(),
  );
}

class LazyExpenseCategoryListing extends StatelessWidget {
  const LazyExpenseCategoryListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'ExpenseCategoryListing',
    expense_category_listing.loadLibrary,
    () => expense_category_listing.ExpenseCategoryListing(),
  );
}

class LazyExpenseListing extends StatelessWidget {
  const LazyExpenseListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'ExpenseListing',
    expense_listing.loadLibrary,
    () => expense_listing.ExpenseListing(),
  );
}

class LazyExpenseReportPage extends StatelessWidget {
  const LazyExpenseReportPage({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'ExpenseReportPage',
    expense_report_page.loadLibrary,
    () => expense_report_page.ExpenseReportPage(),
  );
}

class LazyProjectUpdationListing extends StatelessWidget {
  final bool showAppBar;
  const LazyProjectUpdationListing({super.key, this.showAppBar = true});

  @override
  Widget build(BuildContext context) => _Deferred(
    'ProjectUpdationListing',
    project_updation_listing.loadLibrary,
    () => project_updation_listing.ProjectUpdationListing(showAppBar: showAppBar),
  );
}

class LazyProjectsListing extends StatelessWidget {
  const LazyProjectsListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'ProjectsListing',
    projects_listing.loadLibrary,
    () => projects_listing.ProjectsListing(),
  );
}

class LazyTasksListing extends StatelessWidget {
  const LazyTasksListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'TasksListing',
    tasks_listing.loadLibrary,
    () => tasks_listing.TasksListing(),
  );
}

class LazyTicketsListing extends StatelessWidget {
  const LazyTicketsListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'TicketsListing',
    tickets_listing.loadLibrary,
    () => tickets_listing.TicketsListing(),
  );
}

class LazyChatListing extends StatelessWidget {
  final String currentUserUid;
  final String? selectedChatUid;
  const LazyChatListing({super.key, required this.currentUserUid, this.selectedChatUid});

  @override
  Widget build(BuildContext context) => _Deferred(
    'ChatListing',
    chat_listing.loadLibrary,
    () => chat_listing.ChatListing(currentUserUid: currentUserUid, selectedChatUid: selectedChatUid),
  );
}

class LazyCalendarEventScreen extends StatelessWidget {
  final bool showAppbar;
  const LazyCalendarEventScreen({super.key, this.showAppbar = false});

  @override
  Widget build(BuildContext context) => _Deferred(
    'CalendarEventScreen',
    calendar_event_screen.loadLibrary,
    () => calendar_event_screen.CalendarEventScreen(showAppbar: showAppbar),
  );
}

class LazyNotificationsListing extends StatelessWidget {
  final bool showAppbar;
  const LazyNotificationsListing({super.key, this.showAppbar = true});

  @override
  Widget build(BuildContext context) => _Deferred(
    'NotificationsListing',
    notifications_listing.loadLibrary,
    () => notifications_listing.NotificationsListing(showAppbar: showAppbar),
  );
}

class LazyDeveloper extends StatelessWidget {
  final bool showAppbar;
  const LazyDeveloper({super.key, this.showAppbar = true});

  @override
  Widget build(BuildContext context) => _Deferred(
    'Developer',
    developer.loadLibrary,
    () => developer.Developer(showAppbar: showAppbar),
  );
}

class LazySettings extends StatelessWidget {
  final bool showAppbar;
  final Function(bool)? onThemeChanged;
  const LazySettings({super.key, this.showAppbar = true, this.onThemeChanged});

  @override
  Widget build(BuildContext context) => _Deferred(
    'Settings',
    settings.loadLibrary,
    () => settings.Settings(showAppbar: showAppbar, onThemeChanged: onThemeChanged),
  );
}

class LazyLoginLogsListing extends StatelessWidget {
  final bool showAppbar;
  const LazyLoginLogsListing({super.key, required this.showAppbar});

  @override
  Widget build(BuildContext context) => _Deferred(
    'LoginLogsListing',
    login_logs_listing.loadLibrary,
    () => login_logs_listing.LoginLogsListing(showAppbar: showAppbar),
  );
}

class LazyActivityLogsListing extends StatelessWidget {
  final bool showAppbar;
  const LazyActivityLogsListing({super.key, required this.showAppbar});

  @override
  Widget build(BuildContext context) => _Deferred(
    'ActivityLogsListing',
    activity_logs_listing.loadLibrary,
    () => activity_logs_listing.ActivityLogsListing(showAppbar: showAppbar),
  );
}

class LazyDownloadHistory extends StatelessWidget {
  final bool showAppbar;
  const LazyDownloadHistory({super.key, required this.showAppbar});

  @override
  Widget build(BuildContext context) => _Deferred(
    'DownloadHistory',
    download_history.loadLibrary,
    () => download_history.DownloadHistory(showAppbar: showAppbar),
  );
}

class LazyFeedListing extends StatelessWidget {
  const LazyFeedListing({super.key});

  @override
  Widget build(BuildContext context) => _Deferred(
    'FeedListing',
    feed_listing.loadLibrary,
    () => feed_listing.FeedListing(),
  );
}