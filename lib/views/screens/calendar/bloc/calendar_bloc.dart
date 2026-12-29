import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';
import '/services/services.dart';
import '/constants/constants.dart';
import '/models/models.dart';
part 'calendar_event.dart';
part 'calendar_state.dart';

/// Calendar BLoC – data comes from calendar.php (events) plus the migrated
/// task / lead / deal / ticket services, re-fetched after writes and polled.
class CalendarBloc extends Bloc<CalendarCalendar, CalendarState> {
  List<EventModel> allEvents = [];
  List<TaskModel> allTasks = [];
  List<LeadModel> allLeads = [];
  List<DealModel> allDeals = [];
  List<CustomerTicketModel> allTickets = [];

  CalendarBloc() : super(CalendarLoading()) {
    on<StreamCalendar>(_streamCalendar);
  }

  Future<void> _streamCalendar(
    StreamCalendar event,
    Emitter<CalendarState> emit,
  ) async {
    emit(CalendarLoading());
    final currentUser = await Spdb.getUser();
    final isAdmin = currentUser.userType == UserType.admin;

    // Staff need the module's View permission (admins see everything).
    Future<bool> canView(String page) async =>
        isAdmin ||
        ((await PermissionService.getPermissions(page))?.canView ?? false);
    final allowed = await Future.wait([
      canView('Tasks'),
      canView('Leads'),
      canView('Deals'),
      canView('Tickets'),
    ]);
    final canTasks = allowed[0];
    final canLeads = allowed[1];
    final canDeals = allowed[2];
    final canTickets = allowed[3];

    // Tasks / tickets: staff must also be in at least one of Assign To,
    // Participants, Observers or Created By.
    bool isInvolved(List<List<String>> fields) =>
        isAdmin || fields.any((uids) => uids.contains(currentUser.uid));
    // Leads and deals are not filtered further here: leads.php / deals.php
    // already scope them.
    // Events: only the creator sees them.
    bool isEventVisible(UserDataModel createdBy) => createdBy.uid == currentUser.uid;

    await emit.forEach<List<List<dynamic>>>(
      ApiLive.watch({'calendar', 'tasks', 'leads', 'deals', 'tickets'}, () async {
        final r = await Future.wait([
          EventService.getAllEvents(),
          canTasks ? TaskService.getAllTasks() : Future.value(<TaskModel>[]),
          canLeads ? LeadService.getAllLeads() : Future.value(<LeadModel>[]),
          canDeals ? DealService.getAllDeals() : Future.value(<DealModel>[]),
          canTickets
              ? TicketService.getAllTickets()
              : Future.value(<CustomerTicketModel>[]),
        ]);
        return [
          (r[0] as List<EventModel>).where((e) => isEventVisible(e.createdBy)).toList(),
          (r[1] as List<TaskModel>)
              .where((t) => isInvolved(
                  [t.assignees, t.participants, t.observers, t.createdBy]))
              .toList(),
          r[2] as List<LeadModel>,
          r[3] as List<DealModel>,
          (r[4] as List<CustomerTicketModel>)
              .where((t) => isInvolved(
                  [t.assignTo, t.participants, t.observers, t.createdBy]))
              .toList(),
        ];
      }),
      onData: (d) => CalendarLoaded(
        allEvents = d[0] as List<EventModel>,
        allTasks = d[1] as List<TaskModel>,
        allLeads = d[2] as List<LeadModel>,
        allDeals = d[3] as List<DealModel>,
        allTickets = d[4] as List<CustomerTicketModel>,
      ),
      onError: (error, stackTrace) => CalendarError("Failed to load calendar: $error"),
    );
  }
}