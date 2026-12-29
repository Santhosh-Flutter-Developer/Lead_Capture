import '/utils/src/server_clock.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '/models/models.dart';
import '/services/api/api.dart';
import '/services/services.dart';

/// Chat via chats.php (REST, polled – the backend has no realtime channel).
/// Server rules: unread/seen is tracked server side (fetching `messages`
/// marks them read), group edit = name + members only, no threads, no typing
/// indicator, no per-message "delete for me".
class ChatService {
  // ── caches shared by the UI ────────────────────────────────────────────
  static final ValueNotifier<int> _unviewedCount = ValueNotifier<int>(0);
  static final ValueNotifier<Map<String, int>> _unviewedByChat =
      ValueNotifier<Map<String, int>>(<String, int>{});
  static Map<String, int> _rawUnviewed = <String, int>{};
  static String? _activeChatId;

  // ── "is the user really looking at the chat?" ──────────────────────────
  // A chat is only marked read when it is the open chat AND the app / browser
  // tab is in the foreground. Otherwise a chat left open in a hidden tab or a
  // minimised window silently marked every incoming message as read.
  static bool _appForeground = true;
  static _ChatLifecycleObserver? _lifecycleObserver;

  static bool _viewingChat(String chatUid) =>
      chatUid.isNotEmpty && _appForeground && _activeChatId == chatUid;

  static void _ensureLifecycleObserver() {
    if (_lifecycleObserver != null) return;
    final o = _ChatLifecycleObserver();
    _lifecycleObserver = o;
    WidgetsBinding.instance.addObserver(o);
  }

  static void _removeLifecycleObserver() {
    final o = _lifecycleObserver;
    if (o == null) return;
    WidgetsBinding.instance.removeObserver(o);
    _lifecycleObserver = null;
    _appForeground = true;
  }

  // ── "New messages" divider / unread highlight ──────────────────────────
  // The server marks messages read the moment the chat is fetched, so the
  // unread messages are captured BEFORE that happens and kept for the time
  // the chat stays open. They are dropped when the user leaves the chat (or
  // sends a message), which is what makes the divider disappear afterwards.
  static final ValueNotifier<Map<String, NewMessagesInfo>> _newMessages =
      ValueNotifier<Map<String, NewMessagesInfo>>(<String, NewMessagesInfo>{});
  static final Set<String> _anchorChecked = {};
  static final Map<String, Future<void>> _anchorFutures = {};

  static ValueListenable<Map<String, NewMessagesInfo>> newMessagesByChat() =>
      _newMessages;

  static NewMessagesInfo? newMessagesFor(String chatUid) =>
      _newMessages.value[chatUid];

  /// Hides the divider / highlight of [chatUid] (the messages stay read).
  static void dismissNewMessages(String chatUid) {
    if (_newMessages.value.containsKey(chatUid)) {
      _newMessages.value = Map<String, NewMessagesInfo>.from(_newMessages.value)
        ..remove(chatUid);
    }
  }

  static void _clearNewMessages(String chatUid) {
    _anchorChecked.remove(chatUid);
    _anchorFutures.remove(chatUid);
    dismissNewMessages(chatUid);
  }

  /// Captures (once per open session) which incoming messages are still
  /// unread for me. Must finish before anything marks the chat read.
  static Future<void> _ensureNewMessagesAnchor(String chatUid) {
    if (chatUid.isEmpty || !_viewingChat(chatUid)) return Future.value();
    if (_anchorChecked.contains(chatUid)) {
      return _anchorFutures[chatUid] ?? Future.value();
    }
    _anchorChecked.add(chatUid);
    final f = _captureNewMessages(chatUid).whenComplete(() {
      _anchorFutures.remove(chatUid);
    });
    _anchorFutures[chatUid] = f;
    return f;
  }

  static Future<void> _captureNewMessages(String chatUid) async {
    try {
      final me = (await Spdb.getUid())?.trim() ?? '';
      if (me.isEmpty) return;
      // markRead:false -> a pure look, nothing is marked read here.
      final list = await _fetchMessages(chatUid, markRead: false);
      if (!_viewingChat(chatUid)) return; // user already left the chat
      final unread = list.where((m) {
        final id = m.uid ?? '';
        if (id.isEmpty || m.senderId == me) return false;
        if ((m.senderName ?? '').trim().toLowerCase() == 'system') return false;
        if (m.deletedFor.contains(me)) return false;
        return !m.seenBy.contains(me);
      }).toList();
      if (unread.isEmpty) return; // keep whatever divider is already shown
      int key(MessagesModel m) => int.tryParse(m.uid ?? '') ?? 0;
      unread.sort((a, b) {
        final byId = key(a).compareTo(key(b));
        return byId != 0 ? byId : a.timestamp.compareTo(b.timestamp);
      });
      final info = NewMessagesInfo(
        anchorUid: unread.first.uid!,
        uids: unread.map((m) => m.uid!).toSet(),
      );
      _newMessages.value = Map<String, NewMessagesInfo>.from(_newMessages.value)
        ..[chatUid] = info;
    } catch (e) {
      debugPrint('capture new messages failed for $chatUid: $e');
    }
  }

  static void _onLifecycle(AppLifecycleState state) {
    final fg = state == AppLifecycleState.resumed;
    if (fg == _appForeground) return;
    _appForeground = fg;
    // Messages that arrive while away get their own divider on return.
    if (!fg && _activeChatId != null) _anchorChecked.remove(_activeChatId);
    _republishUnviewed();
    // Coming back to the app: the chat that is open is now really seen.
    final active = _activeChatId;
    if (fg && active != null && (_rawUnviewed[active] ?? 0) > 0) {
      markChatMessagesAsSeen(active);
    }
  }

  static List<ChatModel> _lastChats = [];
  static final Map<String, List<String>> _groupMembers = {};
  static final Map<String, List<MessagesModel>> _lastMessages = {};
  static final Map<String, Uint8List> _pendingBytes = {};
  static final Map<String, String> _drafts = {};
  static final ValueNotifier<int> draftRevision = ValueNotifier<int>(0);
  static String _draftOwnerUid = '';
  static bool _draftsLoaded = false;

  static Future<void> _ensureDraftsLoaded() async {
    final uid = (await Spdb.getUid()) ?? '';
    if (_draftsLoaded && _draftOwnerUid == uid) return;
    _draftOwnerUid = uid;
    _draftsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('chat_drafts_$uid');
      _drafts.clear();
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (k is String && v is String && v.trim().isNotEmpty) {
              _drafts[k] = v;
            }
          });
        }
      }
      draftRevision.value++;
    } catch (_) {}
  }

  static Future<void> _persistDrafts() async {
    try {
      final uid = _draftOwnerUid.isNotEmpty ? _draftOwnerUid : ((await Spdb.getUid()) ?? '');
      if (uid.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('chat_drafts_$uid', jsonEncode(_drafts));
    } catch (_) {}
  }

  static String getDraft(String chatId) => _drafts[chatId] ?? '';

  static void setDraft(String chatId, String text) {
    if (chatId.isEmpty) return;
    if (text.trim().isEmpty) {
      if (_drafts.remove(chatId) != null) {
        draftRevision.value++;
        _persistDrafts();
      }
    } else if (_drafts[chatId] != text) {
      _drafts[chatId] = text;
      draftRevision.value++;
      _persistDrafts();
    }
  }

  static void clearDraft(String chatId) {
    if (chatId.isEmpty) return;
    if (_drafts.remove(chatId) != null) {
      draftRevision.value++;
      _persistDrafts();
    }
  }

  // Name / photo of the other person of each direct chat, straight from the
  // threads API. The chat list normally resolves these from the local user
  // cache; when that cache is empty or not synced yet (e.g. "Not synced yet"
  // on a fresh Windows/web session) the list showed blank names and avatars.
  static final Map<String, String> _peerNames = {};
  static final Map<String, String> _peerAvatars = {};
  static String? peerName(String uid) {
    final n = _peerNames[uid];
    return (n == null || n.isEmpty) ? null : n;
  }

  static String? peerAvatar(String uid) {
    final a = _peerAvatars[uid];
    return (a == null || a.isEmpty) ? null : a;
  }

  static Never _unsupported(String what) =>
      throw '$what is not supported by the server API.';
  static String _msg(Object e) => e is ApiException ? e.message : e.toString();

  // ── threads (chat list) ────────────────────────────────────────────────
  static Future<List<ChatModel>> _fetchThreads() async {
    await _ensureDraftsLoaded();
    final myUid = await Spdb.getUid() ?? '';
    _draftOwnerUid = myUid;
    final res = (await ChatsApiService.threads()).ensureSuccess();
    final rows = Js.mapList(res.dataMap['threads']);

    // Threads do not list group members -> load once per group and cache.
    final missing = rows
        .where((r) => Js.b(r['is_group']) && !_groupMembers.containsKey(Js.s(r['chat_uid'])))
        .map((r) => Js.s(r['chat_uid']))
        .toList();
    await Future.wait(missing.map((id) async {
      try {
        final g = (await ChatsApiService.groupMembers(id)).ensureSuccess();
        _groupMembers[id] =
            Js.mapList(g.dataMap['members']).map((u) => Js.s(u['uid'])).toList();
      } catch (e) {
        debugPrint('group_members failed for $id: $e');
      }
    }));

    final unread = <String, int>{};
    final chats = rows.map((r) {
      final id = Js.s(r['chat_uid']);
      final n = Js.i(r['unread_count']) ?? 0;
      if (n > 0) unread[id] = n;
      if (!Js.b(r['is_group']) && !Js.b(r['is_self'])) {
        final other = Js.s(r['other_uid']);
        if (other.isNotEmpty) {
          _peerNames[other] = Js.s(r['name']);
          _peerAvatars[other] = Js.s(r['avatar']);
        }
      }
      return ChatMappers.thread(r, myUid: myUid, members: _groupMembers[id]);
    }).toList();

    _lastChats = chats;
    _publishUnviewed(unread);
    return chats;
  }

  static StreamController<List<ChatModel>>? _threadsCtrl;
  static StreamSubscription<List<ChatModel>>? _threadsSub;

  /// One shared poller (15 s + after any chat mutation) for the chat list
  /// and the unread badges.
  static void _ensureThreadsPoller() {
    if (_threadsSub != null) return;
    _ensureLifecycleObserver();
    _threadsCtrl ??= StreamController<List<ChatModel>>.broadcast();
    _threadsSub = ApiLive.watch<List<ChatModel>>(
      {'chats'},
      _fetchThreads,
      interval: const Duration(seconds: 15),
    ).listen(
      (c) => _threadsCtrl!.add(c),
      onError: (Object e, StackTrace st) => _threadsCtrl!.addError(e, st),
    );
  }

  /// Chat list stream for ChatBloc.
  static Stream<List<ChatModel>> watchChats() async* {
    _ensureThreadsPoller();
    if (_lastChats.isNotEmpty) yield _lastChats;
    yield* _threadsCtrl!.stream;
  }

  /// Stops polling (call on logout).
  static Future<void> reset() async {
    await _threadsSub?.cancel();
    _threadsSub = null;
    _removeLifecycleObserver();
    _activeChatId = null;
    _anchorChecked.clear();
    _anchorFutures.clear();
    _newMessages.value = <String, NewMessagesInfo>{};
    _lastChats = [];
    _groupMembers.clear();
    _lastMessages.clear();
    _socketMsgs.clear();
    _hasMoreByChat.clear();
    _oldestIdByChat.clear();
    typingByChat.value = {};
    for (final t in _typingTimers.values) {
      t.cancel();
    }
    _typingTimers.clear();
    _drafts.clear();
    _draftOwnerUid = '';
    _draftsLoaded = false;
    draftRevision.value++;
    _peerNames.clear();
    _peerAvatars.clear();
    _publishUnviewed(<String, int>{});
  }

  // ── unread badges ──────────────────────────────────────────────────────
  static ValueListenable<int> unviewedCount() {
    _ensureThreadsPoller();
    return _unviewedCount;
  }

  static ValueListenable<Map<String, int>> unviewedByChat() {
    _ensureThreadsPoller();
    return _unviewedByChat;
  }

  static String? get activeChatId => _activeChatId;

  static final ValueNotifier<Map<String, String>> typingByChat =
      ValueNotifier<Map<String, String>>(<String, String>{});
  static final Map<String, Timer> _typingTimers = {};
  static DateTime _lastTypingSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  static final Map<String, bool> _hasMoreByChat = {};
  static final Map<String, int> _oldestIdByChat = {};

  static bool hasMoreMessages(String chatId) => _hasMoreByChat[chatId] ?? false;

  static void setActiveChat(String? chatId) {
    final prev = _activeChatId;
    _activeChatId = (chatId == null || chatId.isEmpty) ? null : chatId;
    if (prev != null && prev != _activeChatId) _clearNewMessages(prev);
    scheduleMicrotask(_republishUnviewed);
    if (_activeChatId != null && (_rawUnviewed[_activeChatId] ?? 0) > 0) {
      markChatMessagesAsSeen(_activeChatId!);
    }
  }

  static void clearActiveChat(String chatId) {
    _clearNewMessages(chatId);
    if (_activeChatId == chatId) {
      _activeChatId = null;
      scheduleMicrotask(_republishUnviewed);
    }
  }

  static void _publishUnviewed(Map<String, int> counts) {
    _rawUnviewed = counts;
    _republishUnviewed();
  }

  static void _republishUnviewed() {
    final visible = Map<String, int>.from(_rawUnviewed);
    if (_activeChatId != null && _appForeground) visible.remove(_activeChatId);
    if (!mapEquals(visible, _unviewedByChat.value)) {
      _unviewedByChat.value = visible;
    }
    final total = visible.values.fold<int>(0, (a, b) => a + b);
    if (total != _unviewedCount.value) _unviewedCount.value = total;
  }

  // ── messages ───────────────────────────────────────────────────────────
  /// Newest first (same order the UI always received).
  // Messages received live over the socket. The API's `messages` action
  // returns the OLDEST 300 messages of a chat (ORDER BY id ASC LIMIT 300), so
  // in a busy group the newest ones never come back from it. Messages seen
  // through the socket are kept here and merged in (by id) so they still show.
  static final Map<String, Map<int, Map<String, dynamic>>> _socketMsgs = {};

  static MessagesModel _copyMessage(
    MessagesModel m, {
    String? message,
    bool? edited,
    List<String>? seenBy,
    List<MentionModel>? mentions,
    String? deliveryStatus,
    int? deliveredCount,
    int? readCount,
  }) =>
      MessagesModel(
        uid: m.uid,
        chatId: m.chatId,
        senderId: m.senderId,
        senderName: m.senderName,
        receiverId: m.receiverId,
        message: message ?? m.message,
        attachments: m.attachments,
        edited: edited ?? m.edited,
        editHistory: m.editHistory,
        replyFor: m.replyFor,
        replyForMessageId: m.replyForMessageId,
        forwardFrom: m.forwardFrom,
        forwardFromMessageId: m.forwardFromMessageId,
        forwardFromChatId: m.forwardFromChatId,
        seenBy: seenBy ?? m.seenBy,
        reactions: m.reactions,
        deletedFor: m.deletedFor,
        isPinned: m.isPinned,
        pinnedTimeStamp: m.pinnedTimeStamp,
        mentions: mentions ?? m.mentions,
        timestamp: m.timestamp,
        searchKeywords: m.searchKeywords,
        threadId: m.threadId,
        deliveryStatus: deliveryStatus ?? m.deliveryStatus,
        deliveredCount: deliveredCount ?? m.deliveredCount,
        readCount: readCount ?? m.readCount,
        recipientCount: m.recipientCount,
      );

  static Set<int> _eventIds(dynamic raw) => raw is List
      ? raw.map((e) => int.tryParse('$e')).whereType<int>().toSet()
      : <int>{};

  // ── ticks (sent / delivered / read) ────────────────────────────────────
  /// Receiver reached the message: single grey -> double grey. Never lowers
  /// a message that is already read.
  static MessagesModel _withDelivered(MessagesModel m) {
    if (m.deliveryStatus == 'read' || m.deliveryStatus == 'delivered') {
      return m;
    }
    final total = m.recipientCount;
    final n = m.deliveredCount + 1;
    return _copyMessage(
      m,
      deliveryStatus: 'delivered',
      deliveredCount: total > 0 && n > total ? total : n,
    );
  }

  /// Receiver [reader] read the message: double blue once EVERY receiver has.
  static MessagesModel _withRead(MessagesModel m, String reader) {
    final seen = m.seenBy.contains(reader) ? m.seenBy : [...m.seenBy, reader];
    final others = seen.where((u) => u.isNotEmpty && u != m.senderId).toSet().length;
    final total = m.recipientCount;
    return _copyMessage(
      m,
      seenBy: seen,
      readCount: others,
      deliveryStatus: (total == 0 || others >= total) ? 'read' : 'delivered',
    );
  }

  // Tell the server this device received incoming messages (-> sender sees the
  // double grey tick). Batched so a burst of messages is ONE request.
  static final Map<String, Set<int>> _deliveredQueue = {};
  static Timer? _deliveredTimer;
  static void _queueDelivered(String chatUid, int id) {
    _deliveredQueue.putIfAbsent(chatUid, () => <int>{}).add(id);
    _deliveredTimer ??= Timer(const Duration(milliseconds: 400), () async {
      _deliveredTimer = null;
      final batch = Map<String, Set<int>>.from(_deliveredQueue);
      _deliveredQueue.clear();
      for (final e in batch.entries) {
        try {
          await ChatsApiService.call('mark_delivered', {
            'chat_uid': e.key,
            'message_ids': e.value.toList(),
          });
        } catch (_) {}
      }
    });
  }

  /// Sent / delivered / read time of every receiver of one of MY messages.
  static Future<MessageInfoModel> getMessageInfo({required String messageId}) async {
    final res = (await ChatsApiService.call('message_info', {
      'message_id': _id(messageId),
    })).ensureSuccess();
    return ChatMappers.messageInfo(res.dataMap);
  }

  /// Called by RealtimeService for every `chat_message` socket event
  /// (including `action: 'edit' | 'delete' | 'read'`).
  static void addSocketMessage(Map<String, dynamic> m) {
    final chatUid = Js.s(m['chat_uid']);
    if (chatUid.isEmpty) return;
    final action = Js.s(m['action']).toLowerCase();
    final id = Js.i(m['id']);

    if (action == 'typing') {
      final typerUid = Js.s(m['user_uid']);
      if (typerUid.isNotEmpty && typerUid != _draftOwnerUid) {
        final isTyping = Js.b(m['is_typing']);
        final typerName = Js.s(m['user_name']).isNotEmpty ? Js.s(m['user_name']) : 'Typing';
        _typingTimers[chatUid]?.cancel();
        final next = Map<String, String>.from(typingByChat.value);
        if (isTyping) {
          next[chatUid] = '$typerName is typing...';
          _typingTimers[chatUid] = Timer(const Duration(seconds: 4), () {
            final cleaned = Map<String, String>.from(typingByChat.value);
            if (cleaned.remove(chatUid) != null) typingByChat.value = cleaned;
          });
        } else {
          next.remove(chatUid);
        }
        typingByChat.value = next;
      }
      return;
    }

    if ((action == 'delete' || action == 'delete_for_me') && id != null) {
      _socketMsgs[chatUid]?.remove(id);
      final cached = _lastMessages[chatUid];
      if (cached != null) {
        _lastMessages[chatUid] = cached.where((msg) => msg.uid != id.toString()).toList();
      }
      return;
    }

    if (action == 'edit' && id != null) {
      final newText = Js.s(m['message']);
      // `mentions` is only present when the edit carried them (null = keep).
      final hasMentions = m['mentions'] != null;
      final newMentions = hasMentions
          ? ChatMappers.message({'mentions': m['mentions']}).mentions ??
              const <MentionModel>[]
          : null;
      final existing = _socketMsgs[chatUid]?[id];
      if (existing != null) {
        existing['message'] = newText;
        existing['is_edited'] = 1;
        if (hasMentions) existing['mentions'] = m['mentions'];
      }
      final cached = _lastMessages[chatUid];
      if (cached != null) {
        _lastMessages[chatUid] = cached
            .map((msg) => msg.uid == id.toString()
                ? _copyMessage(
                    msg,
                    message: newText,
                    edited: true,
                    mentions: newMentions,
                  )
                : msg)
            .toList();
      }
      return;
    }

    if (action == 'read') {
      final readerUid = Js.s(m['reader_uid']);
      if (readerUid.isNotEmpty) {
        final ids = _eventIds(m['message_ids']); // empty = every message
        final socketMap = _socketMsgs[chatUid];
        if (socketMap != null) {
          for (final entry in socketMap.entries) {
            final data = entry.value;
            if (Js.s(data['sender_uid']) == readerUid) continue;
            if (ids.isNotEmpty && !ids.contains(entry.key)) continue;
            final curReads = data['read_by'] is List
                ? List<dynamic>.from(data['read_by'])
                : <dynamic>[];
            if (!curReads.map((e) => e.toString()).contains(readerUid)) {
              curReads.add(readerUid);
              data['read_by'] = curReads;
            }
            final others = curReads
                .map((e) => e.toString())
                .where((u) => u.isNotEmpty && u != Js.s(data['sender_uid']))
                .toSet()
                .length;
            final total = Js.i(data['recipient_count']) ?? 0;
            data['read_count'] = others;
            data['delivery_status'] =
                (total == 0 || others >= total) ? 'read' : 'delivered';
          }
        }
        final cached = _lastMessages[chatUid];
        if (cached != null) {
          _lastMessages[chatUid] = cached.map((msg) {
            if (msg.senderId == readerUid) return msg;
            if (ids.isNotEmpty && !ids.contains(int.tryParse(msg.uid ?? ''))) {
              return msg;
            }
            if (msg.seenBy.contains(readerUid) && msg.tickLevel == 2) return msg;
            return _withRead(msg, readerUid);
          }).toList();
        }
      }
      return;
    }

    // A receiver's app got my message(s): single grey -> double grey.
    if (action == 'delivered') {
      final who = Js.s(m['user_uid']);
      final ids = _eventIds(m['message_ids']);
      final socketMap = _socketMsgs[chatUid];
      if (socketMap != null) {
        for (final entry in socketMap.entries) {
          final data = entry.value;
          if (Js.s(data['sender_uid']) == who) continue;
          if (ids.isNotEmpty && !ids.contains(entry.key)) continue;
          final st = Js.s(data['delivery_status']);
          if (st == 'read' || st == 'delivered') continue;
          data['delivery_status'] = 'delivered';
          data['delivered_count'] = (Js.i(data['delivered_count']) ?? 0) + 1;
        }
      }
      final cached = _lastMessages[chatUid];
      if (cached != null) {
        _lastMessages[chatUid] = cached.map((msg) {
          if (msg.senderId == who) return msg;
          if (ids.isNotEmpty && !ids.contains(int.tryParse(msg.uid ?? ''))) {
            return msg;
          }
          return _withDelivered(msg);
        }).toList();
      }
      return;
    }

    if (id == null) return;
    final senderUid = Js.s(m['sender_uid']);
    if (typingByChat.value.containsKey(chatUid)) {
      _typingTimers[chatUid]?.cancel();
      final nextTypers = Map<String, String>.from(typingByChat.value)..remove(chatUid);
      typingByChat.value = nextTypers;
    }
    if (_draftOwnerUid.isNotEmpty &&
        senderUid.isNotEmpty &&
        senderUid != _draftOwnerUid &&
        !_viewingChat(chatUid)) {
      _rawUnviewed[chatUid] = (_rawUnviewed[chatUid] ?? 0) + 1;
      _republishUnviewed();
    }
    // Incoming message from someone else reached this device -> delivered.
    if (action.isEmpty &&
        _draftOwnerUid.isNotEmpty &&
        senderUid.isNotEmpty &&
        senderUid != _draftOwnerUid) {
      _queueDelivered(chatUid, id);
    }
    final bucket = _socketMsgs.putIfAbsent(chatUid, () => {});
    bucket[id] = Map<String, dynamic>.from(m);
    if (bucket.length > 200) {
      final keys = bucket.keys.toList()..sort();
      for (final k in keys.take(bucket.length - 200)) {
        bucket.remove(k);
      }
    }
  }

  static Future<List<MessagesModel>> _fetchMessages(
    String chatUid, {
    bool markRead = false,
  }) async {
    final res = (await ChatsApiService.messages(chatUid, markRead: markRead)).ensureSuccess();
    final chat = await getChat(uid: chatUid);
    final receivers = chat?.participants ?? const <String>[];
    final rows = Js.mapList(res.dataMap['messages']);
    _hasMoreByChat[chatUid] = Js.b(res.dataMap['has_more']);
    final oldestId = Js.i(res.dataMap['oldest_id']) ?? 0;
    if (oldestId > 0) _oldestIdByChat[chatUid] = oldestId;
    final extra = _socketMsgs[chatUid];
    if (extra != null && extra.isNotEmpty) {
      final have = rows.map((r) => Js.i(r['id'])).whereType<int>().toSet();
      final ids = extra.keys.where((id) => !have.contains(id)).toList()..sort();
      for (final id in ids) {
        rows.add(extra[id]!);
      }
    }
    final list = rows
        .map((m) => ChatMappers.message(m, receivers: receivers))
        .toList()
        .reversed
        .toList();
    // Preserve any previously paged older messages already loaded in memory
    final prev = _lastMessages[chatUid];
    if (prev != null && oldestId > 0) {
      final curUids = list.map((m) => m.uid).toSet();
      final olderTail = prev.where((m) => !curUids.contains(m.uid) && (int.tryParse(m.uid ?? '') ?? 999999999) < oldestId);
      list.addAll(olderTail);
    }
    _lastMessages[chatUid] = list;
    if (markRead) {
      if ((_rawUnviewed.remove(chatUid) ?? 0) > 0) {
        _republishUnviewed();
      }
      ApiLive.changed('notifications');
    }
    return list;
  }

  static Future<bool> loadOlderMessages(String chatUid) async {
    final beforeId = _oldestIdByChat[chatUid] ?? 0;
    if (beforeId <= 0 || !(_hasMoreByChat[chatUid] ?? false)) return false;
    try {
      final res = (await ChatsApiService.messages(
        chatUid,
        markRead: false,
        beforeId: beforeId,
        limit: 100,
      )).ensureSuccess();
      _hasMoreByChat[chatUid] = Js.b(res.dataMap['has_more']);
      final newOldest = Js.i(res.dataMap['oldest_id']) ?? 0;
      if (newOldest > 0) _oldestIdByChat[chatUid] = newOldest;
      final chat = await getChat(uid: chatUid);
      final receivers = chat?.participants ?? const <String>[];
      final olderRows = Js.mapList(res.dataMap['messages']);
      if (olderRows.isEmpty) {
        _hasMoreByChat[chatUid] = false;
        return false;
      }
      final olderMsgs = olderRows
          .map((m) => ChatMappers.message(m, receivers: receivers))
          .toList()
          .reversed
          .toList();
      final cur = List<MessagesModel>.from(_lastMessages[chatUid] ?? const []);
      final curIds = cur.map((m) => m.uid).toSet();
      final fresh = olderMsgs.where((m) => !curIds.contains(m.uid)).toList();
      if (fresh.isNotEmpty) {
        cur.addAll(fresh);
        _lastMessages[chatUid] = cur;
        ApiLive.changed('chat:$chatUid');
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static Stream<List<MessagesModel>> getChatMessagesStream({
    required String uid,
    int? limit,
  }) {
    return ApiLive.watch<List<MessagesModel>>(
      {'chat:$uid'},
      () async {
        // Mark read ONLY while this chat is the open one and the app is in
        // the foreground; a background poll must never clear unread.
        if (_viewingChat(uid)) await _ensureNewMessagesAnchor(uid);
        final viewing = _viewingChat(uid);
        final all = await _fetchMessages(uid, markRead: viewing);
        // `messages` marks everything read on the server -> refresh badges.
        if (viewing && (_rawUnviewed[uid] ?? 0) > 0) ApiLive.changed({'chats'});
        return limit == null ? all : all.take(limit).toList();
      },
      interval: const Duration(seconds: 5),
    );
  }

  /// The API returns the latest 300 messages in one go (no paging).
  static Future<List<MessagesModel>> getChatMessagesPage({
    required String uid,
    required int limit,
    required DateTime lastTimestamp,
  }) async {
    final all = _lastMessages[uid] ?? await _fetchMessages(uid);
    return all.where((m) => m.timestamp.isBefore(lastTimestamp)).take(limit).toList();
  }

  /// Threads (replies in a side thread) do not exist in the API.
  static Stream<List<MessagesModel>> getThreadMessagesStream({
    required String chatId,
    required String parentMessageId,
  }) =>
      ApiLive.value(<MessagesModel>[]);

  static Future<List<MessagesModel>> getChatMessages({
    required String uid,
    bool markRead = false,
  }) =>
      _fetchMessages(uid, markRead: markRead);

  static Future<List<MessagesModel>> searchMessages({
    required String chatId,
    required String searchTerm,
  }) async {
    final messages = await getChatMessages(uid: chatId);
    final terms = searchTerm
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (terms.isEmpty) return [];
    return messages.where((m) {
      final hay = '${m.message} ${m.attachments.map((a) => a.name).join(' ')}'.toLowerCase();
      return terms.every(hay.contains);
    }).toList();
  }

  /// Seen state is server side: fetching `messages` marks them read.
  static Future<void> updateSeenChat({
    required String chatId,
    required String messageId,
  }) =>
      markChatMessagesAsSeen(chatId);

  static final Set<String> _seenRunning = {};

  static Future<void> markChatMessagesAsSeen(String chatId) async {
    if (chatId.isEmpty) return;
    // Only the chat the user has open (and is looking at) can be marked seen.
    if (!_viewingChat(chatId)) return;
    if (!_seenRunning.add(chatId)) return;
    try {
      await _ensureNewMessagesAnchor(chatId); // capture unread BEFORE marking
      if (!_viewingChat(chatId)) return;
      await ChatsApiService.messages(chatId, markRead: true);
      _rawUnviewed = Map<String, int>.from(_rawUnviewed)..remove(chatId);
      _republishUnviewed();
      ApiLive.changed({'chats'});
    } catch (e) {
      debugPrint('markChatMessagesAsSeen failed: $e');
    } finally {
      _seenRunning.remove(chatId);
    }
  }

  /// No typing indicator endpoint exists.
  static Future<void> updateTypingOnChat({
    required String chatId,
    required bool status,
  }) async {}

  static Future<MessagesModel> getChatMessage({
    required String chatId,
    required String messageId,
  }) async {
    var list = _lastMessages[chatId];
    MessagesModel? hit() {
      for (final m in list ?? const <MessagesModel>[]) {
        if (m.uid == messageId) return m;
      }
      return null;
    }

    var m = hit();
    if (m == null) {
      list = await _fetchMessages(chatId);
      m = hit();
    }
    if (m == null) throw 'Message not found';
    return m;
  }

  static int _id(String messageId) {
    final id = int.tryParse(messageId);
    if (id == null) throw 'Message is still sending, try again in a moment.';
    return id;
  }

  static Future<MessagesModel?> deleteChatMessage({
    required String chatId,
    required String messageId,
  }) async {
    try {
      final before = _lastMessages[chatId]?.where((m) => m.uid == messageId);
      final msgId = _id(messageId);
      (await ChatsApiService.call('delete_message', {'message_id': msgId}))
          .ensureSuccess();
      addSocketMessage({'action': 'delete', 'id': msgId, 'chat_uid': chatId});
      ApiLive.changed({'chat:$chatId', 'chats'});
      return (before != null && before.isNotEmpty) ? before.first : null;
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error deleting message: ${_msg(e)}';
    }
  }

  static Future<void> editChatMessage({
    required String uid,
    required String message,
    required String chatId,
    List<FileModel>? attachments,
    List<MentionModel>? mentions,
  }) async {
    try {
      final msgId = _id(uid);
      final mentionMaps = (mentions ?? const <MentionModel>[])
          .map((e) => e.toMap())
          .toList();
      (await ChatsApiService.call('edit_message', {
        'message_id': msgId,
        'message': message,
        // Always sent on edit: an empty list clears tags that were removed.
        'mentions': jsonEncode(mentionMaps),
      }))
          .ensureSuccess();
      addSocketMessage({
        'action': 'edit',
        'id': msgId,
        'chat_uid': chatId,
        'message': message,
        'mentions': mentionMaps,
      });
      ApiLive.changed({'chat:$chatId', 'chats'});
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error editing message: ${_msg(e)}';
    }
  }

  /// Remembers raw bytes of a chat upload so [sendChatMessage] can post the
  /// file to chats.php (it only accepts multipart files, not URLs).
  static void cacheUploadBytes(String url, Uint8List bytes) {
    _pendingBytes[url] = bytes;
  }

  /// Keeps a picked chat file in memory and returns a local key to use as the
  /// [FileModel.url] until the message is sent. The file is posted straight to
  /// chats.php (exactly like the PHP website) - NO separate upload.php call,
  /// whose extension whitelist used to reject files such as .php.
  static String stageChatFile(Uint8List bytes, String fileName) {
    final key =
        'local-chat-file://${DateTime.now().microsecondsSinceEpoch}/${Uri.encodeComponent(fileName)}';
    _pendingBytes[key] = bytes;
    return key;
  }

  /// Frees a staged file (message discarded / sent).
  static void releaseStagedFile(String url) => _pendingBytes.remove(url);

  static Future<ApiUploadFile> _fileFor(FileModel f) async {
    // Not removed here: a failed send can be retried with the same bytes.
    var bytes = _pendingBytes[f.url];
    if (bytes == null) {
      final r = await http.get(Uri.parse(f.url));
      if (r.statusCode != 200) throw 'Could not read attachment ${f.name}';
      bytes = r.bodyBytes;
    }
    return ApiUploadFile(field: 'attachments[]', fileName: f.name, bytes: bytes);
  }

  static Future<void> sendChatMessage({
    required String chatId,
    required String message,
    List<FileModel>? attachments,
    String? replyFor,
    List<MentionModel>? mentions,
    String? threadId,
    String? messageId,
    DateTime? timestamp,
    List<String>? participants,
    String? forwardFrom,
    String? forwardFromMessageId,
    String? forwardFromChatId,
    void Function(double progress)? onUploadProgress,
  }) async {
    try {
      final files = attachments ?? const <FileModel>[];
      String? snippet;
      int? replyId;
      if (replyFor != null && replyFor.isNotEmpty) {
        replyId = int.tryParse(replyFor);
        final src = _lastMessages[chatId]?.where((m) => m.uid == replyFor);
        if (src != null && src.isNotEmpty) {
          final m = src.first;
          snippet = m.message.isNotEmpty
              ? m.message
              : (m.attachments.isNotEmpty ? m.attachments.first.name : null);
        }
      }
      // Big files go first, in parallel chunks (fast); small files travel
      // with the message itself as before.
      final prepared = await Future.wait(files.map(_fileFor));
      final big = prepared.where((f) => ChunkedUpload.shouldChunk(f.bytes.length)).toList();
      final small = prepared.where((f) => !ChunkedUpload.shouldChunk(f.bytes.length)).toList();
      final bigBytes = big.fold<int>(0, (a, f) => a + f.bytes.length);
      final smallBytes = small.fold<int>(0, (a, f) => a + f.bytes.length);
      final allBytes = bigBytes + smallBytes;
      final bigShare = allBytes == 0 ? 0.0 : bigBytes / allBytes;
      final uploaded = <Map<String, dynamic>>[];
      var doneBig = 0;
      for (final f in big) {
        uploaded.add(
          await ChatsApiService.uploadAttachmentChunked(
            bytes: f.bytes,
            fileName: f.fileName,
            onProgress: (p) {
              if (bigBytes == 0) return;
              final frac = (doneBig + p * f.bytes.length) / bigBytes;
              onUploadProgress?.call(frac * bigShare);
            },
          ),
        );
        doneBig += f.bytes.length;
      }
      final sendRes = (await ChatsApiService.sendMessage(
        chatUid: chatId,
        message: message,
        replyToId: replyId,
        replyToSnippet: snippet,
        mentions: (mentions ?? const <MentionModel>[])
            .map((e) => e.toMap())
            .toList(),
        files: small,
        uploadedAttachments: uploaded,
        onProgress: onUploadProgress == null
            ? null
            : (p) => onUploadProgress(bigShare + (1 - bigShare) * p),
      ))
          .ensureSuccess();
      for (final f in files) {
        _pendingBytes.remove(f.url); // sent - free the memory
      }
      if (sendRes.dataMap.isNotEmpty) {
        addSocketMessage(sendRes.dataMap);
      }
      dismissNewMessages(chatId); // replied => the new messages were read
      await _fetchMessages(chatId, markRead: _viewingChat(chatId));
      ApiLive.changed({'chat:$chatId', 'chats'});
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error sending chat message: ${_msg(e)}';
    }
  }

  /// The server creates the chat notification itself; nothing to send.
  static Future<void> sendNotification({
    required String chatId,
    required String message,
    bool? isChat,
    String? messageId,
  }) async {}

  // ── chats ──────────────────────────────────────────────────────────────
  /// Every chat I'm a member of (cached list, fetched when empty).
  static Future<List<ChatModel>> getMyChats() async =>
      _lastChats.isNotEmpty ? _lastChats : await _fetchThreads();

  static Future<ChatModel?> getChat({required String uid}) async {
    try {
      return await _getChat(uid: uid);
    } catch (_) {
      return null;
    }
  }

  static Future<ChatModel> _getChat({required String uid}) async {
    for (final c in _lastChats) {
      if (c.uid == uid) return c;
    }
    final fresh = await _fetchThreads();
    for (final c in fresh) {
      if (c.uid == uid) return c;
    }
    throw 'Chat not found';
  }

  static Future<List<ChatModel>> getChatGroups() async {
    try {
      final chats = _lastChats.isNotEmpty ? _lastChats : await _fetchThreads();
      return chats.where((c) => c.isGroupChat).toList();
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error fetching chat groups: ${_msg(e)}';
    }
  }

  static Future<String?> createGroupChat({required ChatModel model}) async {
    try {
      final me = await Spdb.getUid();
      final res = (await ChatsApiService.call('create_group', {
        'group_name': model.title ?? '',
        'members': model.participants.where((u) => u != me).toList(),
      }))
          .ensureSuccess();
      ApiLive.changed({'chats'});
      return Js.opt(res.dataMap['chat_uid']);
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error creating group chat: ${_msg(e)}';
    }
  }

  static Future<String> createIndividualChat({required String userId}) async {
    try {
      final me = await Spdb.getUid();
      if (me == null || me.isEmpty || userId.isEmpty) throw 'Invalid chat users';
      final res = (await ChatsApiService.call('create_direct', {'target_uid': userId}))
          .ensureSuccess();
      final id = Js.s(res.dataMap['chat_uid']);
      if (id.isEmpty) throw 'Chat could not be created';
      ApiLive.changed({'chats'});
      if (me == userId) {
        // Personal chat: the server must hand back a chat that only has me.
        // (Old API matched ANY chat containing me -> messages leaked into
        // someone else's conversation.) Refuse instead of mis-sending.
        final chat = await getChat(uid: id) ?? await (() async {
          await _fetchThreads();
          return getChat(uid: id);
        })();
        final onlyMe = chat != null &&
            chat.participants.isNotEmpty &&
            chat.participants.every((p) => p == me);
        if (!onlyMe) {
          throw 'Personal chat is not supported by the server yet '
              '(API: create_direct must create a self chat).';
        }
      }
      return id;
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error creating chat: ${_msg(e)}';
    }
  }

  static Future<String?> getChatUid(String opponentUserId) async {
    return createIndividualChat(userId: opponentUserId);
  }

  static Future<void> toggleReaction({
    required String chatId,
    required String messageId,
    required String emoji,
    required String userId,
  }) async {
    (await ChatsApiService.call('react_message', {
      'message_id': _id(messageId),
      'emoji': emoji,
    }))
        .ensureSuccess();
    ApiLive.changed({'chat:$chatId'});
  }

  /// Pins / unpins a MESSAGE (server toggles).
  static Future<void> togglePin({
    required String chatId,
    required String messageId,
    required bool value,
  }) async {
    final cur = _lastMessages[chatId]?.where((m) => m.uid == messageId);
    if (cur != null && cur.isNotEmpty && cur.first.isPinned == value) return;
    (await ChatsApiService.call('toggle_pin_message', {'message_id': _id(messageId)}))
        .ensureSuccess();
    ApiLive.changed({'chat:$chatId'});
  }

  static Future<ChatModel?> _cached(String chatId) async {
    for (final c in _lastChats) {
      if (c.uid == chatId) return c;
    }
    return null;
  }

  /// Pins / unpins a CHAT for me (server toggles).
  static Future<void> toggleChatPin({
    required String chatId,
    required bool value,
  }) async {
    try {
      final c = await _cached(chatId);
      if (c != null && c.isPinned == value) return;
      (await ChatsApiService.call('toggle_pin', {'chat_uid': chatId})).ensureSuccess();
      ApiLive.changed({'chats'});
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error pinning chat: ${_msg(e)}';
    }
  }

  static bool isChatMuted(String chatId) {
    for (final c in _lastChats) {
      if (c.uid == chatId) return c.isMuted;
    }
    return false;
  }

  static Future<void> toggleChatFavorite({
    required String chatId,
    required bool value,
  }) async {
    try {
      final c = await _cached(chatId);
      if (c != null && c.isFavorite == value) return;
      (await ChatsApiService.call('toggle_favorite', {'chat_uid': chatId})).ensureSuccess();
      ApiLive.changed({'chats'});
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error updating favourite: ${_msg(e)}';
    }
  }

  static Future<void> toggleChatMute({
    required String chatId,
    required bool value,
  }) async {
    try {
      final c = await _cached(chatId);
      if (c != null && c.isMuted == value) return;
      (await ChatsApiService.call('toggle_mute', {'chat_uid': chatId})).ensureSuccess();
      ApiLive.changed({'chats'});
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error updating mute status: ${_msg(e)}';
    }
  }

  static Future<void> markChatUnread({required String chatId}) async {
    try {
      (await ChatsApiService.call('mark_unread', {'chat_uid': chatId})).ensureSuccess();
      if (_activeChatId == chatId) _activeChatId = null;
      _rawUnviewed = Map<String, int>.from(_rawUnviewed);
      _rawUnviewed[chatId] = (_rawUnviewed[chatId] ?? 0) > 0 ? _rawUnviewed[chatId]! : 1;
      _republishUnviewed();
      ApiLive.changed({'chats'});
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error marking unread: ${_msg(e)}';
    }
  }

  static Future<void> deleteMessageForMe({
    required String chatId,
    required String messageId,
  }) async {
    try {
      (await ChatsApiService.call('delete_for_me', {'message_id': _id(messageId)})).ensureSuccess();
      final cur = _lastMessages[chatId];
      if (cur != null) {
        _lastMessages[chatId] = cur.where((m) => m.uid != messageId).toList();
      }
      final mid = int.tryParse(messageId);
      if (mid != null) _socketMsgs[chatId]?.remove(mid);
      ApiLive.changed({'chat:$chatId', 'chats'});
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error removing message: ${_msg(e)}';
    }
  }

  static Future<void> sendTyping({
    required String chatId,
    required bool isTyping,
  }) async {
    if (chatId.isEmpty) return;
    if (isTyping) {
      final now = ServerClock.now();
      if (now.difference(_lastTypingSentAt).inMilliseconds < 2000) return;
      _lastTypingSentAt = now;
    }
    try {
      await ChatsApiService.call('typing', {'chat_uid': chatId, 'is_typing': isTyping});
    } catch (_) {}
  }

  static Future<void> deleteChat({required String chatId}) async {
    try {
      (await ChatsApiService.call('delete_chat', {'chat_uid': chatId})).ensureSuccess();
      ApiLive.changed({'chats'});
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error deleting chat: ${_msg(e)}';
    }
  }

  static Future<void> restoreChat(ChatModel chat) async {
    final id = chat.uid;
    if (id == null || id.isEmpty) throw Exception('Chat UID missing');
    (await ChatsApiService.call('restore_chat', {'chat_uid': id})).ensureSuccess();
    ApiLive.changed({'chats'});
  }

  static Future<void> clearChat({required String chatId}) async {
    (await ChatsApiService.call('clear_chat', {'chat_uid': chatId})).ensureSuccess();
    ApiLive.changed({'chat:$chatId', 'chats'});
  }

  static Future<void> leaveGroup({required String chatId}) async {
    (await ChatsApiService.call('leave_group', {'chat_uid': chatId})).ensureSuccess();
    _groupMembers.remove(chatId);
    ApiLive.changed({'chats'});
  }

  /// Delivered count. Uses chats.php `forward_message` (the server copies the
  /// message/attachments into each target chat).
  static Future<int> forwardMessage({
    required MessagesModel source,
    required String sourceChatId,
    List<String> targetChatIds = const [],
    List<String> targetUserIds = const [],
  }) => forwardMessages(
    sources: [source],
    sourceChatId: sourceChatId,
    targetChatIds: targetChatIds,
    targetUserIds: targetUserIds,
  );

  /// Forwards several messages (in the given order) to every target.
  static Future<int> forwardMessages({
    required List<MessagesModel> sources,
    required String sourceChatId,
    List<String> targetChatIds = const [],
    List<String> targetUserIds = const [],
  }) async {
    final ids = [
      for (final s in sources)
        if ((s.uid ?? '').isNotEmpty) _id(s.uid!),
    ];
    if (ids.isEmpty) return 0;
    final chatIds = <String>[...targetChatIds];
    for (final userId in targetUserIds) {
      try {
        final id = await createIndividualChat(userId: userId);
        if (!chatIds.contains(id)) chatIds.add(id);
      } catch (e, st) {
        await ErrorService.recordError(e, st);
      }
    }
    if (chatIds.isEmpty) return 0;
    try {
      (await ChatsApiService.call('forward_message', {
        'message_id': ids.first,
        'message_ids': ids,
        'target_chat_uids': chatIds,
      }))
          .ensureSuccess();
      ApiLive.changed({'chats', ...chatIds.map((c) => 'chat:$c')});
      return chatIds.length;
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error forwarding message: ${_msg(e)}';
    }
  }

  /// Group name + members (description is not stored by the server).
  static Future<void> updateGroupChat({
    required String chatId,
    required String title,
    String? description,
    required List<String> participantIds,
  }) async {
    try {
      (await ChatsApiService.call('update_group', {
        'chat_uid': chatId,
        'group_name': title,
        'members': participantIds,
      }))
          .ensureSuccess();
      _groupMembers.remove(chatId);
      ApiLive.changed({'chats'});
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      throw 'Error updating group: ${_msg(e)}';
    }
  }
}

class _ChatLifecycleObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      ChatService._onLifecycle(state);
}

/// Unread incoming messages of a chat, captured when it was opened.
class NewMessagesInfo {
  /// Oldest unread message: the "New messages" divider sits above it.
  final String anchorUid;

  /// Every message that was unread at that moment (highlighted until viewed).
  final Set<String> uids;
  const NewMessagesInfo({required this.anchorUid, required this.uids});
}