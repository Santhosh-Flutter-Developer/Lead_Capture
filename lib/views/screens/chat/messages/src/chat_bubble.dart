part of 'chat_messages.dart';

class ChatBubble extends StatefulWidget {
  final String chatUid;
  final MessagesModel message;
  final bool isSender;
  final bool isLast;
  final bool isPinned;
  final Function(ChatModel chat, String opponentUid)? onOpenChat;

  /// Offers "Select" (multi-select) in the menus. Off inside thread sheets.
  final bool allowSelect;

  const ChatBubble({
    super.key,
    required this.chatUid,
    required this.message,
    required this.isSender,
    this.isLast = false,
    this.isPinned = false,
    this.onOpenChat,
    this.allowSelect = true,
  });

  @override
  State<ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<ChatBubble>
    with SingleTickerProviderStateMixin {
  Offset _slideOffset = Offset.zero;
  bool _showSlideIcon = false;

  // Overlay & Hover Logic
  final OverlayPortalController _overlayController = OverlayPortalController();
  final LayerLink _layerLink = LayerLink(); // whole row (mobile long-press menu)
  final LayerLink _bubbleLink = LayerLink(); // the bubble itself (desktop chips)
  final LayerLink _chipLink = LayerLink(); // the small reaction chip
  Timer? _hoverTimer;
  bool _isMenuHovered = false;
  bool _isBubbleHovered = false;
  bool _isPopupOpen = false;

  // Desktop / web (Bitrix style) hover state
  bool _chipHovered = false;
  bool _pickerHovered = false;
  bool _actionsHovered = false;
  bool _pickerVisible = false;
  // Picker placement, decided from the free space around the chip so it is
  // never cut off by the screen edge.
  bool _pickerExtendsRight = true;
  bool _pickerBelow = false;
  final GlobalKey _chipKey = GlobalKey();
  static const double _pickerWidth = 260;
  static const double _pickerHeight = 48;

  /// Only ONE bubble may show its hover controls at a time. This is what
  /// stops the "emoji bar shows on every message" bug: if a hover-exit is
  /// ever missed (fast mouse, scrolling, overlay disposed under the
  /// pointer), the stale bubble is hidden as soon as another one is hovered.
  static _ChatBubbleState? _activeBubble;

  late bool _isPinned;
  late MessagesModel _msg;
  MessagesModel? _replyChat;
  bool _isAdmin = false;
  String? _currentUid;

  @override
  void initState() {
    super.initState();
    _msg = widget.message;
    _isPinned = _msg.isPinned;
    _initReplyMessage();
    _checkAdmin();
    _loadCurrentUid();
  }

  Future<void> _loadCurrentUid() async {
    final uid = await Spdb.getUid();
    if (mounted && uid != _currentUid) setState(() => _currentUid = uid);
  }

  Future<void> _checkAdmin() async {
    final isAdmin = await Spdb.isAdminLoggedIn();
    if (mounted) {
      setState(() {
        _isAdmin = isAdmin;
      });
    }
  }

  @override
  void didUpdateWidget(covariant ChatBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message != widget.message) {
      _msg = widget.message;
      _isPinned = _msg.isPinned;
    }
  }

  @override
  void dispose() {
    _hoverTimer?.cancel();
    if (_activeBubble == this) _activeBubble = null;
    super.dispose();
  }

  void _initReplyMessage() async {
    if (_msg.replyFor != null) {
      final message = await ChatService.getChatMessage(
        chatId: widget.chatUid,
        messageId: _msg.replyFor!,
      );
      if (mounted) setState(() => _replyChat = message);
    }
  }

  // --- Hover Logic with Delay ---

  void _onEnterBubble() {
    _isBubbleHovered = true;
    _showMenu();
  }

  void _onExitBubble() {
    _isBubbleHovered = false;
    _startHideTimer();
  }

  void _onEnterMenu() {
    _isMenuHovered = true;
    _showMenu(); // Cancel any hide timer
  }

  void _onExitMenu() {
    _isMenuHovered = false;
    _startHideTimer();
  }

  // Desktop chips: reaction chip -> opens the emoji picker on hover.
  void _setChipHover(bool v) {
    _chipHovered = v;
    if (v) {
      _hoverTimer?.cancel();
      if (!_pickerVisible && mounted) {
        _decidePickerPlacement();
        setState(() => _pickerVisible = true);
      }
    } else {
      _startHideTimer();
    }
  }

  void _decidePickerPlacement() {
    final box = _chipKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final screenW = MediaQuery.of(context).size.width;
    const margin = 8.0;

    final canRight = rect.left + _pickerWidth <= screenW - margin;
    final canLeft = rect.right - _pickerWidth >= margin;

    // Prefer the natural side (sender chip is on the left of the bubble,
    // incoming chip on the right), but flip when there is no room.
    final preferRight = widget.isSender;
    if (preferRight) {
      _pickerExtendsRight = canRight || !canLeft;
    } else {
      _pickerExtendsRight = !canLeft && canRight;
    }

    // Not enough room above (e.g. first message under the header): open below.
    _pickerBelow = rect.top < _pickerHeight + 12;
  }

  void _setPickerHover(bool v) {
    _pickerHovered = v;
    if (v) {
      _hoverTimer?.cancel();
    } else {
      _startHideTimer();
    }
  }

  void _setActionsHover(bool v) {
    _actionsHovered = v;
    if (v) {
      _hoverTimer?.cancel();
    } else {
      _startHideTimer();
    }
  }

  void _showMenu() {
    _hoverTimer?.cancel();
    if (!kIsMobile) {
      final prev = _activeBubble;
      if (prev != null && prev != this) prev._forceHide();
      _activeBubble = this;
    }
    if (!_overlayController.isShowing) {
      _overlayController.show();
    }
  }

  /// Hides every hover control immediately and clears all hover flags
  /// (a disposed overlay never fires onExit, so flags must be reset here).
  void _forceHide() {
    _hoverTimer?.cancel();
    _isBubbleHovered = false;
    _isMenuHovered = false;
    _chipHovered = false;
    _pickerHovered = false;
    _actionsHovered = false;
    _isPopupOpen = false;
    if (_overlayController.isShowing) _overlayController.hide();
    if (_activeBubble == this) _activeBubble = null;
    if (mounted && _pickerVisible) {
      setState(() => _pickerVisible = false);
    } else {
      _pickerVisible = false;
    }
  }

  void _startHideTimer() {
    _hoverTimer?.cancel();
    _hoverTimer = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      final anyHover =
          _isBubbleHovered ||
          _isMenuHovered ||
          _chipHovered ||
          _pickerHovered ||
          _actionsHovered;
      // Don't hide while the "..." popup menu is open.
      if (!anyHover && !_isPopupOpen) {
        _forceHide();
        return;
      }
      // Picker is only visible while the chip / picker is hovered.
      final wantPicker = _chipHovered || _pickerHovered;
      if (wantPicker != _pickerVisible) {
        setState(() => _pickerVisible = wantPicker);
      }
    });
  }

  Map<String, VoidCallback> _buildActions(MessageProvider messageProvider) {
    return {
      "reply": () {
        _forceHide();
        messageProvider.replyMessage(_msg);
      },
      if (_canForward) "forward": _openForward,
      "copy": () {
        _forceHide();
        Clipboard.setData(ClipboardData(text: _msg.message));
      },
      if (_isPinned) "unpin": _pinMessage else "pin": _pinMessage,
      if (_canSelect)
        "select": () {
          _forceHide();
          ChatSelection.instance.start(widget.chatUid, _msg);
        },
      if (widget.isSender && _msg.uid != null)
        "message info": () {
          _forceHide();
          _showMessageInfo();
        },
      if (widget.isSender)
        "edit": () {
          _forceHide();
          messageProvider.editMessage(_msg);
        },
      if (widget.isSender) "delete for everyone": _handleDeleteMessage,
      "delete for me": _handleDeleteForMe,
    };
  }

  /// Sent / delivered / read time of every receiver (sender only).
  void _showMessageInfo() {
    if (!widget.isSender || _msg.uid == null) return;
    MessageInfoSheet.show(context, message: _msg);
  }

  bool get _canForward =>
      _msg.uid != null &&
      (_msg.message.trim().isNotEmpty || _msg.attachments.isNotEmpty);

  bool get _canSelect => widget.allowSelect && _msg.uid != null;

  void _openForward() {
    _forceHide();
    ForwardMessageDialog.show(
      context,
      message: _msg,
      sourceChatId: widget.chatUid,
      currentUserUid: _currentUid ?? '',
    );
  }

  /// Opens the "..." actions popup next to the small chip (desktop).
  void _openActionsMenu(BuildContext chipContext, MessageProvider provider) {
    final actions = _buildActions(provider);
    final RenderBox button = chipContext.findRenderObject() as RenderBox;
    final RenderBox overlay =
        Overlay.of(chipContext).context.findRenderObject() as RenderBox;
    final RelativeRect position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(Offset.zero, ancestor: overlay),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );

    _isPopupOpen = true;
    showMenu<String>(
      context: chipContext,
      position: position,
      items: [
        for (final i in actions.keys)
          PopupMenuItem(
            value: i,
            child: Text(
              i.capitalizeFirst,
              style: Theme.of(chipContext).textTheme.bodyLarge,
            ),
          ),
      ],
    ).then((value) {
      _isPopupOpen = false;
      if (!mounted) return;
      if (value != null) {
        actions[value]!();
      } else {
        _startHideTimer();
      }
    });
  }

  // --- Gestures ---

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    double dx = details.primaryDelta!;
    setState(() {
      if (widget.isSender && dx < 0) {
        _slideOffset = Offset((_slideOffset.dx + dx).clamp(-60, 0), 0);
        _showSlideIcon = true;
      } else if (!widget.isSender && dx > 0) {
        _slideOffset = Offset((_slideOffset.dx + dx).clamp(0, 60), 0);
        _showSlideIcon = true;
      }
    });
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    final threshold = widget.isSender
        ? _slideOffset.dx <= -40
        : _slideOffset.dx >= 40;
    if (threshold) _triggerSwipeAction();
    setState(() {
      _slideOffset = Offset.zero;
      _showSlideIcon = false;
    });
  }

  void _triggerSwipeAction() {
    Provider.of<MessageProvider>(context, listen: false).replyMessage(_msg);
  }

  void _onDoubleTap() {
    _addReaction("❤️");
  }

  /// "+" next to the quick reactions: opens the full emoji picker and
  /// reacts with whatever is chosen.
  Future<void> _openFullEmojiPicker() async {
    // Keeps the hover controls alive while the picker is open.
    _isPopupOpen = true;
    final emoji = await showEmojiReactionPicker(context);
    _isPopupOpen = false;
    if (!mounted) return;
    if (emoji != null && emoji.isNotEmpty) {
      _addReaction(emoji);
    } else {
      _startHideTimer();
    }
  }

  void _addReaction(String emoji) async {
    // Optimistic UI update could be added here
    final uid = await Spdb.getUid();
    if (uid == null) return;

    if (mounted) _forceHide();

    await ChatService.toggleReaction(
      chatId: widget.chatUid,
      messageId: _msg.uid!,
      emoji: emoji,
      userId: uid,
    );

    final updated = await ChatService.getChatMessage(
      chatId: widget.chatUid,
      messageId: _msg.uid!,
    );
    if (mounted) setState(() => _msg = updated);
  }

  void _pinMessage() async {
    _forceHide();
    await ChatService.togglePin(
      chatId: widget.chatUid,
      messageId: _msg.uid!,
      value: !_isPinned,
    );
    final updated = await ChatService.getChatMessage(
      chatId: widget.chatUid,
      messageId: _msg.uid!,
    );
    if (mounted) {
      setState(() {
        _msg = updated;
        _isPinned = updated.isPinned;
      });
    }
  }

  void _handleDeleteMessage() async {
    _forceHide();
    final confirm = await showDialog(
      barrierDismissible: false,
      context: context,
      builder: (context) =>
          const ConfirmDialog(title: "Delete", content: "Delete this message?"),
    );
    if (confirm != true) return;
    await ChatService.deleteChatMessage(
      chatId: widget.chatUid,
      messageId: _msg.uid!,
    );
  }

  void _handleDeleteForMe() async {
    _forceHide();
    if (_msg.uid == null || _msg.uid!.isEmpty) return;
    final confirm = await showDialog(
      barrierDismissible: false,
      context: context,
      builder: (context) => const ConfirmDialog(
        title: "Delete for me",
        content: "Remove this message from your view?",
      ),
    );
    if (confirm != true) return;
    await ChatService.deleteMessageForMe(
      chatId: widget.chatUid,
      messageId: _msg.uid!,
    );
  }

  void _showMobileChatOptions() async {
    if (!kIsTouchDevice) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await Sheet.showSheet(
      context,
      widget: ChatOptions(
        delete: _isAdmin && widget.isSender,
        edit: widget.isSender,
        info: widget.isSender && _msg.uid != null,
        select: _canSelect,
        // Phone browser: reactions live in this sheet (no hover picker).
        onReaction: kIsTouchWeb && _msg.uid != null ? _addReaction : null,
      ),
      size: (widget.isSender ? 0.58 : 0.48) +
          (kIsTouchWeb ? 0.1 : 0) +
          (_canSelect ? 0.08 : 0),
    );

    if (result != null && mounted) {
      final provider = Provider.of<MessageProvider>(context, listen: false);
      if (result == 1) provider.editMessage(_msg);
      if (result == 2) _handleDeleteMessage();
      if (result == 6) _handleDeleteForMe();
      if (result == 3) provider.replyMessage(_msg);
      if (result == 4) Clipboard.setData(ClipboardData(text: _msg.message));
      if (result == 5 && _canForward) _openForward();
      if (result == 7) _showMessageInfo();
      if (result == 8 && _canSelect) {
        ChatSelection.instance.start(widget.chatUid, _msg);
      }
    }
  }

  void _onReactionTap(String emoji) async {
    final uid = await Spdb.getUid();
    if (uid == null) return;

    await ChatService.toggleReaction(
      chatId: widget.chatUid,
      messageId: _msg.uid!,
      emoji: emoji,
      userId: uid,
    );

    final updated = await ChatService.getChatMessage(
      chatId: widget.chatUid,
      messageId: _msg.uid!,
    );

    if (mounted) setState(() => _msg = updated);
  }

  // ------------------------------------------------------------------
  // Desktop / web overlay (Bitrix style)
  //   • hover the bubble     -> small 👍 chip on the bubble's bottom edge
  //                             + small "..." chip beside the bubble
  //   • hover the 👍 chip    -> emoji picker pops up above it
  //   • click an emoji / chip-> react
  // ------------------------------------------------------------------
  Widget _buildDesktopOverlay(MessageProvider messageProvider) {
    final isSender = widget.isSender;
    final theme = Theme.of(context);

    BoxDecoration chipDecoration() => BoxDecoration(
      color: theme.cardTheme.color ?? theme.colorScheme.surface,
      shape: BoxShape.circle,
      border: Border.all(color: theme.colorScheme.outlineVariant),
      boxShadow: [
        BoxShadow(
          color: theme.colorScheme.shadow.withValues(alpha: 0.18),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
    );

    return Stack(
      children: [
        // 1) "..." actions chip, beside the bubble (top corner)
        CompositedTransformFollower(
          link: _bubbleLink,
          showWhenUnlinked: false,
          targetAnchor: isSender ? Alignment.topLeft : Alignment.topRight,
          followerAnchor: isSender ? Alignment.topRight : Alignment.topLeft,
          offset: Offset(isSender ? -6 : 6, 0),
          child: Align(
            alignment: isSender ? Alignment.topRight : Alignment.topLeft,
            child: MouseRegion(
              onEnter: (_) => _setActionsHover(true),
              onExit: (_) => _setActionsHover(false),
              child: Builder(
                builder: (chipContext) => GestureDetector(
                  onTap: () => _openActionsMenu(chipContext, messageProvider),
                  child: Tooltip(
                    message: 'More',
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: chipDecoration(),
                      child: Icon(
                        Icons.more_horiz,
                        size: 16,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        // 2) small 👍 reaction chip on the bubble's bottom edge.
        //    Placed on the side opposite to the existing reaction chips.
        CompositedTransformFollower(
          link: _bubbleLink,
          showWhenUnlinked: false,
          targetAnchor: isSender ? Alignment.bottomLeft : Alignment.bottomRight,
          followerAnchor: isSender
              ? Alignment.bottomLeft
              : Alignment.bottomRight,
          // Mostly below the bubble edge so it doesn't cover the reactions
          // that now sit inside the bubble.
          offset: Offset(isSender ? 10 : -10, 18),
          child: Align(
            alignment: isSender ? Alignment.bottomLeft : Alignment.bottomRight,
            child: CompositedTransformTarget(
              link: _chipLink,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => _setChipHover(true),
                onExit: (_) => _setChipHover(false),
                child: GestureDetector(
                  onTap: () => _addReaction("👍"),
                  child: Container(
                    key: _chipKey,
                    width: 26,
                    height: 26,
                    decoration: chipDecoration(),
                    child: const Icon(
                      Icons.thumb_up_alt_rounded,
                      size: 14,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        // 3) emoji picker, only while the chip / picker is hovered.
        //    Side (left/right) and vertical position are chosen from the
        //    free space so it never goes behind the screen edge.
        if (_pickerVisible)
          CompositedTransformFollower(
            link: _chipLink,
            showWhenUnlinked: false,
            targetAnchor: Alignment(
              _pickerExtendsRight ? -1 : 1,
              _pickerBelow ? 1 : -1,
            ),
            followerAnchor: Alignment(
              _pickerExtendsRight ? -1 : 1,
              _pickerBelow ? -1 : 1,
            ),
            offset: Offset(0, _pickerBelow ? 4 : -4),
            child: Align(
              alignment: Alignment(
                _pickerExtendsRight ? -1 : 1,
                _pickerBelow ? -1 : 1,
              ),
              child: MouseRegion(
                onEnter: (_) => _setPickerHover(true),
                onExit: (_) => _setPickerHover(false),
                child: _EmojiPickerBar(
                  alignment: Alignment(
                    _pickerExtendsRight ? -1 : 1,
                    _pickerBelow ? -1 : 1,
                  ),
                  onSelected: _addReaction,
                  onMore: _openFullEmojiPicker,
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final messageProvider = Provider.of<MessageProvider>(
      context,
      listen: false,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      child: CompositedTransformTarget(
        link: _layerLink,
        child: OverlayPortal(
          controller: _overlayController,
          overlayChildBuilder: (BuildContext context) {
            // Desktop / web: Bitrix style chips + picker.
            if (!kIsMobile) return _buildDesktopOverlay(messageProvider);

            // Mobile (long press): the original full menu.
            return CompositedTransformFollower(
              link: _layerLink,
              showWhenUnlinked: false,
              targetAnchor: widget.isSender
                  ? Alignment.topRight
                  : Alignment.topLeft,
              followerAnchor: widget.isSender
                  ? Alignment.bottomRight
                  : Alignment.bottomLeft,
              offset: const Offset(0, -6),
              child: Align(
                alignment: widget.isSender
                    ? Alignment.bottomRight
                    : Alignment.bottomLeft,
                child: MouseRegion(
                  onEnter: (_) => _onEnterMenu(),
                  onExit: (_) => _onExitMenu(),
                  child: _ChatBubbleHoverMenu(
                    isSender: widget.isSender,
                    onReaction: _addReaction,
                    onMoreReactions: _openFullEmojiPicker,
                    onMenuStateChanged: (isOpen) {
                      _isPopupOpen = isOpen;
                      if (!isOpen) _startHideTimer();
                    },
                    actions: _buildActions(messageProvider),
                  ),
                ),
              ),
            );
          },
          child: GestureDetector(
            // Touch only: on desktop/web a mouse double-click must select a
            // word of the message text (reactions use the hover chip there).
            onDoubleTap: kIsMobile ? _onDoubleTap : null,
            onLongPress: () {
              if (kIsMobile) {
                _onEnterMenu();
              } else if (kIsTouchWeb) {
                // Phone browser: long-press on text selects it (selectable
                // text handles that). Long-press on any other part of the
                // bubble (padding, attachments) opens the options + reactions.
                _showMobileChatOptions();
              }
            },
            onLongPressCancel: () {
              if (kIsMobile) {
                _onExitMenu();
              }
            },
            child: _ChatBubbleCore(
              slideOffset: _slideOffset,
              showSlideIcon: _showSlideIcon,
              isSender: widget.isSender,
              message: _msg,
              replyChat: _replyChat,
              isLast: widget.isLast,
              isPinned: _isPinned,
              onHorizontalDragUpdate: _onHorizontalDragUpdate,
              onHorizontalDragEnd: _onHorizontalDragEnd,
              onLongPress: _showMobileChatOptions,
              onMenuTap: kIsTouchWeb ? _showMobileChatOptions : null,
              onShowInfo: _showMessageInfo,
              onReactionTap: _onReactionTap,
              currentUserId: _currentUid,
              onOpenChat: widget.onOpenChat,
              // Hover is tracked on the BUBBLE only (not the whole row), so
              // empty space beside a short message no longer triggers it.
              bubbleLink: kIsMobile ? null : _bubbleLink,
              onBubbleEnter: kIsMobile ? null : _onEnterBubble,
              onBubbleExit: kIsMobile ? null : _onExitBubble,
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatBubbleCore extends StatelessWidget {
  final Offset slideOffset;
  final bool showSlideIcon;
  final bool isSender;
  final MessagesModel message;
  final MessagesModel? replyChat;
  final bool isLast;
  final bool isPinned;
  final ValueChanged<DragUpdateDetails> onHorizontalDragUpdate;
  final ValueChanged<DragEndDetails> onHorizontalDragEnd;
  final VoidCallback onLongPress;

  /// Phone browsers only: tap on the visible "..." button next to the bubble.
  final VoidCallback? onMenuTap;
  final VoidCallback? onShowInfo;
  final Function(String)? onReactionTap;
  final String? currentUserId;
  final Function(ChatModel chat, String opponentUid)? onOpenChat;
  final LayerLink? bubbleLink;
  final VoidCallback? onBubbleEnter;
  final VoidCallback? onBubbleExit;

  const _ChatBubbleCore({
    required this.slideOffset,
    required this.showSlideIcon,
    required this.isSender,
    required this.message,
    required this.replyChat,
    required this.isLast,
    required this.isPinned,
    required this.onHorizontalDragUpdate,
    required this.onHorizontalDragEnd,
    required this.onLongPress,
    this.onMenuTap,
    this.onShowInfo,
    this.onReactionTap,
    this.currentUserId,
    this.onOpenChat,
    this.bubbleLink,
    this.onBubbleEnter,
    this.onBubbleExit,
  });

  /// Opens (or creates) the one-to-one chat with [opponentUid].
  Future<void> _openIndividualChat(
    BuildContext context,
    String opponentUid,
  ) async {
    try {
      final uid = await Spdb.getUid();
      if (uid == null || uid.isEmpty || opponentUid.isEmpty) return;
      // Tapping your own avatar / unknown sender does nothing.
      if (opponentUid == uid) return;

      String? chatId = await ChatService.getChatUid(opponentUid);
      chatId ??= await ChatService.createIndividualChat(userId: opponentUid);

      final chat = await ChatService.getChat(uid: chatId);
      if (chat == null) return;
      if (!context.mounted) return;

      if (!kIsMobile && onOpenChat != null) {
        // Desktop: swap the right pane to that person's chat.
        onOpenChat!(chat, opponentUid);
        return;
      }

      Navigate.route(
        context,
        ChatMessages(chat: chat, currentUser: uid, opponentUid: opponentUid),
      );
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (!context.mounted) return;
      FlushBar.show(
        context,
        'Failed to open chat',
        isSuccess: false,
        error: e,
        stackTrace: st,
      );
    }
  }

  Widget _touchMenuButton(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkResponse(
        onTap: onMenuTap,
        radius: 20,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(Icons.more_horiz, size: 20, color: cs.onSurfaceVariant),
        ),
      ),
    );
  }

  /// Anchors the desktop hover chips to the bubble and tracks hover on it.
  Widget _wrapHover(Widget child) {
    if (bubbleLink == null) return child;
    return CompositedTransformTarget(
      link: bubbleLink!,
      child: MouseRegion(
        onEnter: (_) => onBubbleEnter?.call(),
        onExit: (_) => onBubbleExit?.call(),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chatData = ChatData.of(context);
    final isGroupChat = chatData.isGroupChat;
    return Transform.translate(
      offset: slideOffset,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: isSender ? Alignment.centerRight : Alignment.centerLeft,
        children: [
          if (showSlideIcon)
            Positioned.fill(
              child: Align(
                alignment: isSender
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Icon(
                    Icons.reply,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              ),
            ),
          Column(
            crossAxisAlignment: isSender
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (isPinned)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.push_pin, size: 12, color: AppColors.orange),
                      SizedBox(width: 4),
                      Text(
                        "Pinned",
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
              if ((!isSender && isLast) || (isGroupChat && !isSender)) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 2),
                  child: Text(
                    CacheService.getUserByUid(message.senderId)?.name ??
                        'User',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // Phone browser: always-visible "..." (no hover on touch).
                  if (isSender && onMenuTap != null) _touchMenuButton(context),
                  if (!isSender) ...[
                    _ChatBubbleSenderAvatar(
                      senderId: message.senderId,
                      // Group chat: tap a member's avatar -> open their
                      // individual chat.
                      onTap: isGroupChat
                          ? () => _openIndividualChat(
                              context,
                              message.senderId,
                            )
                          : null,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Column(
                      crossAxisAlignment: isSender
                          ? CrossAxisAlignment.end
                          : CrossAxisAlignment.start,
                      children: [
                        _wrapHover(
                          _ChatBubbleMessageBox(
                            isSender: isSender,
                            message: message,
                            replyChat: replyChat,
                            onOpenChat: onOpenChat,
                            currentUserId: currentUserId,
                            onReactionTap: onReactionTap,
                          ),
                        ),
                        // Text messages show their reactions INSIDE the
                        // bubble (see _ChatBubbleMessageBox). Only
                        // attachment-only messages (no text bubble) keep
                        // them underneath.
                        if (message.reactions.isNotEmpty &&
                            message.message.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: _ReactionChips(
                              reactions: message.reactions,
                              isSender: isSender,
                              currentUserId: currentUserId,
                              onTap: onReactionTap,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!isSender && onMenuTap != null) _touchMenuButton(context),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 2, left: 4, right: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      DateFormat('hh:mm a').format(message.timestamp),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                    if (isSender) ...[
                      const SizedBox(width: 4),
                      _MessageTicks(message: message, onTap: onShowInfo),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChatBubbleMessageBox extends StatefulWidget {
  final bool isSender;
  final MessagesModel message;
  final MessagesModel? replyChat;
  final Function(ChatModel chat, String opponentUid)? onOpenChat;
  final String? currentUserId;
  final Function(String)? onReactionTap;

  const _ChatBubbleMessageBox({
    required this.isSender,
    required this.message,
    required this.replyChat,
    this.onOpenChat,
    this.currentUserId,
    this.onReactionTap,
  });

  @override
  State<_ChatBubbleMessageBox> createState() => _ChatBubbleMessageBoxState();
}

class _ChatBubbleMessageBoxState extends State<_ChatBubbleMessageBox> {
  Timer? hoverTimer;

  // Selectable message text (desktop / web) with tag chips inside it.
  late final FocusNode _msgFocus = FocusNode(onKeyEvent: _onMsgKey);
  TextSelection _msgSel = const TextSelection.collapsed(offset: -1);
  String _msgFull = '';
  List<String> _chipLabels = const [];

  @override
  void dispose() {
    hoverTimer?.cancel();
    _msgFocus.dispose();
    _overlayEntry?.remove();
    super.dispose();
  }

  /// Selected text as the user sees it: each chip (a placeholder character in
  /// the selectable text) is copied as the tagged name.
  String _selectedMessageText(TextSelection sel) {
    if (!sel.isValid || sel.isCollapsed) return '';
    final start = sel.start.clamp(0, _msgFull.length);
    final end = sel.end.clamp(0, _msgFull.length);
    var chip = 0;
    for (var i = 0; i < start; i++) {
      if (_msgFull.codeUnitAt(i) == 0xFFFC) chip++;
    }
    final b = StringBuffer();
    for (var i = start; i < end; i++) {
      if (_msgFull.codeUnitAt(i) == 0xFFFC) {
        if (chip < _chipLabels.length) b.write(_chipLabels[chip]);
        chip++;
      } else {
        b.write(_msgFull[i]);
      }
    }
    return b.toString();
  }

  KeyEventResult _onMsgKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _chipLabels.isEmpty) {
      return KeyEventResult.ignored;
    }
    final isCopy =
        event.logicalKey == LogicalKeyboardKey.keyC &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed);
    if (!isCopy) return KeyEventResult.ignored;
    final text = _selectedMessageText(_msgSel);
    if (text.isEmpty) return KeyEventResult.ignored;
    Clipboard.setData(ClipboardData(text: text));
    return KeyEventResult.handled;
  }

  Future<void> _openChat(BuildContext context, MentionModel mention) async {
    final cid = await Spdb.getCid();
    final uid = await Spdb.getUid();
    final opponentUid = mention.uid;

    if (uid == null) return;

    String? chatId = await ChatService.getChatUid(opponentUid);

    chatId ??= await ChatService.createIndividualChat(userId: opponentUid);

    final chat = await ChatService.getChat(uid: chatId);

    if (chat == null) return;

    // 🔹 Step 4: Navigate
    if (!kIsMobile && widget.onOpenChat != null) {
      widget.onOpenChat!(chat, opponentUid);
      return;
    }

    Navigate.route(
      context,
      ChatMessages(chat: chat, currentUser: uid, opponentUid: opponentUid),
    );
  }

  OverlayEntry? _overlayEntry;

  // void _showProfileOverlay(
  //   BuildContext context,
  //   Offset globalPosition,
  //   MentionModel mention,
  // ) {
  //   _hideProfileOverlay(); // prevent stacking

  //   final user = CacheService.adminByUid(mention.uid);
  //   if (user == null) return;

  //   final overlay = Overlay.of(context);
  //   final renderBox = overlay.context.findRenderObject() as RenderBox;

  //   final localOffset = renderBox.globalToLocal(globalPosition);

  //   final screenWidth = MediaQuery.of(context).size.width;
  //   final left = (localOffset.dx.clamp(10, screenWidth - 220)).toDouble();
  //   _overlayEntry = OverlayEntry(
  //     builder: (context) => Positioned(
  //       left: left,
  //       top: localOffset.dy + 20,
  //       child: Material(
  //         color: Colors.transparent,
  //         child: Container(
  //           constraints: const BoxConstraints(maxWidth: 200),
  //           padding: const EdgeInsets.all(8),
  //           decoration: BoxDecoration(
  //             color: Colors.white,
  //             borderRadius: BorderRadius.circular(10),
  //             boxShadow: [
  //               BoxShadow(
  //                 color: Colors.black.withValues(alpha: 0.15),
  //                 blurRadius: 10,
  //               ),
  //             ],
  //           ),
  //           child: CreatedByWidget(userData: user),
  //         ),
  //       ),
  //     ),
  //   );
  //   overlay.insert(_overlayEntry!);
  // }

  void _hideProfileOverlay() {
    hoverTimer?.cancel();
    hoverTimer = Timer(const Duration(milliseconds: 150), () {
      _overlayEntry?.remove();
      _overlayEntry = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final urlRegex = RegExp(r'((?:https?:\/\/|www\.)[^\s\)\]\}]+)', caseSensitive: false);
    final match = urlRegex.firstMatch(widget.message.message);
    final rawUrl = match?.group(0);
    final url = rawUrl == null
        ? null
        : (rawUrl.toLowerCase().startsWith('www.') ? 'https://$rawUrl' : rawUrl);

    return Column(
      crossAxisAlignment: widget.isSender
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        // Forwarded attachment without text (no bubble): label above it.
        if (widget.message.forwardFrom != null &&
            widget.message.message.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 4, bottom: 2),
            child: _forwardedLabel(context, onBubble: false),
          ),

        // Attachments first; the typed message (caption) shows UNDER them.
        if (widget.message.attachments.isNotEmpty) ...[
          AttachmentPreview(
            attachments: widget.message.attachments,
            isSender: widget.isSender,
          ),
          if (widget.message.message.isNotEmpty) const SizedBox(height: 4),
        ],

        if (widget.message.message.isNotEmpty)
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.75,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: widget.isSender
                  ? null
                  : Theme.of(context).colorScheme.surfaceContainerHighest,
              gradient: widget.isSender
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF0052D4),
                        Color(0xFF4364F7),
                        Color(0xFF6FB1FC),
                      ],
                    )
                  : null,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: widget.isSender
                    ? const Radius.circular(18)
                    : const Radius.circular(4),
                bottomRight: widget.isSender
                    ? const Radius.circular(4)
                    : const Radius.circular(18),
              ),
              boxShadow: [
                BoxShadow(
                  color: widget.isSender
                      ? const Color(0xFF4364F7).withValues(alpha: 0.28)
                      : Theme.of(
                          context,
                        ).colorScheme.shadow.withValues(alpha: 0.06),
                  blurRadius: widget.isSender ? 10 : 4,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.message.forwardFrom != null)
                  _forwardedLabel(context),
                if (widget.replyChat != null)
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // Tap the quoted (parent) message -> scroll to it and
                    // flash it.
                    onTap: () {
                      final registry = ChatData.maybeOf(context)?.scrollRegistry;
                      final parentId =
                          widget.message.replyFor ?? widget.replyChat?.uid;
                      if (registry != null &&
                          parentId != null &&
                          parentId.isNotEmpty) {
                        registry.scrollToMessage(parentId);
                      }
                    },
                    child: Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                      border: Border(
                        left: BorderSide(
                          color: Theme.of(context).colorScheme.primary,
                          width: 3,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          CacheService.getUserByUid(
                                widget.replyChat!.senderId,
                              )?.name ??
                              'User',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.replyChat!.message,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  ),
                  ),
                _buildMessageWithMentions(context, widget.message.message),
                // Reactions live INSIDE the bubble (Bitrix style).
                if (widget.message.reactions.values.any((u) => u.isNotEmpty))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _ReactionChips(
                      reactions: widget.message.reactions,
                      isSender: widget.isSender,
                      currentUserId: widget.currentUserId,
                      onTap: widget.onReactionTap,
                    ),
                  ),
              ],
            ),
          ),

        // Link preview (only when the message has no attachment).
        if (url != null && widget.message.attachments.isEmpty)
          UrlPreview(url: url, isSender: widget.isSender),
      ],
    );
  }

  /// "↪ Forwarded from <original author>"
  Widget _forwardedLabel(BuildContext context, {bool onBubble = true}) {
    final cs = Theme.of(context).colorScheme;
    final Color color = onBubble && widget.isSender
        ? cs.onPrimary.withValues(alpha: 0.85)
        : cs.onSurfaceVariant;
    final from = widget.message.forwardFrom;
    final name = from == null ? '' : _resolveSenderName(from);

    return Padding(
      padding: EdgeInsets.only(bottom: onBubble ? 4 : 0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Iconsax.send_2, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              name.isEmpty || name == 'User'
                  ? 'Forwarded'
                  : 'Forwarded from $name',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openChatUrl(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    final href = trimmed.toLowerCase().startsWith('www.') ? 'https://$trimmed' : trimmed;
    final uri = Uri.tryParse(href);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  List<InlineSpan> _buildLinkifiedSpans(
    String segment,
    TextStyle baseStyle,
    Color linkColor,
  ) {
    final regex = RegExp(r'((?:https?:\/\/|www\.)[^\s\)\]\}]+)', caseSensitive: false);
    final spans = <InlineSpan>[];
    int last = 0;
    for (final m in regex.allMatches(segment)) {
      if (m.start > last) {
        spans.add(TextSpan(text: segment.substring(last, m.start), style: baseStyle));
      }
      final urlText = m.group(0)!;
      spans.add(
        TextSpan(
          text: urlText,
          style: baseStyle.copyWith(
            color: linkColor,
            decoration: TextDecoration.underline,
            decorationColor: linkColor,
            fontWeight: FontWeight.w600,
          ),
          recognizer: TapGestureRecognizer()..onTap = () => _openChatUrl(urlText),
        ),
      );
      last = m.end;
    }
    if (last < segment.length) {
      spans.add(TextSpan(text: segment.substring(last), style: baseStyle));
    }
    return spans;
  }

  /// Where each saved tag really sits in [text]. The saved offsets are used
  /// when they still point at the tag's name; otherwise (e.g. the message was
  /// edited) the name is searched for, so tags never break.
  List<_MentionRange> _resolveMentionRanges(
    String text,
    List<MentionModel> mentions,
  ) {
    final ranges = <_MentionRange>[];

    bool overlaps(int s, int e) =>
        ranges.any((r) => s < r.end && e > r.start);

    for (final m in mentions) {
      final name = m.name.trim();
      if (name.isEmpty) continue;

      final s = m.start;
      final e = m.end;
      if (s != null && e != null && s >= 0 && e <= text.length && s < e) {
        var shown = text.substring(s, e);
        // Old data may still carry a leading "@".
        if (shown.startsWith('@')) shown = shown.substring(1);
        if (shown == name && !overlaps(s, e)) {
          ranges.add(_MentionRange(s, e, m));
          continue;
        }
      }

      // Fallback: first free occurrence of the name.
      var from = 0;
      while (true) {
        final at = text.indexOf(name, from);
        if (at == -1) break;
        final end = at + name.length;
        if (!overlaps(at, end)) {
          ranges.add(_MentionRange(at, end, m));
          break;
        }
        from = at + 1;
      }
    }

    ranges.sort((a, b) => a.start.compareTo(b.start));
    return ranges;
  }

  Widget _mentionChip(BuildContext context, _MentionRange range, String text) {
    final cs = Theme.of(context).colorScheme;
    final mention = range.mention;
    // "@All members" tags everybody: every receiver sees the warm "you were
    // tagged" highlight, the sender sees a normal tag in their own bubble.
    final isAll = mention.isAll;
    // The person who was tagged is the one looking at the message.
    final isMe = isAll
        ? !widget.isSender
        : widget.currentUserId != null && mention.uid == widget.currentUserId;

    var label = text.substring(range.start, range.end);
    if (label.startsWith('@')) label = label.substring(1); // never show "@"

    final Color background;
    final Color foreground;
    if (isMe) {
      // "You were tagged": a different, warm highlight that stands out from
      // the normal tags (works on both the light and the blue bubble).
      background = const Color(0xFFFFE066);
      foreground = const Color(0xFF3D2F00);
    } else if (widget.isSender) {
      // Normal tag inside my own (blue) bubble.
      background = Colors.white.withValues(alpha: 0.24);
      foreground = Colors.white;
    } else {
      background = cs.primary.withValues(alpha: 0.12);
      foreground = cs.primary;
    }

    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: isAll
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.groups_rounded, size: 14, color: foreground),
                const SizedBox(width: 3),
                Text(
                  label,
                  style: TextStyle(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            )
          : Text(
              label,
              style: TextStyle(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
    );

    // Tapping yourself (or "All members") has nowhere to go; everybody else
    // opens the personal chat with that person.
    if (isMe || isAll) return chip;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (event) {
        hoverTimer?.cancel();
      },
      onExit: (event) {
        _hideProfileOverlay();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openChat(context, mention),
        child: chip,
      ),
    );
  }

  /// Selectable version of the message (desktop / web). Tags keep their
  /// rounded chip look ([_mentionChip]); they sit inside the selectable text
  /// and are copied as the tagged name.
  Widget _selectableMessage(
    BuildContext context,
    String text,
    List<_MentionRange> ranges,
    TextStyle baseStyle,
    Color linkColor,
  ) {
    final spans = <InlineSpan>[];
    final labels = <String>[];
    var cur = 0;

    for (final range in ranges) {
      if (cur < range.start) {
        spans.addAll(
          _buildLinkifiedSpans(
            text.substring(cur, range.start),
            baseStyle,
            linkColor,
          ),
        );
      }
      var label = text.substring(range.start, range.end);
      if (label.startsWith('@')) label = label.substring(1);
      labels.add(label);
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Builder(
            builder: (context) => _mentionChip(context, range, text),
          ),
        ),
      );
      cur = range.end;
    }
    if (cur < text.length) {
      spans.addAll(
        _buildLinkifiedSpans(text.substring(cur), baseStyle, linkColor),
      );
    }

    final root = TextSpan(style: baseStyle, children: spans);
    _msgFull = root.toPlainText(includeSemanticsLabels: false);
    _chipLabels = labels;

    return SelectableText.rich(
      root,
      style: baseStyle,
      focusNode: _msgFocus,
      onSelectionChanged: (selection, cause) => _msgSel = selection,
      contextMenuBuilder: (context, editableTextState) {
        final items = editableTextState.contextMenuButtonItems.map((item) {
          if (item.type != ContextMenuButtonType.copy || labels.isEmpty) {
            return item;
          }
          return ContextMenuButtonItem(
            type: ContextMenuButtonType.copy,
            onPressed: () {
              final selected = _selectedMessageText(
                editableTextState.textEditingValue.selection,
              );
              if (selected.isNotEmpty) {
                Clipboard.setData(ClipboardData(text: selected));
              }
              editableTextState.hideToolbar();
            },
          );
        }).toList();
        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: editableTextState.contextMenuAnchors,
          buttonItems: items,
        );
      },
    );
  }

  Widget _buildMessageWithMentions(BuildContext context, String text) {
    final Color textColor = widget.isSender
        ? Theme.of(context).colorScheme.onPrimary
        : Theme.of(context).colorScheme.onSurface;
    final Color linkColor = widget.isSender
        ? Colors.white
        : Theme.of(context).colorScheme.primary;
    final baseStyle = TextStyle(color: textColor);
    final mentions = widget.message.mentions ?? [];

    // Desktop / web: real, selectable text (mouse drag, double-click,
    // Ctrl+C, right-click Copy). Touch keeps long-press -> message menu.
    // Messages WITH tags keep the rounded chips (a chip is a widget, which
    // selectable text cannot hold), so they use the normal path below.
    // Native app keeps long-press -> menu. Browsers (desktop AND phone) get
    // selectable text; on a phone browser the "..." button opens the menu.
    if (!kIsMobile) {
      return _selectableMessage(
        context,
        text,
        _resolveMentionRanges(text, mentions),
        baseStyle,
        linkColor,
      );
    }

    if (mentions.isEmpty) {
      return RichText(
        text: TextSpan(children: _buildLinkifiedSpans(text, baseStyle, linkColor)),
      );
    }

    final ranges = _resolveMentionRanges(text, mentions);
    if (ranges.isEmpty) {
      return RichText(
        text: TextSpan(children: _buildLinkifiedSpans(text, baseStyle, linkColor)),
      );
    }

    final spans = <InlineSpan>[];
    var currentIndex = 0;

    for (final range in ranges) {
      // Normal text before the tag.
      if (currentIndex < range.start) {
        spans.addAll(
          _buildLinkifiedSpans(
            text.substring(currentIndex, range.start),
            baseStyle,
            linkColor,
          ),
        );
      }

      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Builder(
            builder: (context) => _mentionChip(context, range, text),
          ),
        ),
      );
      currentIndex = range.end;
    }

    // Remaining text.
    if (currentIndex < text.length) {
      spans.addAll(
        _buildLinkifiedSpans(text.substring(currentIndex), baseStyle, linkColor),
      );
    }

    return RichText(text: TextSpan(children: spans));
  }
}

/// A saved tag together with where it sits in the message text.
class _MentionRange {
  final int start;
  final int end;
  final MentionModel mention;
  const _MentionRange(this.start, this.end, this.mention);
}

class _ReactionChips extends StatelessWidget {
  final Map<String, List<String>> reactions;
  final bool isSender;
  final String? currentUserId;
  final Function(String)? onTap;
  const _ReactionChips({
    required this.reactions,
    required this.isSender,
    this.currentUserId,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // reactions = { "😂": ["u1","u2"], "❤️": ["u3"] }
    final entries = reactions.entries.where((e) => e.value.isNotEmpty).toList();
    final touchUi = _useTouchReactionUi();

    return Wrap(
      alignment: isSender ? WrapAlignment.end : WrapAlignment.start,
      spacing: 4,
      runSpacing: 4,
      children: entries.map((entry) {
        return _ReactionChip(
          key: ValueKey('reaction_${entry.key}'),
          emoji: entry.key,
          users: entry.value,
          isSender: isSender,
          currentUserId: currentUserId,
          // Mouse: click toggles your reaction, hover shows who reacted.
          // Touch: tap opens the "who reacted" sheet (own entry removable).
          onTap: () {
            if (touchUi) {
              _showReactionUsersSheet(
                context,
                reactions: reactions,
                currentUserId: currentUserId,
                initialEmoji: entry.key,
                onRemoveOwn: (emoji) => onTap?.call(emoji),
              );
            } else {
              onTap?.call(entry.key);
            }
          },
        );
      }).toList(),
    );
  }
}

class _ChatBubbleHoverMenu extends StatefulWidget {
  final bool isSender;
  final Function(String) onReaction;
  final VoidCallback? onMoreReactions;
  final Map<String, VoidCallback> actions;
  final ValueChanged<bool>? onMenuStateChanged; // FIX: New callback

  const _ChatBubbleHoverMenu({
    required this.isSender,
    required this.onReaction,
    this.onMoreReactions,
    required this.actions,
    this.onMenuStateChanged, // FIX: New callback
  });

  @override
  State<_ChatBubbleHoverMenu> createState() => _ChatBubbleHoverMenuState();
}

class _ChatBubbleHoverMenuState extends State<_ChatBubbleHoverMenu> {
  @override
  Widget build(BuildContext context) {
    final emojis = ["👍", "❤️", "😂", "😮", "😢", "🔥"];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.15),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...emojis.map(
            (e) => _HoverEmoji(emoji: e, onTap: () => widget.onReaction(e)),
          ),
          if (widget.onMoreReactions != null)
            _HoverIcon(
              icon: Icons.add_reaction_outlined,
              onTap: widget.onMoreReactions,
            ),
          Container(
            height: 20,
            width: 1,
            color: Theme.of(context).colorScheme.outlineVariant,
            margin: const EdgeInsets.symmetric(horizontal: 4),
          ),
          _HoverIcon(icon: Icons.reply, onTap: widget.actions['reply']),
          _HoverIcon(
            icon: Icons.more_horiz,
            onTap: () {
              final RenderBox button = context.findRenderObject() as RenderBox;
              final RenderBox overlay =
                  Overlay.of(context).context.findRenderObject() as RenderBox;

              final RelativeRect position = RelativeRect.fromRect(
                Rect.fromPoints(
                  button.localToGlobal(Offset.zero, ancestor: overlay),
                  button.localToGlobal(
                    button.size.bottomRight(Offset.zero),
                    ancestor: overlay,
                  ),
                ),
                Offset.zero & overlay.size,
              );

              // FIX: Notify parent that menu is open (prevents hide)
              widget.onMenuStateChanged?.call(true);

              showMenu(
                context: context,
                position: position,
                items: [
                  for (var i in widget.actions.keys)
                    PopupMenuItem(
                      value: i,
                      child: Text(
                        i.capitalizeFirst,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                ],
              ).then((value) {
                // FIX: Notify parent that menu is closed
                widget.onMenuStateChanged?.call(false);

                if (!mounted) return;
                if (value != null) {
                  widget.actions[value]!();
                }
              });
            },
          ),
        ],
      ),
    );
  }
}

/// Emoji picker pill shown above the reaction chip (Bitrix style).
class _EmojiPickerBar extends StatelessWidget {
  final ValueChanged<String> onSelected;
  final Alignment alignment;
  final VoidCallback? onMore;
  const _EmojiPickerBar({
    required this.onSelected,
    required this.alignment,
    this.onMore,
  });

  static const _emojis = ["👍", "❤️", "😂", "😮", "😢", "🔥"];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: 0.85 + 0.15 * t,
          alignment: alignment,
          child: child,
        ),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: theme.cardTheme.color ?? theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: theme.colorScheme.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: theme.colorScheme.shadow.withValues(alpha: 0.18),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in _emojis)
              _HoverEmoji(emoji: e, onTap: () => onSelected(e)),
            if (onMore != null)
              Tooltip(
                message: 'More emojis',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onMore,
                  child: Container(
                    width: 26,
                    height: 26,
                    margin: const EdgeInsets.only(left: 4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: theme.colorScheme.surfaceContainerHighest,
                    ),
                    child: Icon(
                      Icons.add,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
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

class _HoverEmoji extends StatefulWidget {
  final String emoji;
  final VoidCallback onTap;
  const _HoverEmoji({required this.emoji, required this.onTap});

  @override
  State<_HoverEmoji> createState() => _HoverEmojiState();
}

class _HoverEmojiState extends State<_HoverEmoji> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          // ignore: deprecated_member_use
          transform: Matrix4.identity()..scale(_hover ? 1.2 : 1.0),
          child: Text(
            widget.emoji,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ),
    );
  }
}

class _HoverIcon extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  const _HoverIcon({required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(
        icon,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      padding: const EdgeInsets.all(4),
      constraints: const BoxConstraints(),
      splashRadius: 16,
      onPressed: onTap,
    );
  }
}

class _ChatBubbleSenderAvatar extends StatelessWidget {
  final String senderId;
  final VoidCallback? onTap;
  const _ChatBubbleSenderAvatar({required this.senderId, this.onTap});

  static const double _size = 28;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    String name = '';
    String? image;
    try {
      final user = CacheService.getUserByUid(senderId);
      name = (user?.name ?? '').toString().trim();
      image = user?.profileImageUrl as String?;
    } catch (_) {}

    // Unknown sender -> neutral person icon; otherwise the name's first letter.
    final Widget fallback = name.isEmpty
        ? Icon(Icons.person, size: 16, color: scheme.outline)
        : Text(
            name[0].toUpperCase(),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: LetterColors.getColor(name[0]),
            ),
          );
    final Color bg = name.isEmpty
        ? scheme.surfaceContainerHighest
        : LetterColors.getColor(name[0]).withValues(alpha: 0.15);

    // Letter is always drawn underneath; the photo covers it only once it has
    // loaded. If the image fails (CORS, 404, network...) the letter stays.
    final avatar = SizedBox(
      width: _size,
      height: _size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
            alignment: Alignment.center,
            child: fallback,
          ),
          if (image != null && image.isNotEmpty)
            ClipOval(
              child: Image.network(
                image,
                width: _size,
                height: _size,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    const SizedBox.shrink(),
                frameBuilder: (context, child, frame, sync) {
                  if (frame == null) return const SizedBox.shrink();
                  return child;
                },
              ),
            ),
        ],
      ),
    );

    if (onTap == null) return avatar;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: avatar,
      ),
    );
  }
}