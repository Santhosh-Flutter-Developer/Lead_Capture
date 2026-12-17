part of 'chat_messages.dart';

/// Multi-select state of the open chat (messages + files), used by the
/// "Select" option of the message menu. Only one chat is selected at a time.
class ChatSelection extends ChangeNotifier {
  ChatSelection._();
  static final ChatSelection instance = ChatSelection._();

  String? _chatUid;
  final Map<String, MessagesModel> _items = <String, MessagesModel>{};

  bool isActiveFor(String chatUid) => _chatUid != null && _chatUid == chatUid;
  int get count => _items.length;
  bool isSelected(String? uid) => uid != null && _items.containsKey(uid);

  /// Selected messages, oldest first (the order they were sent in).
  List<MessagesModel> get messages {
    final list = _items.values.toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list;
  }

  void start(String chatUid, MessagesModel first) {
    final id = first.uid;
    if (id == null) return;
    _chatUid = chatUid;
    _items
      ..clear()
      ..[id] = first;
    notifyListeners();
  }

  void toggle(MessagesModel m) {
    final id = m.uid;
    if (id == null || _chatUid == null) return;
    if (_items.remove(id) == null) _items[id] = m;
    if (_items.isEmpty) _chatUid = null;
    notifyListeners();
  }

  void clear() {
    if (_chatUid == null && _items.isEmpty) return;
    _chatUid = null;
    _items.clear();
    notifyListeners();
  }

  /// Plain text for the clipboard. One message → its text (or file link);
  /// several → "[date time] Name: text" lines in chronological order.
  String toClipboardText() {
    final list = messages;
    String body(MessagesModel m) {
      final parts = <String>[];
      if (m.message.trim().isNotEmpty) parts.add(m.message.trim());
      for (final f in m.attachments) {
        final label = f.isVoice
            ? 'Voice message'
            : (f.name.isNotEmpty ? f.name : 'File');
        parts.add(f.url.isEmpty ? '[$label]' : '[$label] ${f.url}');
      }
      return parts.join('\n');
    }

    if (list.length == 1) return body(list.first);
    final fmt = DateFormat('dd/MM/yyyy hh:mm a');
    return list
        .map((m) {
          final name = (m.senderName ?? '').trim();
          final head = '[${fmt.format(m.timestamp.toLocal())}]'
              '${name.isEmpty ? '' : ' $name'}:';
          return '$head ${body(m)}';
        })
        .join('\n');
  }
}

/// Wraps one chat message: in selection mode it shows a checkbox, a
/// highlight and turns every tap on the message into select / unselect.
/// The structure never changes, so the bubble keeps its state.
class _SelectableMessage extends StatelessWidget {
  final String chatUid;
  final MessagesModel message;
  final Widget child;

  const _SelectableMessage({
    required this.chatUid,
    required this.message,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final sel = ChatSelection.instance;
    return ListenableBuilder(
      listenable: sel,
      builder: (context, _) {
        final active = sel.isActiveFor(chatUid) && message.uid != null;
        final selected = active && sel.isSelected(message.uid);
        final cs = Theme.of(context).colorScheme;
        return Container(
          color: selected ? cs.primary.withValues(alpha: 0.14) : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (active)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: ModernCheckbox(
                    value: selected,
                    onChanged: (_) => sel.toggle(message),
                  ),
                )
              else
                const SizedBox.shrink(),
              Expanded(
                child: GestureDetector(
                  behavior: active
                      ? HitTestBehavior.opaque
                      : HitTestBehavior.deferToChild,
                  onTap: active ? () => sel.toggle(message) : null,
                  child: IgnorePointer(ignoring: active, child: child),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Bar shown instead of the message box while messages are selected:
/// count, Copy, Forward and Cancel.
class _SelectionBar extends StatelessWidget {
  final String chatUid;
  final String currentUserUid;

  const _SelectionBar({required this.chatUid, required this.currentUserUid});

  Future<void> _copy(BuildContext context) async {
    final sel = ChatSelection.instance;
    final text = sel.toClipboardText();
    if (text.trim().isEmpty) {
      FlushBar.show(context, 'Nothing to copy', isSuccess: false);
      return;
    }
    final n = sel.count;
    await Clipboard.setData(ClipboardData(text: text));
    sel.clear();
    if (context.mounted) {
      FlushBar.show(
        context,
        n == 1 ? 'Message copied' : '$n messages copied',
        isSuccess: true,
      );
    }
  }

  void _forward(BuildContext context) {
    final sel = ChatSelection.instance;
    final list = sel.messages
        .where(
          (m) =>
              m.uid != null &&
              (m.message.trim().isNotEmpty || m.attachments.isNotEmpty),
        )
        .toList();
    if (list.isEmpty) {
      FlushBar.show(context, 'Nothing to forward', isSuccess: false);
      return;
    }
    ForwardMessageDialog.show(
      context,
      messages: list,
      sourceChatId: chatUid,
      currentUserUid: currentUserUid,
      onForwarded: sel.clear,
    );
  }

  @override
  Widget build(BuildContext context) {
    final sel = ChatSelection.instance;
    return ListenableBuilder(
      listenable: sel,
      builder: (context, _) {
        if (!sel.isActiveFor(chatUid)) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final cs = theme.colorScheme;
        return Material(
          color: theme.cardTheme.color ?? cs.surface,
          elevation: 6,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Cancel',
                    icon: const Icon(Icons.close),
                    onPressed: sel.clear,
                  ),
                  Expanded(
                    child: Text(
                      '${sel.count} selected',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _copy(context),
                    icon: const Icon(Iconsax.copy, size: 18),
                    label: const Text('Copy'),
                  ),
                  const SizedBox(width: 4),
                  FilledButton.icon(
                    onPressed: () => _forward(context),
                    icon: const Icon(Iconsax.send_2, size: 18),
                    label: const Text('Forward'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}