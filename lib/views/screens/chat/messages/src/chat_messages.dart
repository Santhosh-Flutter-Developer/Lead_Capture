import '/utils/src/server_clock.dart';
import '/views/screens/chat/attach_recovery.dart';
import 'package:image_picker/image_picker.dart'
    show ImagePicker, ImageSource, XFile;
import 'dart:async';
import 'dart:io' show File, Directory; // used in non-web branches only
import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:any_link_preview/any_link_preview.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
// import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
// Clipboard (paste screenshots / images / files) and drag & drop. Only the
// names we use are imported, so nothing clashes with the app's own classes.
import 'package:super_clipboard/super_clipboard.dart'
    show
        ClipboardReadEvent,
        ClipboardReader,
        ClipboardEvents,
        DataReader,
        DataReaderFile,
        FileFormat,
        Formats,
        SystemClipboard;
import 'package:super_drag_and_drop/super_drag_and_drop.dart'
    show DropOperation, DropRegion;
import 'package:provider/provider.dart';
import 'package:shimmer/shimmer.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import '/constants/constants.dart';
import '/views/views.dart';
import 'emoji_picker_panel.dart'
    show EmojiPickerPanel, showEmojiReactionPicker;
import '/utils/utils.dart';
import '/models/models.dart';
import '/services/services.dart';
import '/theme/theme.dart';

part 'chat_data.dart';
part 'chat_bubble.dart';
part 'group_viewed_by_indicator.dart';
part 'reaction_users_viewer.dart';
part 'voice_message.dart';
part 'input_bar.dart';
part 'attachment_intake.dart';
part 'chat_options.dart';
part 'message_info_sheet.dart';
part 'chat_top_bar.dart';
part 'chat_members_panel.dart';
part 'forward_message_dialog.dart';
part 'chat_selection.dart';
part 'pinned_messages_bar.dart';
part 'utility.dart';
part 'pending_message.dart';

/// The main screen for displaying chat messages.
///
/// This widget sets up the stream for messages and handles the business logic
/// for marking messages as "seen" in the background.
class ChatMessages extends StatefulWidget {
  final ChatModel chat;
  final String currentUser;
  final String opponentUid;
  final Function(ChatModel chat, String opponentUid)? onOpenChat;
  const ChatMessages({
    super.key,
    required this.chat,
    required this.currentUser,
    required this.opponentUid,
    this.onOpenChat,
  });

  @override
  State<ChatMessages> createState() => _ChatMessagesState();
}

class _ChatMessagesState extends State<ChatMessages> {
  late Stream<List<MessagesModel>> _stream;
  StreamSubscription<List<MessagesModel>>? _subscription;
  bool _isSearching = false;
  String _searchQuery = '';
  int _searchMatchIdx = 0;
  // Desktop: "Members" side panel (group chats only).
  bool _membersOpen = false;
  FileModel? _activePanelAudio;

  List<String> _matchingUids(List<MessagesModel> list, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return list
        .where(
          (m) => (m.uid ?? '').isNotEmpty && m.message.toLowerCase().contains(q),
        )
        .map((m) => m.uid!)
        .toList();
  }

  String? _searchCounterText() {
    final q = _searchQuery.trim();
    if (q.isEmpty) return null;
    final matches = _matchingUids(_latestChats, q);
    if (matches.isEmpty) return '0/0';
    final idx = _searchMatchIdx % matches.length;
    return '${idx + 1}/${matches.length}';
  }

  void _jumpSearchMatch(int delta) {
    final matches = _matchingUids(_latestChats, _searchQuery);
    if (matches.isEmpty) return;
    setState(() {
      _searchMatchIdx = (_searchMatchIdx + delta) % matches.length;
      if (_searchMatchIdx < 0) _searchMatchIdx += matches.length;
    });
    _scrollRegistry.scrollToMessage(matches[_searchMatchIdx]);
  }

  // Temporarily set while jumping to a picked date (list starts at that day
  // so the jump is instant); cleared right after, so all messages show.
  DateTime? _fromDate;

  void _showAllMessages() {
    setState(() => _fromDate = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    });
  }

  /// Date filter: only days that have (loaded) messages can be picked; the
  /// list then opens directly at the first message of that day. Nothing extra
  /// is loaded; older days appear after "Load older messages".
  Future<void> _jumpToDate() async {
    bool ok(MessagesModel m) =>
        (m.uid ?? '').isNotEmpty && !m.deletedFor.contains(widget.currentUser);

    final visible = _latestChats.where(ok).toList();
    if (visible.isEmpty) return;

    // Days that have at least one message.
    final days = <DateTime>{};
    for (final m in visible) {
      final t = m.timestamp.toLocal();
      days.add(DateTime(t.year, t.month, t.day));
    }
    final sorted = days.toList()..sort();
    final first = sorted.first;
    final last = sorted.last;

    final picked = await showDatePicker(
      context: context,
      initialDate: last,
      firstDate: first,
      lastDate: last,
      helpText: 'Jump to date',
      selectableDayPredicate: (d) =>
          days.contains(DateTime(d.year, d.month, d.day)),
    );
    if (picked == null || !mounted) return;
    final dayStart = DateTime(picked.year, picked.month, picked.day);

    MessagesModel? target;
    DateTime? targetTime;
    for (final m in visible) {
      final t = m.timestamp.toLocal();
      if (t.isBefore(dayStart)) continue;
      if (targetTime == null || t.isBefore(targetTime)) {
        target = m;
        targetTime = t;
      }
    }
    if (target == null) return;

    setState(() => _fromDate = dayStart);
    // The list now starts at the picked day: jump to its (oldest) end, in
    // a few frames so the scroll extent can settle, then highlight.
    final targetUid = target.uid!;
    var tries = 0;
    void settle() {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      tries++;
      if (tries < 4) {
        WidgetsBinding.instance.addPostFrameCallback((_) => settle());
      } else {
        _scrollRegistry.flash(targetUid);
        // Restore the full history: older messages are added beyond the far
        // end of the (reversed) list, so the current position stays put and
        // the picked message remains in view.
        setState(() => _fromDate = null);
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => settle());
  }

  // Keeps the conversation (StreamBuilder + scroll position) alive when the
  // members panel opens/closes. Without this, moving the body into a Row
  // rebuilt the StreamBuilder, which re-subscribed to a BROADCAST stream,
  // missed the initial snapshot and stayed on the loading spinner forever.
  final GlobalKey _chatBodyKey = GlobalKey();

  @override
  void didUpdateWidget(covariant ChatMessages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chat.uid != widget.chat.uid) {
      _membersOpen = false;
      _fromDate = null;
      _activePanelAudio = null;
      ChatSelection.instance.clear();
      ChatService.clearActiveChat(oldWidget.chat.uid ?? '');
      _subscription?.cancel();
      ChatService.setActiveChat(widget.chat.uid);
      _stream = ChatService.getChatMessagesStream(
        uid: widget.chat.uid ?? '',
      ).asBroadcastStream();
      ChatService.markChatMessagesAsSeen(widget.chat.uid ?? '');
      _subscription = _stream.listen(_markMessagesAsSeen);
    }
  }

  // Owns the scroll position for the message list so the pinned-messages
  // bar can jump to (and highlight) a specific message.
  final ScrollController _scrollController = ScrollController();
  List<MessagesModel> _latestChats = [];
  late final ChatScrollRegistry _scrollRegistry;

  // Lets the drop zone (which covers the whole conversation) hand dropped
  // files to the input bar.
  final GlobalKey<_ChatInputBarState> _inputKey =
      GlobalKey<_ChatInputBarState>();

  @override
  void initState() {
    super.initState();

    _scrollRegistry = ChatScrollRegistry(
      scrollController: _scrollController,
      getMessages: () => _latestChats,
      loadMore: () => ChatService.loadOlderMessages(widget.chat.uid ?? ''),
    );

    // This chat is now open: hide ONLY its unread badge. (Must happen before
    // the stream starts so the first fetch knows the chat is being viewed.)
    ChatService.setActiveChat(widget.chat.uid);

    _stream = ChatService.getChatMessagesStream(
      uid: widget.chat.uid ?? '',
    ).asBroadcastStream();

    // Clear everything unread as soon as the chat is opened (covers messages
    // that are not part of the rendered list too).
    ChatService.markChatMessagesAsSeen(widget.chat.uid ?? '');

    // Side-effect only: whenever new messages arrive while the chat is open,
    // mark them as seen. Does NOT call setState or manage UI data.
    _subscription = _stream.listen(_markMessagesAsSeen);
  }

  /// A background task to mark incoming messages as seen.
  void _markMessagesAsSeen(List<MessagesModel> messages) {
    final uid = widget.currentUser;
    final hasUnseen = messages.any(
      (msg) => !msg.seenBy.contains(uid) && msg.senderId != uid,
    );
    if (hasUnseen) {
      ChatService.markChatMessagesAsSeen(widget.chat.uid ?? '');
    }
  }

  @override
  void dispose() {
    ChatSelection.instance.clear();
    ChatService.clearActiveChat(widget.chat.uid ?? '');
    _subscription?.cancel();
    _scrollController.dispose();
    _scrollRegistry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return ChatData(
      uid: widget.chat.uid ?? '',
      currentUser: widget.currentUser,
      isGroupChat: widget.chat.isGroupChat,
      chat: widget.chat,
      scrollRegistry: _scrollRegistry,
      onPlayAudio: (file) => setState(() => _activePanelAudio = file),
      child: Scaffold(
        appBar: kIsMobile || width < 1000
            ? ChatTopBar(
                userUid: widget.opponentUid,
                currentUserUid: widget.currentUser,
                lastSeen: ServerClock.now().formatTime,
                chat: widget.chat,
                isSearching: _isSearching,
                searchCounterText: _searchCounterText(),
                onSearchPrev: () => _jumpSearchMatch(1),
                onSearchNext: () => _jumpSearchMatch(-1),
                onDateJump: _jumpToDate,

                onSearchChanged: (value) {
                  setState(() {
                    _isSearching = true;
                    _searchQuery = value;
                    _searchMatchIdx = 0;
                  });
                  final matches = _matchingUids(_latestChats, value);
                  if (matches.isNotEmpty) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _scrollRegistry.scrollToMessage(matches[0]);
                    });
                  }
                },

                onSearchClose: () {
                  setState(() {
                    _isSearching = false;
                    _searchQuery = '';
                    _searchMatchIdx = 0;
                  });
                },
              )
            : ChatTopBarDesktop(
                userUid: widget.opponentUid,
                currentUserUid: widget.currentUser,
                lastSeen: ServerClock.now().formatTime,
                chat: widget.chat,
                isSearching: _isSearching,
                searchCounterText: _searchCounterText(),
                onSearchPrev: () => _jumpSearchMatch(1),
                onSearchNext: () => _jumpSearchMatch(-1),
                onDateJump: _jumpToDate,
                isMembersOpen: _membersOpen,
                onMembersTap: () => setState(() => _membersOpen = !_membersOpen),

                onSearchChanged: (value) {
                  setState(() {
                    _isSearching = true;
                    _searchQuery = value;
                    _searchMatchIdx = 0;
                  });
                  final matches = _matchingUids(_latestChats, value);
                  if (matches.isNotEmpty) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _scrollRegistry.scrollToMessage(matches[0]);
                    });
                  }
                },

                onSearchClose: () {
                  setState(() {
                    _isSearching = false;
                    _searchQuery = '';
                    _searchMatchIdx = 0;
                  });
                },
              ),
        body: LayoutBuilder(
          builder: (context, box) {
            final chatBody = KeyedSubtree(
              key: _chatBodyKey,
              child: SafeArea(
          child: ChatDropZone(
            canAccept: () => _inputKey.currentState?.canAcceptAttachments ?? false,
            onImported: (r) => _inputKey.currentState?.receiveImport(r),
            child: Container(
            // WhatsApp-style wallpaper base tone: a warm tan in light mode,
            // a deep slate in dark mode, matching the reference rather
            // than the app's neutral scaffold color.
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF0B141A)
                : const Color(0xFFE5DDD5),
            child: StreamBuilder<List<MessagesModel>>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const WaitingLoading();
                } else if (snapshot.hasError) {
                  return ErrorDisplay(error: snapshot.error.toString());
                }

                final allChats = snapshot.data ?? [];
                _latestChats = allChats;

                final from = _fromDate;
                final chats = from == null
                    ? allChats
                    : allChats
                        .where((m) => !m.timestamp.toLocal().isBefore(from))
                        .toList();

                final pinnedMessages = allChats.where((m) => m.isPinned).toList()
                  ..sort(
                    (a, b) => (a.pinnedTimeStamp ?? a.timestamp)
                        .compareTo(b.pinnedTimeStamp ?? b.timestamp),
                  );

                // The LATEST message of the chat (sent by anyone), taken from
                // the full (un-search-filtered) message stream. The single,
                // conversation-level "Viewed by" indicator is anchored to
                // it for group chats, on both the sender's and the
                // receivers' side, independent of search state.
                // (allChats is newest-first; skip messages deleted for me.)
                final latestMessage = allChats.firstWhereOrNull(
                  (m) => !m.deletedFor.contains(widget.currentUser),
                );

                return Column(
                  children: [
                    if (pinnedMessages.isNotEmpty)
                      PinnedMessagesBar(
                        pinnedMessages: pinnedMessages,
                        onTapMessage: (uid) =>
                            _scrollRegistry.scrollToMessage(uid),
                      ),
                    if (_activePanelAudio != null)
                      _ChatPanelAudioPlayerBar(
                        key: ValueKey('panel_audio_${_activePanelAudio!.url}'),
                        file: _activePanelAudio!,
                        onClose: () => setState(() => _activePanelAudio = null),
                      ),
                    Expanded(
                      // Pass the raw list to BuildSliverChat
                      child: BuildSliverChat(
                        chats: chats,
                        scrollController: _scrollController,
                        searchQuery: _searchQuery,
                        windowed: _fromDate != null,
                        onOpenChat: widget.onOpenChat,
                        latestMessage: latestMessage,
                      ),
                    ),
                    _SelectionBar(
                      chatUid: widget.chat.uid ?? '',
                      currentUserUid: widget.currentUser,
                    ),
                    ListenableBuilder(
                      listenable: ChatSelection.instance,
                      builder: (context, child) => Visibility(
                        visible: !ChatSelection.instance.isActiveFor(
                          widget.chat.uid ?? '',
                        ),
                        maintainState: true,
                        child: child!,
                      ),
                      child: ChatInputBar(key: _inputKey, chat: widget.chat),
                    ),
                  ],
                );
              },
                ),
            ),
          ),
          ),
            );

            // Members side panel: desktop layout + group chats only.
            final bool desktopLayout =
                !(kIsMobile || MediaQuery.of(context).size.width < 1000);
            if (!_membersOpen || !desktopLayout || !widget.chat.isGroupChat) {
              return chatBody;
            }

            final panel = ChatMembersPanel(
              key: ValueKey('members_${widget.chat.uid}'),
              chat: widget.chat,
              currentUserUid: widget.currentUser,
              onOpenChat: widget.onOpenChat,
              onClose: () => setState(() => _membersOpen = false),
            );

            // Enough room: conversation + panel side by side (Bitrix).
            if (box.maxWidth >= 760) {
              return Row(
                children: [
                  Expanded(child: chatBody),
                  SizedBox(width: 320, child: panel),
                ],
              );
            }

            // Narrow chat pane: float the panel over the conversation.
            return Stack(
              children: [
                chatBody,
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: box.maxWidth < 320 ? box.maxWidth : 320,
                  child: Material(elevation: 8, child: panel),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// This widget takes a flat list of messages, groups them by date,
/// and builds the reversible chat list with date separators.
class BuildSliverChat extends StatefulWidget {
  final List<MessagesModel> chats;
  final String searchQuery;
  final bool windowed;
  final Function(ChatModel chat, String opponentUid)? onOpenChat;
  final ScrollController scrollController;

  /// The latest message of the chat, sent by ANYONE (independent of any
  /// active search filter). Used to anchor the single, conversation-level
  /// "Viewed by" indicator for group chats. Null if the chat is empty.
  final MessagesModel? latestMessage;

  const BuildSliverChat({
    super.key,
    required this.chats,
    required this.scrollController,
    this.searchQuery = '',
    this.windowed = false,
    this.onOpenChat,
    this.latestMessage,
  });

  @override
  State<BuildSliverChat> createState() => _BuildSliverChatState();
}

class _BuildSliverChatState extends State<BuildSliverChat> {
  bool _showGoToBottomButton = false;
  String? _scrolledToNewAnchor;
  int _pendingCount = PendingMessageStore.instance.length;

  @override
  void initState() {
    widget.scrollController.addListener(_scrollListener);
    PendingMessageStore.instance.addListener(_onPendingChanged);
    super.initState();
  }

  /// When the user sends something new, jump to the bottom so it is visible.
  void _onPendingChanged() {
    final count = PendingMessageStore.instance.length;
    if (count > _pendingCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.scrollController.hasClients) return;
        widget.scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      });
    }
    _pendingCount = count;
  }

  @override
  void didUpdateWidget(covariant BuildSliverChat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_scrollListener);
      widget.scrollController.addListener(_scrollListener);
    }
  }

  void _scrollListener() {
    if (!mounted) return;
    // Show "Go to Bottom" if not already at the bottom (i.e. pixels > 50)
    if (widget.scrollController.offset > 50 && !_showGoToBottomButton) {
      setState(() {
        _showGoToBottomButton = true;
      });
    }
    // Hide it when near the bottom
    else if (widget.scrollController.offset <= 50 && _showGoToBottomButton) {
      setState(() {
        _showGoToBottomButton = false;
      });
    }
  }

  @override
  void dispose() {
    PendingMessageStore.instance.removeListener(_onPendingChanged);
    widget.scrollController.removeListener(_scrollListener);
    super.dispose();
  }

  /// Groups a flat list of chats into a map keyed by date labels.
  Map<String, List<MessagesModel>> _groupChatsByDate(
    List<MessagesModel> chats,
  ) {
    Map<String, List<MessagesModel>> grouped = {};

    for (var chat in chats) {
      final date = chat.timestamp;
      final now = ServerClock.now();
      String key;

      if (_isSameDate(date, now)) {
        key = 'Today';
      } else if (_isSameDate(date, now.subtract(const Duration(days: 1)))) {
        key = 'Yesterday';
      } else {
        key = DateFormat('MMM d, yyyy').format(date);
      }

      grouped.putIfAbsent(key, () => []).add(chat);
    }

    final sortedEntries = grouped.entries.toList()
      ..sort((a, b) {
        final aDate = _parseDateKey(a.key);
        final bDate = _parseDateKey(b.key);
        return aDate.compareTo(bDate);
      });

    final sortedMap = <String, List<MessagesModel>>{};
    for (final entry in sortedEntries) {
      sortedMap[entry.key] = entry.value;
    }

    return sortedMap;
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild whenever a pending (uploading) message is added / updated / done.
    return ListenableBuilder(
      listenable: Listenable.merge([
        PendingMessageStore.instance,
        ChatService.newMessagesByChat(),
      ]),
      builder: (context, _) => _buildList(context),
    );
  }

  Widget _buildList(BuildContext context) {
    final chatData = ChatData.of(context);
    final uid = chatData.uid;
    final currentUser = chatData.currentUser;
    final scrollRegistry = chatData.scrollRegistry;

    // Pinned messages stay inline in the normal flow (they still show a
    // "Pinned" tag on the bubble itself) - the fixed PinnedMessagesBar
    // above the list is what surfaces them, matching Bitrix's behaviour.
    final groupedChats = _groupChatsByDate(widget.chats);

    // Unread messages captured when the chat was opened: they get a
    // "New messages" divider + soft highlight until the user leaves the chat.
    final newInfo = widget.searchQuery.isEmpty
        ? ChatService.newMessagesFor(uid)
        : null;
    if (newInfo != null && _scrolledToNewAnchor != newInfo.anchorUid) {
      _scrolledToNewAnchor = newInfo.anchorUid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scrollRegistry.scrollToMessage(newInfo.anchorUid);
      });
    } else if (newInfo == null) {
      _scrolledToNewAnchor = null;
    }

    final List<Widget> slivers = [];

    if (widget.searchQuery.isEmpty &&
        !widget.windowed &&
        ChatService.hasMoreMessages(uid)) {
      slivers.add(
        SliverToBoxAdapter(
          child: _LoadOlderMessagesButton(
            onLoad: () => ChatService.loadOlderMessages(uid),
          ),
        ),
      );
    }

    for (var entry in groupedChats.entries) {
      final dateLabel = entry.key;
      final chats = entry.value;

      slivers.add(
        SliverToBoxAdapter(
          child: Center(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Theme.of(
                      context,
                    ).colorScheme.shadow.withValues(alpha: 0.05),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                dateLabel,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
        ),
      );

      slivers.add(
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            final message = chats[index];
            final messageUid = message.uid;
            final isNew = newInfo != null &&
                messageUid != null &&
                newInfo.uids.contains(messageUid);
            final isNewAnchor = isNew && newInfo?.anchorUid == messageUid;
            final Widget messageWidget = _isSystemMessage(message)
                ? _SystemMessageChip(text: message.message)
                : _SelectableMessage(
                    chatUid: uid,
                    message: message,
                    child: ChatBubble(
                      chatUid: uid,
                      message: message,
                      isSender: message.senderId == currentUser,
                      isLast: message.senderId == currentUser && index == 0,
                      onOpenChat: widget.onOpenChat,
                    ),
                  );
            return ValueListenableBuilder<String?>(
              key: ValueKey(messageUid),
              valueListenable: scrollRegistry.highlightedUid,
              builder: (context, highlightedUid, child) {
                return AnimatedContainer(
                  key: messageUid != null
                      ? scrollRegistry.keyFor(messageUid)
                      : null,
                  duration: const Duration(milliseconds: 300),
                  color: (messageUid != null && highlightedUid == messageUid)
                      ? Theme.of(
                          context,
                        ).colorScheme.primary.withValues(alpha: 0.12)
                      : isNew
                          ? Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: 0.07)
                          : Colors.transparent,
                  child: child,
                );
              },
              child: isNewAnchor
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _NewMessagesDivider(count: newInfo!.uids.length),
                        messageWidget,
                      ],
                    )
                  : messageWidget,
            );
          }, childCount: chats.length),
        ),
      );
    }

    // ── Group-chat "Viewed by" indicator ──────────────────────────────
    // A single, conversation-level indicator (Bitrix-style) shown once at
    // the very bottom of the message list — never per-message. Added last
    // here (before the sliver list is reversed below) so it ends up
    // rendered below the latest message, just above the composer.
    // Hidden while searching so it doesn't sit awkwardly under a filtered
    // result set that may not even include the latest message.
    if (chatData.isGroupChat && widget.searchQuery.isEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: GroupViewedByIndicator(
            latestMessage: widget.latestMessage,
            currentUser: currentUser,
            participants: chatData.chat.participants,
          ),
        ),
      );
    }

    // Messages that are still uploading / sending go at the very bottom.
    // Skip any that Firestore already echoed back (same pre-generated id).
    if (widget.searchQuery.isEmpty) {
      final sentIds = widget.chats.map((m) => m.uid).toSet();
      final pending = PendingMessageStore.instance
          .forChat(uid)
          .where((p) => !sentIds.contains(p.id))
          .toList();
      if (pending.isNotEmpty) {
        slivers.add(
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              final p = pending[index];
              return PendingChatBubble(key: ValueKey(p.id), message: p);
            }, childCount: pending.length),
          ),
        );
      }
    }

    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.only(right:8.0),
          child: Scrollbar(
                      controller: widget.scrollController,
                      thumbVisibility: true,
                      interactive: true,
                      trackVisibility: true,
                      radius: const Radius.circular(8),
                      thickness: 8,
                      child: CustomScrollView(
              controller: widget.scrollController,
              reverse: true, // This makes the list start at the bottom
              slivers: slivers.reversed
                  .toList(), // This reverses the *order of groups* (e.g., Today, Yesterday)
            ),
          ),
        ),
        if (_showGoToBottomButton)
          Positioned(
            bottom: MediaQuery.of(context).viewInsets.bottom + 16,
            left: 0,
            right: 0,
            child: Center(
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainer.withValues(alpha: 0.9),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  elevation: 2,
                ),
                onPressed: () {
                  widget.scrollController.animateTo(
                    0.0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  );
                },
                icon: Icon(
                  Icons.arrow_downward,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                label: Text(
                  "Go to Bottom",
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _LoadOlderMessagesButton extends StatefulWidget {
  final Future<bool> Function() onLoad;
  const _LoadOlderMessagesButton({required this.onLoad});

  @override
  State<_LoadOlderMessagesButton> createState() =>
      _LoadOlderMessagesButtonState();
}

class _LoadOlderMessagesButtonState extends State<_LoadOlderMessagesButton> {
  bool _loading = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Center(
        child: TextButton.icon(
          onPressed: _loading
              ? null
              : () async {
                  setState(() => _loading = true);
                  try {
                    await widget.onLoad();
                  } finally {
                    if (mounted) setState(() => _loading = false);
                  }
                },
          icon: _loading
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.history_rounded, size: 16),
          label: Text(_loading ? 'Loading...' : 'Load older messages'),
        ),
      ),
    );
  }
}

// --- TOP-LEVEL HELPER FUNCTIONS ---

/// True for notices the app itself writes into the chat ("X left the group",
/// "Group updated by X"). They have no flag of their own, so they are
/// recognised by the sender being "System", or (older "Group updated" rows,
/// which were saved under the user's name) by the exact notice text.
bool _isSystemMessage(MessagesModel m) {
  final name = (m.senderName ?? '').trim();
  if (name.toLowerCase() == 'system') return true;
  return name.isNotEmpty && m.message.trim() == 'Group updated by $name';
}

/// "N New messages" marker shown above the first unread message when a chat
/// is opened. It disappears once the chat has been left (messages are read).
class _NewMessagesDivider extends StatelessWidget {
  final int count;
  const _NewMessagesDivider({required this.count});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final line = Expanded(
      child: Divider(height: 1, thickness: 1, color: cs.primary.withValues(alpha: 0.35)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      child: Row(
        children: [
          line,
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: cs.primary,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              count > 1 ? '$count New messages' : 'New message',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onPrimary,
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ),
          line,
        ],
      ),
    );
  }
}

/// Centered notice, styled like the date chip ("Today").
class _SystemMessageChip extends StatelessWidget {
  final String text;
  const _SystemMessageChip({required this.text});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: cs.shadow.withValues(alpha: 0.05),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: cs.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// Checks if two DateTimes are on the same calendar day.
bool _isSameDate(DateTime date1, DateTime date2) {
  return date1.year == date2.year &&
      date1.month == date2.month &&
      date1.day == date2.day;
}

/// Parses a date key ('Today', 'Yesterday', or 'MMM d, yyyy') into a DateTime.
DateTime _parseDateKey(String key) {
  final now = ServerClock.now();
  if (key == 'Today') {
    return DateTime(now.year, now.month, now.day);
  } else if (key == 'Yesterday') {
    final yesterday = now.subtract(const Duration(days: 1));
    return DateTime(yesterday.year, yesterday.month, yesterday.day);
  } else {
    return DateFormat('MMM d, yyyy').parse(key);
  }
}

class ThreadSheet extends StatefulWidget {
  final MessagesModel parentMessage;
  final ChatModel chat;

  const ThreadSheet({
    super.key,
    required this.parentMessage,
    required this.chat,
  });

  static void show(
    BuildContext context,
    MessagesModel parentMessage,
    ChatModel chat,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) =>
          ThreadSheet(parentMessage: parentMessage, chat: chat),
    );
  }

  @override
  State<ThreadSheet> createState() => _ThreadSheetState();
}

class _ThreadSheetState extends State<ThreadSheet> {
  final GlobalKey<_ChatInputBarState> _inputKey =
      GlobalKey<_ChatInputBarState>();

  @override
  Widget build(BuildContext context) {
    final parentMessage = widget.parentMessage;
    final chat = widget.chat;
    final keyboardHeight = MediaQuery.of(context).viewInsets.bottom;
    final screenHeight = MediaQuery.of(context).size.height;

    return ChatDropZone(
      canAccept: () => _inputKey.currentState?.canAcceptAttachments ?? false,
      onImported: (r) => _inputKey.currentState?.receiveImport(r),
      child: Container(
      height: screenHeight * 0.85,
      margin: EdgeInsets.only(top: 24, bottom: keyboardHeight),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.symmetric(vertical: 12),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Iconsax.message_programming,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    "Thread Reply",
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(),

            Container(
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    parentMessage.senderName ?? "User",
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    parentMessage.message,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            const Divider(),

            Expanded(
              child: StreamBuilder<List<MessagesModel>>(
                stream: ChatService.getThreadMessagesStream(
                  chatId: chat.uid ?? '',
                  parentMessageId: parentMessage.uid ?? '',
                ),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(child: Text("Error: ${snapshot.error}"));
                  }
                  final replies = snapshot.data ?? [];

                  return ListenableBuilder(
                    listenable: PendingMessageStore.instance,
                    builder: (context, _) {
                      final sentIds = replies.map((r) => r.uid).toSet();
                      final pending = PendingMessageStore.instance
                          .forChat(chat.uid ?? '', threadId: parentMessage.uid)
                          .where((p) => !sentIds.contains(p.id))
                          .toList();

                      if (replies.isEmpty && pending.isEmpty) {
                        return Center(
                          child: Text(
                            "No replies yet. Be the first to reply!",
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        );
                      }

                      return ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        itemCount: pending.length + replies.length,
                        itemBuilder: (context, index) {
                          if (index < pending.length) {
                            final p = pending[index];
                            return PendingChatBubble(
                              key: ValueKey(p.id),
                              message: p,
                            );
                          }
                          final reply = replies[index - pending.length];
                          final isSender =
                              reply.senderId == parentMessage.senderId;
                          return ChatBubble(
                            chatUid: chat.uid ?? '',
                            message: reply,
                            isSender: isSender,
                            allowSelect: false,
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ),
            const Divider(),

            ChatInputBar(
              key: _inputKey,
              chat: chat,
              threadId: parentMessage.uid,
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _ChatPanelAudioPlayerBar extends StatefulWidget {
  final FileModel file;
  final VoidCallback onClose;

  const _ChatPanelAudioPlayerBar({
    super.key,
    required this.file,
    required this.onClose,
  });

  @override
  State<_ChatPanelAudioPlayerBar> createState() =>
      _ChatPanelAudioPlayerBarState();
}

class _ChatPanelAudioPlayerBarState extends State<_ChatPanelAudioPlayerBar> {
  final AudioPlayer _player = AudioPlayer();
  final List<StreamSubscription> _subs = [];
  bool _isPlaying = false;
  bool _isLoading = true;
  // false until a source has been loaded; also false again after the clip
  // ends (audioplayers releases it), so the next tap loads it again.
  bool _hasSource = false;
  double _speed = 1.0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _subs.addAll([
      _player.onPositionChanged.listen((pos) {
        if (mounted) setState(() => _position = pos);
      }),
      _player.onDurationChanged.listen((dur) {
        if (mounted) setState(() => _duration = dur);
      }),
      _player.onPlayerStateChanged.listen((state) {
        if (!mounted) return;
        setState(() {
          _isPlaying = state == PlayerState.playing;
          if (state == PlayerState.playing) _isLoading = false;
        });
      }),
      _player.onPlayerComplete.listen((_) {
        if (!mounted) return;
        setState(() {
          _isPlaying = false;
          _position = Duration.zero;
          _hasSource = false;
        });
      }),
    ]);
    _startPlayback();
  }

  Future<void> _startPlayback() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      await AudioPlayback.play(
        _player,
        widget.file.url,
        name: widget.file.name,
      );
      _hasSource = true;
      if (_speed != 1.0) {
        try {
          await _player.setPlaybackRate(_speed);
        } catch (_) {}
      }
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isPlaying = false;
        });
        FlushBar.show(
          context,
          FileFetch.serverMessage(e) ?? 'Could not play audio',
          isSuccess: false,
        );
      }
    }
  }

  Future<void> _togglePlayPause() async {
    if (_isLoading && !_isPlaying) return; // still loading
    try {
      if (_isPlaying) {
        await _player.pause();
      } else if (_hasSource) {
        await _player.resume();
      } else {
        await _startPlayback();
      }
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      // The player lost its source: load it again on the next tap.
      _hasSource = false;
      if (mounted) {
        FlushBar.show(context, 'Could not play audio', isSuccess: false);
      }
    }
  }

  Future<void> _cycleSpeed() async {
    final next = _speed == 1.0 ? 1.5 : (_speed == 1.5 ? 2.0 : 1.0);
    await _player.setPlaybackRate(next);
    if (mounted) setState(() => _speed = next);
  }

  Future<void> _handleClose() async {
    try {
      await _player.stop();
    } catch (_) {}
    widget.onClose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds.toDouble()
        : 1.0;
    final curMs = _duration.inMilliseconds > 0
        ? _position.inMilliseconds.clamp(0, _duration.inMilliseconds).toDouble()
        : 0.0;

    return Material(
      color: cs.surface,
      elevation: 2,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
          ),
        ),
        child: Row(
          children: [
            IconButton(
              onPressed: _togglePlayPause,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              icon: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: cs.primary,
                  shape: BoxShape.circle,
                ),
                child: _isLoading && !_isPlaying
                    ? Padding(
                        padding: const EdgeInsets.all(7),
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: cs.onPrimary,
                        ),
                      )
                    : Icon(
                        _isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: cs.onPrimary,
                        size: 20,
                      ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.file.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${_fmt(_position)} / ${_fmt(_duration)}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2.5,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 10,
                      ),
                    ),
                    child: Slider(
                      value: curMs,
                      max: maxMs,
                      onChanged: (v) async {
                        if (!_hasSource) return;
                        await _player.seek(Duration(milliseconds: v.toInt()));
                      },
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _cycleSpeed,
              style: TextButton.styleFrom(
                minimumSize: const Size(38, 28),
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              child: Text(
                _speed == 1.0 ? '1x' : (_speed == 1.5 ? '1.5x' : '2x'),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            IconButton(
              tooltip: 'Download',
              onPressed: () => Download.downloadWithLoading(
                context,
                widget.file.url,
                widget.file.name,
              ),
              icon: Icon(Icons.file_download_outlined, color: cs.onSurfaceVariant),
            ),
            IconButton(
              tooltip: 'Close audio player',
              onPressed: _handleClose,
              icon: Icon(Icons.close_rounded, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}