part of 'chat_messages.dart';

class ChatData extends InheritedWidget {
  final String uid;
  final String currentUser;
  final bool isGroupChat;
  final ChatModel chat;
  final ChatScrollRegistry scrollRegistry;
  final ValueChanged<FileModel>? onPlayAudio;

  const ChatData({
    required this.uid,
    required this.currentUser,
    required this.isGroupChat,
    required this.chat,
    required this.scrollRegistry,
    this.onPlayAudio,
    required super.child,
    super.key,
  });

  static ChatData of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ChatData>()!;
  }

  static ChatData? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ChatData>();
  }

  @override
  bool updateShouldNotify(covariant InheritedWidget oldWidget) => true;
}

/// Coordinates jump-to-message + temporary highlight behaviour for the chat
/// list. A single instance is owned by [_ChatMessagesState] so that its
/// [GlobalKey]s and [highlightedUid] notifier survive rebuilds of the
/// message list (only the widget tree changes, not this object).
class ChatScrollRegistry {
  final ScrollController scrollController;

  /// Returns the currently loaded (unfiltered) messages, newest first.
  final List<MessagesModel> Function() getMessages;

  /// Loads another page of older messages. Returns true if the list grew.
  final Future<bool> Function() loadMore;

  final ValueNotifier<String?> highlightedUid = ValueNotifier<String?>(null);
  final Map<String, GlobalKey> _keys = {};

  ChatScrollRegistry({
    required this.scrollController,
    required this.getMessages,
    required this.loadMore,
  });

  GlobalKey keyFor(String uid) => _keys.putIfAbsent(uid, () => GlobalKey());

  void dispose() {
    highlightedUid.dispose();
    _keys.clear();
  }

  /// Scrolls the message list so that [uid] is visible, loading older pages
  /// first if needed, then briefly highlights the bubble.
  Future<void> scrollToMessage(String uid, {bool instant = false}) async {
    var messages = getMessages();
    int guard = 0;
    while (!messages.any((m) => m.uid == uid) && guard < 30) {
      final grew = await loadMore();
      if (!grew) break;
      messages = getMessages();
      guard++;
    }
    if (!messages.any((m) => m.uid == uid)) return;
    if (!scrollController.hasClients) return;

    final revealed = await _tryReveal(uid, direction: 1, instant: instant);
    if (!revealed && scrollController.hasClients) {
      if (instant) {
        scrollController.jumpTo(0);
      } else {
        await scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
      await _tryReveal(uid, direction: 1, instant: instant);
    }
  }

  Future<bool> _tryReveal(String uid,
      {required int direction, bool instant = false}) async {
    for (int attempt = 0; attempt < 700; attempt++) {
      await Future.delayed(const Duration(milliseconds: 16));
      final ctx = _keys[uid]?.currentContext;
      if (ctx != null) {
        await Scrollable.ensureVisible(
          ctx,
          duration: instant ? Duration.zero : const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          alignment: 0.5,
        );
        _flashHighlight(uid);
        return true;
      }
      if (!scrollController.hasClients) return false;
      final pos = scrollController.position;
      final next = (pos.pixels + direction * 500).clamp(
        0.0,
        pos.maxScrollExtent,
      );
      if (next == pos.pixels) break;
      if (!instant && attempt < 25) {
        await scrollController.animateTo(
          next,
          duration: const Duration(milliseconds: 180),
          curve: Curves.linear,
        );
      } else {
        // Far-away target (e.g. an old date): hop a viewport at a time so
        // every bubble gets built on the way and its key can be found.
        final hop = instant
            ? pos.viewportDimension * 1.8
            : (pos.viewportDimension * 0.9).clamp(300.0, 1200.0);
        scrollController.jumpTo(
          (pos.pixels + direction * hop).clamp(0.0, pos.maxScrollExtent),
        );
      }
    }
    return false;
  }

  /// Briefly highlights the bubble [uid].
  void flash(String uid) => _flashHighlight(uid);

  void _flashHighlight(String uid) {
    highlightedUid.value = uid;
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (highlightedUid.value == uid) highlightedUid.value = null;
    });
  }
}