part of 'main_screen.dart';

/// What a notification should open inside the desktop/web shell
/// (side menu + top bar stay visible).
class ShellTarget {
  /// Side-menu title, exactly as used by `DesktopMainScreen._buildMainContent`
  /// ('Chats', 'Tasks', 'Calendar', ...).
  final String menu;

  /// Chat to pre-select when [menu] is 'Chats'.
  final String? chatUid;

  /// Optional detail panel (task / lead / event ...) opened as a right-side
  /// sheet ON TOP of the shell, so the side menu and top bar remain visible.
  final Future<Widget?> Function()? detail;

  const ShellTarget(this.menu, {this.chatUid, this.detail});
}

class ShellRequest {
  final int id;
  final ShellTarget target;
  const ShellRequest(this.id, this.target);
}

/// Lets any screen (dashboard tiles, notification list, push-tap handler)
/// open a page INSIDE the desktop / web shell instead of pushing a new
/// full-screen route (which hides the side menu and top bar).
class ShellNavigator {
  ShellNavigator._();

  static final ValueNotifier<ShellRequest?> requests = ValueNotifier(null);
  static int _seq = 0;
  static int _attached = 0;

  /// The session's user type / role changed on the server (Make as Admin on
  /// or off, new role). The session is already rewritten by
  /// [SessionSyncService]; rebuild the whole shell so the menus and every
  /// permission follow the new access.
  static Future<void> applySessionChange(BuildContext context, bool isAdmin) async {
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true)
        .popUntil((route) => route is! PopupRoute);
    FlushBar.show(
      context,
      isAdmin
          ? 'You are now an Admin. Menus updated.'
          : 'Your access was updated. Menus refreshed.',
      isSuccess: true,
    );
    Navigate.routeReplace(context, MainScreen(isAdmin: isAdmin));
  }

  /// Navigator that lives inside the shell's content area (below the top bar,
  /// beside the side menu). Detail pages are pushed on it.
  static GlobalKey<NavigatorState>? _detailKey;

  static void attachDetailNavigator(GlobalKey<NavigatorState> key) =>
      _detailKey = key;
  static void detachDetailNavigator(GlobalKey<NavigatorState> key) {
    if (identical(_detailKey, key)) _detailKey = null;
  }

  /// Opens [page] (lead / deal / task / ticket / event view ...) as a full
  /// page INSIDE the content area, so the side menu and top bar stay visible
  /// and Back returns to the previous screen (web). Native desktop keeps its
  /// side dialog; mobile layouts get a normal pushed route.
  static Future<T?> openPage<T>(BuildContext context, Widget page) {
    // Native desktop apps keep the right-side dialog panel (as before).
    if (kIsDesktop) {
      return GeneralDialog.showRTLSheet(context, page).then((v) => v as T?);
    }
    final nav = isActive ? _detailKey?.currentState : null;
    if (nav != null) {
      // Called from a dialog / side sheet that is covering the shell: close
      // it first, otherwise the page would open hidden behind it.
      if (ModalRoute.of(context) is PopupRoute) {
        Navigator.of(context, rootNavigator: true)
            .popUntil((route) => route is! PopupRoute);
      }
      return nav.push<T>(MaterialPageRoute<T>(builder: (_) => page));
    }
    return Navigator.of(context).push<T>(
      MaterialPageRoute<T>(builder: (_) => page),
    );
  }

  /// True while the desktop/web shell (side menu + header) is on screen.
  static bool get isActive => _attached > 0;

  static void attach() => _attached++;
  static void detach() {
    if (_attached > 0) _attached--;
  }

  /// Returns false when the shell is not mounted (mobile layout) so callers
  /// can fall back to their old push-a-route behaviour.
  static bool open(ShellTarget target) {
    if (!isActive) return false;
    requests.value = ShellRequest(++_seq, target);
    return true;
  }

  /// Opens the page for an in-app [NotificationModel]. Returns true when the
  /// shell handled it.
  static Future<bool> openFromNotification(NotificationModel n) async {
    if (!isActive) return false;
    final data = <String, dynamic>{...n.payload};
    final cid = n.collectionId?.trim() ?? '';
    if (cid.isNotEmpty) data.putIfAbsent('collectionId', () => cid);
    final target = resolve(n.type?.name ?? '', data);
    if (target == null) return false;
    return open(target);
  }

  /// Opens the page for a push / socket payload map.
  static bool openFromPayload(Map<String, dynamic> message) {
    final target = resolve((message['type'] ?? '').toString(), message);
    if (target == null) return false;
    return open(target);
  }

  // ── Resolution ───────────────────────────────────────────────────────────

  /// Reads the first non-empty [keys] value from [data] or from its nested
  /// `payload` (Map or JSON string).
  static String _val(Map<String, dynamic> data, List<String> keys) {
    String pick(Map m) {
      for (final k in keys) {
        final v = m[k];
        if (v != null && v.toString().isNotEmpty && v.toString() != 'null') {
          return v.toString();
        }
      }
      return '';
    }

    final direct = pick(data);
    if (direct.isNotEmpty) return direct;
    try {
      var p = data['payload'];
      if (p is String && p.trim().startsWith('{')) p = json.decode(p);
      if (p is Map) return pick(p);
    } catch (_) {}
    return '';
  }

  /// Maps a notification (type + ids in its payload) to a menu + optional
  /// detail panel. Returns null for types that have no page (info, alert...).
  static ShellTarget? resolve(String rawType, Map<String, dynamic> data) {
    var type = rawType.toLowerCase();
    // The API mapper turns unknown server types (e.g. "event") into `info`
    // and keeps the original name in payload.rawType.
    final raw = _val(data, ['rawType']).toLowerCase();
    if ((type.isEmpty || type == 'info') && raw.isNotEmpty) type = raw;

    final taskId = _val(data, ['taskId', 'task_id']);
    final ticketId = _val(data, ['ticketId', 'ticket_id']);
    final leadId = _val(data, ['leadId', 'lead_id']);
    final dealId = _val(data, ['dealId', 'deal_id']);
    final eventId = _val(data, ['eventId', 'event_id']);
    final chatId = _val(data, [
      'chatId',
      'chatUid',
      'chat_uid',
      'collectionId',
    ]);

    // A ticketId always wins (existing behaviour).
    if (ticketId.isNotEmpty || type == 'ticket') {
      return ShellTarget(
        'Tickets',
        detail: ticketId.isEmpty
            ? null
            : () async => TicketView(uid: ticketId),
      );
    }

    if (type == 'chat') {
      return ShellTarget('Chats', chatUid: chatId.isEmpty ? null : chatId);
    }

    if (type == 'task') {
      return ShellTarget(
        'Tasks',
        detail: taskId.isEmpty ? null : () async => TaskView(uid: taskId),
      );
    }

    if (type == 'lead') {
      return ShellTarget(
        'Leads',
        detail: leadId.isEmpty
            ? null
            : () async {
                final lead = await LeadService.getLead(uid: leadId);
                return LeadsViewPage(lead: lead);
              },
      );
    }

    // Staff raised an edit request -> Super Admin lands on Deal Requests.
    // (approved / rejected notifications carry dealId and open that deal.)
    final dealAction = _val(data, ['action']);
    if (type == 'deal' && dealAction == 'edit_request') {
      return const ShellTarget('Deal Requests');
    }

    if (type == 'deal') {
      return ShellTarget(
        'Deals',
        detail: dealId.isEmpty
            ? null
            : () async {
                final deal = await DealService.getDeal(uid: dealId);
                return DealsViewPage(deal: deal);
              },
      );
    }

    if (type.contains('event') ||
        type.contains('calendar') ||
        eventId.isNotEmpty) {
      return ShellTarget(
        'Calendar',
        detail: eventId.isEmpty
            ? null
            : () async {
                final event = await EventService.getEvent(uid: eventId);
                return EventViewPage(event: event);
              },
      );
    }

    if (type == 'feed') return const ShellTarget('Feed');
    if (type == 'project') return const ShellTarget('Projects');

    // Unknown type but the payload still points at something.
    if (taskId.isNotEmpty) return resolve('task', data);
    if (leadId.isNotEmpty) return resolve('lead', data);
    if (dealId.isNotEmpty) return resolve('deal', data);
    if (chatId.isNotEmpty && type.isEmpty) return resolve('chat', data);

    return null;
  }
}