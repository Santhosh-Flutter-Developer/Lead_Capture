part of 'chat_messages.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Message ticks + "Message info" (WhatsApp style)
//   single grey tick  -> sent
//   double grey tick  -> delivered (reached the receiver's app)
//   double blue tick  -> read (every receiver has opened the chat)
// Tap the tick, long-press (mobile) or "..." menu (desktop) -> Message info.
// Desktop / web: slide-in panel on the right. Mobile: bottom sheet.
// ─────────────────────────────────────────────────────────────────────────────

const Color _kReadBlue = Color(0xFF34B7F1);

class _MessageTicks extends StatelessWidget {
  final MessagesModel message;
  final VoidCallback? onTap;
  const _MessageTicks({required this.message, this.onTap});

  @override
  Widget build(BuildContext context) {
    final level = message.tickLevel;
    final icon = Icon(
      level == 0 ? Icons.done : Icons.done_all,
      size: 15,
      color: level == 2
          ? const Color(0xFF0A84FF)
          : Theme.of(context).colorScheme.outline,
    );
    return Tooltip(
      message: switch (level) {
        2 => 'Read',
        1 => 'Delivered',
        _ => 'Sent',
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(2), child: icon),
      ),
    );
  }
}

class MessageInfoSheet {
  MessageInfoSheet._();

  static Future<void> show(
    BuildContext context, {
    required MessagesModel message,
  }) {
    if (message.uid == null) return Future.value();

    if (kIsMobile) {
      return showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          minChildSize: 0.45,
          maxChildSize: 0.95,
          builder: (_, controller) =>
              _MessageInfoBody(message: message, controller: controller),
        ),
      );
    }

    // Desktop / web: right side panel, does not touch the chat layout.
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Message info',
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, _) {
        final w = MediaQuery.of(ctx).size.width;
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Theme.of(ctx).colorScheme.surface,
            elevation: 12,
            child: SizedBox(
              width: w < 420 ? w : 400,
              height: double.infinity,
              child: SafeArea(child: _MessageInfoBody(message: message)),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, anim, _, child) => SlideTransition(
        position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
            .animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    );
  }
}

/// Profile photo; while loading / when it fails (404, CORS, no photo) the
/// first letter of the user's name stays visible instead.
/// Only a real http(s) photo counts. Empty values, bundled default assets
/// ('assets/images/user.png' -> would load the grey/blue silhouette on web)
/// and anything that is not a network URL are treated as "no photo".
String _realPhoto(String? url) {
  final u = (url ?? '').trim();
  if (u.isEmpty) return '';
  final lower = u.toLowerCase();
  if (!lower.startsWith('http://') && !lower.startsWith('https://')) return '';
  if (lower.contains('/assets/images/') ||
      lower.contains('default-avatar') ||
      lower.contains('default_avatar') ||
      lower.endsWith('/user.png')) {
    return '';
  }
  return u;
}

class _LetterNetworkAvatar extends StatelessWidget {
  final String name;
  final String url;
  final double size;
  const _LetterNetworkAvatar({
    required this.name,
    required this.url,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final letter = trimmed.isEmpty ? '?' : trimmed[0].toUpperCase();
    final base = LetterColors.getColor(letter);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            decoration: BoxDecoration(shape: BoxShape.circle, color: base),
            alignment: Alignment.center,
            child: Text(
              letter,
              style: TextStyle(
                fontSize: size * 0.42,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          if (_realPhoto(url).isNotEmpty)
            ClipOval(
              child: Image.network(
                _realPhoto(url),
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
                frameBuilder: (_, child, frame, _) =>
                    frame == null ? const SizedBox.shrink() : child,
              ),
            ),
        ],
      ),
    );
  }
}

class _MessageInfoBody extends StatefulWidget {
  final MessagesModel message;
  final ScrollController? controller;
  const _MessageInfoBody({required this.message, this.controller});

  @override
  State<_MessageInfoBody> createState() => _MessageInfoBodyState();
}

class _MessageInfoBodyState extends State<_MessageInfoBody> {
  late Future<MessageInfoModel> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<MessageInfoModel> _load() =>
      ChatService.getMessageInfo(messageId: widget.message.uid ?? '');

  static final DateFormat _clock = DateFormat('hh:mm:ss a');
  static final DateFormat _full = DateFormat('dd MMM yyyy');

  /// "Today at 03:15:54 AM" / "Yesterday at ..." / "08 Dec 2026 at ...".
  String _when(DateTime? t, [String fallback = '—']) {
    if (t == null) return fallback;
    final now = ServerClock.now();
    final d = DateTime(t.year, t.month, t.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(d).inDays;
    final day = diff == 0
        ? 'Today'
        : diff == 1
            ? 'Yesterday'
            : _full.format(t);
    return '$day at ${_clock.format(t)}';
  }

  String _previewText() {
    final t = widget.message.message.trim();
    if (t.isNotEmpty) return t;
    final n = widget.message.attachments.length;
    return n > 0 ? '📎 $n attachment${n == 1 ? '' : 's'}' : 'Message';
  }

  /// Name / photo: API value first, then the app's cached user as a backup.
  ({String name, String photo}) _who(MessageReceiptModel r) {
    var name = r.name.trim();
    var photo = _realPhoto(r.photoUrl);
    try {
      final u = CacheService.getUserByUid(r.uid);
      final cachedName = (u?.name ?? '').toString().trim();
      if ((name.isEmpty || name == 'Team Member') && cachedName.isNotEmpty) {
        name = cachedName;
      }
      if (photo.isEmpty) {
        photo = _realPhoto((u?.profileImageUrl ?? '').toString());
      }
    } catch (_) {}
    return (name: name.isEmpty ? 'Team Member' : name, photo: photo);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 4),
              Text('Message info',
                  style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        Divider(height: 1, color: cs.outlineVariant),
        Expanded(
          child: FutureBuilder<MessageInfoModel>(
            future: _future,
            builder: (context, snap) {
              final info = snap.data;
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError || info == null) {
                final err = '${snap.error ?? 'Could not load message info'}'
                    .replaceFirst('Exception: ', '');
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(err,
                            textAlign: TextAlign.center, style: text.bodyMedium),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () =>
                              setState(() => _future = _load()),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return _content(context, info);
            },
          ),
        ),
      ],
    );
  }

  Widget _content(BuildContext context, MessageInfoModel info) {
    final isGroup = info.isGroup || info.recipientCount > 1;
    final sentAt = info.sentAt ?? widget.message.timestamp;
    return ListView(
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _bubble(context, info, sentAt),
        const SizedBox(height: 20),
        if (!isGroup) _directCard(context, info, sentAt) else ..._groupCards(context, info),
      ],
    );
  }

  /// The message itself, aligned right like in the chat.
  Widget _bubble(BuildContext context, MessageInfoModel info, DateTime sentAt) {
    final cs = Theme.of(context).colorScheme;
    final level = switch (info.status) {
      'read' => 2,
      'delivered' => 1,
      _ => 0,
    };
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 12, 8),
          decoration: BoxDecoration(
            color: cs.primary,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _previewText(),
                maxLines: 8,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cs.onPrimary, fontSize: 14.5, height: 1.3),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    DateFormat('hh:mm a').format(sentAt),
                    style: TextStyle(
                      color: cs.onPrimary.withValues(alpha: 0.75),
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    level == 0 ? Icons.done : Icons.done_all,
                    size: 15,
                    color: level == 2
                        ? _kReadBlue
                        : cs.onPrimary.withValues(alpha: 0.75),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  BoxDecoration _cardDecoration(BuildContext context) => BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest
            .withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
      );

  /// One-to-one chat: Read / Delivered / Sent, each with its exact time.
  Widget _directCard(BuildContext context, MessageInfoModel info, DateTime sentAt) {
    final cs = Theme.of(context).colorScheme;
    final r = info.recipientCount > 0
        ? [...info.readBy, ...info.deliveredTo, ...info.pending].firstOrNull
        : null;
    final read = r?.read ?? false;
    final delivered = r?.delivered ?? false;
    Widget row(IconData icon, Color color, String title, String sub) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(sub,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: cs.outline)),
                  ],
                ),
              ),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: _cardDecoration(context),
      child: Column(
        children: [
          row(
            Icons.done_all,
            read ? _kReadBlue : cs.outline,
            'Read',
            read ? _when(r?.readAt, 'Time not recorded') : '—',
          ),
          Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
          row(
            Icons.done_all,
            cs.outline,
            'Delivered',
            delivered ? _when(r?.deliveredAt, 'Time not recorded') : '—',
          ),
          Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
          row(Icons.done, cs.outline, 'Sent', _when(sentAt)),
        ],
      ),
    );
  }

  /// Group chat: Read by / Delivered to / Remaining, every person with time.
  List<Widget> _groupCards(BuildContext context, MessageInfoModel info) {
    final cs = Theme.of(context).colorScheme;
    return [
      _group(
        context,
        title: 'Read by',
        icon: Icons.done_all,
        color: _kReadBlue,
        people: info.readBy,
        sub: (r) => _when(r.readAt, 'Time not recorded'),
      ),
      _group(
        context,
        title: 'Delivered to',
        icon: Icons.done_all,
        color: cs.outline,
        people: info.deliveredTo,
        sub: (r) => _when(r.deliveredAt, 'Time not recorded'),
      ),
      _group(
        context,
        title: 'Remaining',
        icon: Icons.done,
        color: cs.outline,
        people: info.pending,
        sub: (_) => 'Not delivered yet',
      ),
    ];
  }

  Widget _group(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color color,
    required List<MessageReceiptModel> people,
    required String Function(MessageReceiptModel) sub,
  }) {
    if (people.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      decoration: _cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title,
                    style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
              Text('${people.length}',
                  style: text.bodySmall?.copyWith(color: cs.outline)),
            ],
          ),
          const SizedBox(height: 6),
          for (final r in people)
            Builder(builder: (context) {
              final who = _who(r);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    _LetterNetworkAvatar(name: who.name, url: who.photo, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(who.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 1),
                          Text(sub(r),
                              style: text.bodySmall?.copyWith(color: cs.outline)),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}