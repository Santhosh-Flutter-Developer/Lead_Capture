part of 'chat_messages.dart';

class ChatInputBar extends StatefulWidget {
  final ChatModel chat;
  final String? threadId;
  const ChatInputBar({super.key, required this.chat, this.threadId});

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  // Shows the tagged names (picked from the "@" list) in the primary colour
  // while typing, so a tag reads as "Name" without any "@".
  final _MentionTextController _controller = _MentionTextController();
  final List<PlatformFile> _pickedFiles = [];
  bool _showMentionList = false;
  List<MentionModel> _allUsers = [];
  List<MentionModel> _filteredUsers = [];
  bool get hasText => _controller.text.trim().isNotEmpty;
  final List<MentionModel> _mentions = [];
  // Tracks the text length from the previous change so we can tell whether
  // the user is typing (inserting) or deleting. The mention dropdown should
  // only ever open because the user typed "@" — never as a side effect of
  // backspacing/deleting text.
  int _previousTextLength = 0;
  String? _draftChatId;
  bool _isSending = false;
  bool _showEmojiPicker = false;
  Timer? _typingIdleTimer;
  String getExt(String path) {
    return path.split('?').first.split('#').first.split('.').last.toLowerCase();
  }

  String _getMimeType(String ext) {
    ext = ext.toLowerCase();
    // NOTE: previously referenced `imageExtensions`/`videoExtensions`/
    // `audioExtensions` without defining them anywhere in scope — every
    // other usage in this file declares its own local copy inside a
    // different method, so this was an undefined-identifier compile error.
    // 'm4a' is included so recorded voice notes (see AudioRecorder) are
    // correctly classified as audio.
    const imageExtensions = ["png", "jpg", "jpeg", "webp", "bmp", "gif", "tiff"];
    const videoExtensions = ['mp4', 'mov', 'avi', 'mkv', 'webm'];
    const audioExtensions = ['mp3', 'wav', 'aac', 'm4a'];
    if (imageExtensions.contains(ext)) return 'image/$ext';
    if (videoExtensions.contains(ext)) return 'video/$ext';
    if (audioExtensions.contains(ext)) return 'audio/$ext';

    switch (ext) {
      case 'pdf':
        return 'application/pdf';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'xls':
        return 'application/vnd.ms-excel';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'ppt':
        return 'application/vnd.ms-powerpoint';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      default:
        return 'application/octet-stream';
    }
  }

  Future<void> _pickFiles() async {
    await AttachRecovery.begin(widget.chat.uid ?? '', 'files');
    final files = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      // Any file type can be sent in chat (txt, php, zip, apk, ...). The
      // server accepts everything for chat; only the upload size limit (ApiConfig.maxUploadLabel) applies
      // (checked below by limitUploadSize).
      type: FileType.any,
      withData: kIsWeb,
    );
    await AttachRecovery.end();
    if (!mounted) return;

    if (files != null && files.files.isNotEmpty) {
      final allowed = limitUploadSize(context, files.files);
      if (allowed.isNotEmpty) {
        setState(() {
          _pickedFiles.addAll(allowed);
        });
      }
    }
    _focusAfterAttach();
  }

  void _removeFile(int index) {
    final removed = _pickedFiles[index];
    setState(() {
      _pickedFiles.removeAt(index);
    });
    AttachmentIntake.discard(removed); // temp copy made by paste / drop
    _focusAfterAttach();
  }

  /// Puts the caret in the message box (and opens the keyboard on phones)
  /// after attachments change, so a caption can be typed at once.
  ///
  /// The file picker / browser file dialog closes the text input, and its
  /// result can arrive before the app is active again. So wait for that, then
  /// do a real unfocus -> refocus a few times; a plain requestFocus() does
  /// nothing while Flutter still believes the field is focused.
  Future<void> _focusAfterAttach() async {
    if (!mounted) return;
    final run = ++_attachFocusRun;
    bool stale() => !mounted || run != _attachFocusRun;
    Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

    if (_showEmojiPicker) setState(() => _showEmojiPicker = false);

    for (var i = 0; i < 30; i++) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) break;
      await wait(100);
      if (stale()) return;
    }

    for (final ms in const [100, 350, 600]) {
      await wait(ms);
      if (stale()) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      // Phone: the keyboard is already up, nothing more to do.
      if (kIsMobile &&
          focusNode.hasFocus &&
          View.of(context).viewInsets.bottom > 0) {
        return;
      }
      final selection = _controller.selection;
      _focusGuardUntil = null; // don't let the guard undo our own unfocus
      focusNode.unfocus();
      await wait(60);
      if (stale()) return;
      FocusScope.of(context).requestFocus(focusNode);
      await wait(40);
      if (stale()) return;
      // Web / desktop may select the whole draft on refocus; keep the caret.
      _controller.selection = selection.isValid
          ? selection
          : TextSelection.collapsed(offset: _controller.text.length);
      try {
        await SystemChannels.textInput.invokeMethod('TextInput.show');
      } catch (_) {
        // Not fatal on platforms without a soft keyboard.
      }
      if (stale()) return;
    }
  }

  int _attachFocusRun = 0;

  // ── Camera (Android / iOS app and phone browsers only) ────────────────

  bool get _hasCamera =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Image icon on phones: camera photo, camera video or pick files.
  /// A camera shot is sent straight away.
  Future<void> _showAttachSheet() async {
    // Close the keyboard first, or it covers the sheet. Also cancel any
    // pending refocus that would bring it back while the sheet is open.
    _attachFocusRun++;
    _focusGuardUntil = null;
    focusNode.unfocus();
    try {
      await SystemChannels.textInput.invokeMethod('TextInput.hide');
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;

    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => Padding(
        // Stays above the keyboard if it is still closing.
        padding: EdgeInsets.only(bottom: MediaQuery.of(sheet).viewInsets.bottom),
        child: SafeArea(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take photo'),
              onTap: () => Navigator.pop(sheet, 'photo'),
            ),
            ListTile(
              leading: const Icon(Icons.videocam_outlined),
              title: const Text('Record video'),
              onTap: () => Navigator.pop(sheet, 'video'),
            ),
            ListTile(
              leading: const Icon(Icons.attach_file),
              title: const Text('Choose attachments'),
              onTap: () => Navigator.pop(sheet, 'files'),
            ),
          ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'files') {
      await _pickFiles();
      return;
    }
    final isVideo = choice == 'video';

    try {
      if (!_isEdit) await AttachRecovery.begin(widget.chat.uid ?? '', choice);
      final picker = ImagePicker();
      final XFile? shot = isVideo
          ? await picker.pickVideo(source: ImageSource.camera)
          : await picker.pickImage(source: ImageSource.camera, imageQuality: 85);
      await AttachRecovery.end();
      if (shot == null || !mounted) return; // cancelled

      final dot = shot.name.lastIndexOf('.');
      final ext = dot >= 0
          ? shot.name.substring(dot + 1).toLowerCase()
          : (isVideo ? 'mp4' : 'jpg');
      final file = PlatformFile(
        name:
            '${isVideo ? 'video' : 'photo'}_${DateTime.now().millisecondsSinceEpoch}.$ext',
        size: await shot.length(),
        path: kIsWeb ? null : shot.path,
        bytes: kIsWeb ? await shot.readAsBytes() : null,
      );
      if (!mounted) return;

      final allowed = limitUploadSize(context, [file]);
      if (allowed.isEmpty) return;
      setState(() => _pickedFiles.addAll(allowed));
      // While editing, only attach; the user saves the edit with Send.
      if (_isEdit) {
        _focusAfterAttach();
      } else {
        await _sendMessage();
      }
    } catch (e) {
      debugPrint('Camera error: $e');
      if (mounted) {
        FlushBar.show(
          context,
          'Could not open the camera. Please allow camera permission.',
          isSuccess: false,
        );
      }
    }
  }

  // ── Paste & drag-and-drop attachments ─────────────────────────────────
  // Everything that arrives from the clipboard (screenshots, copied images,
  // copied files) or from a drop becomes a PlatformFile in [_pickedFiles], so
  // the existing preview strip and upload code handle it unchanged.

  /// Updated in build(); false for read-only channels.
  bool _canPost = true;

  /// Asked by the drop zone before it accepts a drag.
  bool get canAcceptAttachments => mounted && _canPost;

  /// Called by the drop zone / paste handlers with what was read.
  void receiveImport(AttachmentImport result) {
    if (!mounted) return;
    if (result.files.isNotEmpty) {
      setState(() => _pickedFiles.addAll(result.files));
      _focusAfterAttach();
    }
    if (result.tooLarge > 0) {
      FlushBar.show(
        context,
        result.tooLarge == 1
            ? 'That file is too large to attach (max ${ApiConfig.maxUploadLabel}).'
            : '${result.tooLarge} files are too large to attach (max ${ApiConfig.maxUploadLabel}).',
        isSuccess: false,
      );
    }
    if (result.failed > 0) {
      FlushBar.show(
        context,
        result.failed == 1
            ? 'Could not attach that item. Folders are not supported.'
            : 'Could not attach ${result.failed} items. Folders are not supported.',
        isSuccess: false,
      );
    }
  }

  /// Desktop / mobile: look at the system clipboard. Plain text is left to
  /// the normal text paste; images and copied files become attachments.
  Future<void> _pasteAttachmentsFromClipboard({bool explicit = false}) async {
    try {
      final result = await AttachmentIntake.fromSystemClipboard();
      if (!mounted) return;
      if (result.isEmpty) {
        if (explicit) {
          FlushBar.show(
            context,
            'No image or file found on the clipboard.',
            isSuccess: false,
          );
        }
        return;
      }
      receiveImport(result);
    } catch (e) {
      debugPrint('Paste attachment error: $e');
      if (explicit && mounted) {
        FlushBar.show(
          context,
          'Could not read the clipboard.',
          isSuccess: false,
        );
      }
    }
  }

  /// Web: browser paste event (needs no permission prompt, works in Firefox).
  Future<void> _onWebPaste(ClipboardReadEvent event) async {
    // Only react when the message box is the focused element; otherwise leave
    // the browser's default paste alone (search boxes etc.).
    if (!focusNode.hasFocus || !_canPost) return;
    // Asking for the reader takes over the paste, so text is inserted by hand
    // when there is nothing to attach.
    final reader = await event.getClipboardReader();
    final result = await AttachmentIntake.fromClipboardReader(reader);
    if (!mounted) return;
    if (!result.isEmpty) {
      receiveImport(result);
      return;
    }
    if (reader.canProvide(Formats.plainText)) {
      final text = await reader.readValue(Formats.plainText);
      if (text != null && mounted) _insertTextAtCursor(text);
    }
  }

  void _insertTextAtCursor(String text) {
    final v = _controller.value;
    final sel = v.selection;
    final start = sel.isValid ? sel.start : v.text.length;
    final end = sel.isValid ? sel.end : v.text.length;
    _controller.value = v.copyWith(
      text: v.text.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
      composing: TextRange.empty,
    );
  }

  void _emitTyping(String chatId, bool isTyping) {
    _typingIdleTimer?.cancel();
    if (chatId.isEmpty) return;
    ChatService.sendTyping(chatId: chatId, isTyping: isTyping);
    if (isTyping) {
      _typingIdleTimer = Timer(const Duration(seconds: 4), () {
        ChatService.sendTyping(chatId: chatId, isTyping: false);
      });
    }
  }

  // ── Emoji picker ────────────────────────────────────────────────────────
  // Taps on the emoji button and on the picker itself belong to one tap
  // group, so clicking them never counts as "outside" on desktop / web.
  final Object _emojiTapGroup = Object();

  // Last soft-keyboard height, so the phone picker takes the keyboard's place
  // (WhatsApp style) instead of making the chat jump.
  double _keyboardHeight = 0;

  void _toggleEmojiPicker() {
    final open = !_showEmojiPicker;
    setState(() => _showEmojiPicker = open);
    if (kIsMobile) {
      if (open) {
        // Picker replaces the keyboard.
        SystemChannels.textInput.invokeMethod('TextInput.hide').catchError((_) {});
      } else {
        // Back to typing.
        if (!focusNode.hasFocus) focusNode.requestFocus();
        _ensureFocusAndKeyboard();
      }
    } else {
      // Desktop / web: keep the caret in the message box.
      focusNode.requestFocus();
    }
  }

  void _closeEmojiPicker() {
    if (!_showEmojiPicker) return;
    setState(() => _showEmojiPicker = false);
  }

  /// Desktop / web: a click outside the picker closes it. Clicks on the
  /// message box are not "outside" so typing and picking can be mixed.
  void _onEmojiTapOutside(PointerDownEvent event) {
    final box = _textFieldKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.attached) {
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.contains(event.position)) return;
    }
    _closeEmojiPicker();
  }

  void _afterEmojiChange(String chatId) {
    if (_draftChatId != null && !_isEdit) {
      ChatService.setDraft(_draftChatId!, _controller.text);
    }
    _emitTyping(chatId, _controller.text.trim().isNotEmpty);
    setState(() {});
  }

  void _onEmojiPicked(String chatId, String emoji) {
    _insertTextAtCursor(emoji);
    if (!kIsMobile) focusNode.requestFocus();
    _afterEmojiChange(chatId);
  }

  /// Backspace button of the picker: removes the selection, or the whole
  /// character before the caret (an emoji can be several code units).
  void _onEmojiBackspace(String chatId) {
    final v = _controller.value;
    final text = v.text;
    if (text.isEmpty) return;
    var start = v.selection.isValid ? v.selection.start : text.length;
    var end = v.selection.isValid ? v.selection.end : text.length;
    if (start == end) {
      if (start == 0) return;
      final before = text.substring(0, start).characters.skipLast(1).toString();
      start = before.length;
    }
    _controller.value = v.copyWith(
      text: text.replaceRange(start, end, ''),
      selection: TextSelection.collapsed(offset: start),
      composing: TextRange.empty,
    );
    _afterEmojiChange(chatId);
  }

  Widget _emojiPickerBar(String chatId) {
    final desktop = !kIsMobile;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final phoneHeight = (_keyboardHeight > 0 ? _keyboardHeight : 300.0)
        .clamp(260.0, 400.0)
        .toDouble();

    final panel = EmojiPickerPanel(
      height: desktop ? 340 : phoneHeight,
      floating: desktop,
      onEmojiSelected: (e) => _onEmojiPicked(chatId, e),
      onBackspace: () => _onEmojiBackspace(chatId),
    );

    return TapRegion(
      groupId: _emojiTapGroup,
      enabled: desktop,
      onTapOutside: _onEmojiTapOutside,
      child: desktop
          ? Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: (screenWidth - 24).clamp(280.0, 420.0).toDouble(),
                margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                child: panel,
              ),
            )
          : panel,
    );
  }

  /// Android keyboards (Gboard clipboard chip, stickers, GIFs) insert images
  /// straight into the text field.
  Future<void> _onKeyboardContent(KeyboardInsertedContent content) async {
    final data = content.data;
    if (data == null || data.isEmpty) return;
    final file = await AttachmentIntake.fromBytes(
      data,
      mimeType: content.mimeType,
    );
    if (file != null) receiveImport(AttachmentImport(files: [file]));
  }

  ClipboardEvents? _webClipboardEvents;

  MessageProvider? _messageProvider;
  bool _isReply = false;
  bool _isEdit = false;
  MessagesModel? _chat;

  // ── Voice message state ───────────────────────────────────────────────
  final VoiceRecorder _voice = VoiceRecorder();

  /// A touch press-and-hold recording is in progress.
  bool _voiceHeld = false;

  /// The finger has slid far enough left that releasing will cancel.
  bool _voiceWillCancel = false;
  double _voiceDragDx = 0;
  bool _voiceFinishing = false;
  int _voiceUploads = 0;

  static const double _cancelDistance = 110;
  static const double _lockDistance = 80;

  bool get _voiceActive =>
      _voice.state == VoiceRecorderState.recording ||
      _voice.state == VoiceRecorderState.paused ||
      _voiceHeld;
  // String? replyForName;
  // String? replyForAvatar;

  @override
  void initState() {
    super.initState();
    // A camera shot recovered after Android restarted the app: send it.
    final recovered = AttachRecovery.take(widget.chat.uid ?? '');
    if (recovered.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final allowed = limitUploadSize(context, recovered);
        if (allowed.isEmpty) return;
        setState(() => _pickedFiles.addAll(allowed));
        await _sendMessage();
      });
    }
    focusNode = FocusNode(
      onKeyEvent: (node, event) {
        // Ctrl/Cmd+V: if the clipboard holds an image or files, attach them.
        // Text paste still runs normally (we return `ignored` below). On web
        // this is done by the paste-event listener instead.
        if (!kIsWeb &&
            event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.keyV &&
            (HardwareKeyboard.instance.isControlPressed ||
                HardwareKeyboard.instance.isMetaPressed)) {
          _pasteAttachmentsFromClipboard();
        }
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape &&
            _showEmojiPicker) {
          _closeEmojiPicker();
          return KeyEventResult.handled;
        }
        // Phone keyboards: Return = new line. Messages go out only with the
        // send button (Enter-to-send is for desktop keyboards).
        if (!kIsTouchDevice &&
            (event is KeyDownEvent) &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
          if (!HardwareKeyboard.instance.isShiftPressed) {
            if (_showMentionList && _filteredUsers.isNotEmpty) {
              _selectMention(_filteredUsers.first, fromPointer: false);
            } else {
              _sendMessage();
            }
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
    );
    _loadUsers();
    _controller.tagNames = () => _mentions.map((m) => m.name).toList();
    _controller.addListener(_onTextChanged);
    focusNode.addListener(_onFocusChanged);

    // Web: browser paste events (null on every other platform).
    _webClipboardEvents = ClipboardEvents.instance;
    _webClipboardEvents?.registerPasteEventListener(_onWebPaste);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _messageProvider = Provider.of<MessageProvider>(context, listen: false);
      _messageProvider?.addListener(_onMessageProviderChange);
      final chatId = ChatData.of(context).uid;
      _draftChatId = chatId;
      if (!_isEdit) {
        final draft = ChatService.getDraft(chatId);
        if (draft.isNotEmpty && _controller.text.isEmpty) {
          _controller.value = TextEditingValue(
            text: draft,
            selection: TextSelection.collapsed(offset: draft.length),
          );
          _previousTextLength = draft.length;
          setState(() {});
        }
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final newChatId = ChatData.of(context).uid;
    if (_draftChatId != null && _draftChatId != newChatId) {
      if (!_isEdit) {
        ChatService.setDraft(_draftChatId!, _controller.text);
      }
      _draftChatId = newChatId;
      final draft = ChatService.getDraft(newChatId);
      _controller.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      );
      _previousTextLength = draft.length;
    }
  }

  Future<void> _loadUsers() async {
    // Mentions are available in both group chats and one-to-one chats, and
    // list every active employee/admin in the company — not just the
    // participants of the current chat — so anyone can be tagged.
    try {
      final employees = await EmployeeService.getAllEmployees(
        excludeCurrentUser: true,
      );
      final admins = await AdminService.getAllAdmins(
        excludeCurrentUser: true,
      );

      List<MentionModel> users = [
        ...employees.map(
          (user) => MentionModel(
            uid: user.uid ?? '',
            name: user.name,
            image: user.profileImageUrl,
          ),
        ),
        ...admins.map(
          (user) => MentionModel(
            uid: user.uid ?? '',
            name: user.name,
            image: user.profileImageUrl,
          ),
        ),
      ];

      users.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );

      if (!mounted) return;
      setState(() {
        _allUsers = users;
        debugPrint("Mention users: ${_allUsers.map((e) => e.name)}");
      });
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      debugPrint("Error loading mention users: $e");
    }
  }

  void _onMessageProviderChange() {
    if (!mounted) return;

    // A reply was just chosen (or switched to another message): the user
    // wants to type the answer next.
    final replyStarted =
        (_messageProvider?.isReply ?? false) &&
        (!_isReply || _chat?.uid != _messageProvider?.chat?.uid);

    setState(() {
      _isReply = _messageProvider?.isReply ?? false;
      _isEdit = _messageProvider?.isEdit ?? false;
      _chat = _messageProvider?.chat;
    });

    if (replyStarted) _focusAfterReply();

    if (_isEdit && _chat != null) {
      // Wait until the widget is ready before updating controller
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Keep the message's existing tags highlighted while editing.
        _mentions
          ..clear()
          ..addAll(_chat?.mentions ?? const <MentionModel>[]);
        _controller.value = TextEditingValue(
          text: _chat?.message ?? '',
          selection: TextSelection.collapsed(
            offset: _chat?.message.length ?? 0,
          ),
        );
      });
    }
  }

  /// Re-focuses the message field, forces its text caret to actually be
  /// visible/blinking again, and explicitly asks the platform to show the
  /// soft keyboard.
  ///
  /// Two separate platform quirks show up after we programmatically insert
  /// a mention (or a mention dropdown closes):
  /// - On Android, tapping something outside the field can close the
  ///   on-screen keyboard even though the field still logically holds
  ///   focus (`focusNode.hasFocus` stays true) — a plain `requestFocus()`
  ///   is a no-op in that case since focus never actually left.
  /// - On web/desktop, changing `controller.text`/`selection` while the
  ///   field already has focus doesn't always restart the caret's blink
  ///   animation, so the cursor can end up invisible until the user clicks
  ///   back into the field.
  ///
  /// Forcing a real unfocus -> refocus transition (instead of a no-op
  /// `requestFocus()` on an already-focused node) fixes both: it makes
  /// Flutter genuinely restart the caret blink, and re-triggers the
  /// platform text-input connection so the keyboard reliably reappears.
  void _ensureFocusAndKeyboard() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // The field is no longer re-created when the list toggles, so it keeps
      // focus; only re-request it if it genuinely lost it.
      if (!focusNode.hasFocus) {
        FocusScope.of(context).requestFocus(focusNode);
      }
      try {
        await SystemChannels.textInput.invokeMethod('TextInput.show');
      } catch (_) {
        // Ignore — not fatal if the platform doesn't support this.
      }
    });
  }

  // ── "@All members" (group chats only) ──────────────────────────────────
  static final MentionModel _allMembersOption = MentionModel(
    uid: MentionModel.allUid,
    name: MentionModel.allName,
  );

  bool get _canMentionAll => widget.chat.isGroupChat;

  /// "@", "@al", "@all m", "@every", "@mem" ... keep the option visible.
  bool _matchesAll(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return 'all members'.startsWith(q) ||
        'everyone'.startsWith(q) ||
        'members'.startsWith(q);
  }

  void _onTextChanged() {
    // Mentions are available in both group chats and one-to-one chats.
    final text = _controller.text;
    final cursorPos = _controller.selection.baseOffset;

    final isDeleting = text.length < _previousTextLength;
    _previousTextLength = text.length;

    if (cursorPos < 0) return;

    final subText = text.substring(0, cursorPos);
    final match = _activeTagRegex.firstMatch(subText);

    _mentions.removeWhere((m) => !text.contains(m.name));

    // Never open the dropdown as a result of deleting/backspacing text —
    // only when the user actively types "@". If they're deleting, simply
    // make sure any open dropdown is closed and stop there.
    if (isDeleting) {
      if (_showMentionList) {
        setState(() {
          _showMentionList = false;
        });
        _ensureFocusAndKeyboard();
      }
      return;
    }

    if (match != null) {
      // The tag text typed after "@". It may contain spaces so full names
      // such as "Rock Lee" keep working; a space right AFTER "@" is not a
      // tag (the regex already refuses that).
      final query = (match.group(1) ?? '').toLowerCase();
      final filtered = _allUsers
          .where((user) => user.name.toLowerCase().contains(query))
          .toList()
        ..sort((a, b) {
          // Names that START with what was typed come first.
          final aStarts = a.name.toLowerCase().startsWith(query) ? 0 : 1;
          final bStarts = b.name.toLowerCase().startsWith(query) ? 0 : 1;
          return aStarts.compareTo(bStarts);
        });

      // Group chats: "All members" is always the first suggestion.
      if (_canMentionAll && _matchesAll(query)) {
        filtered.insert(0, _allMembersOption);
      }

      // A multi-word query that matches nobody is just normal text
      // ("@kakashi said hi"), so close the list instead of "No users found".
      if (filtered.isEmpty && query.contains(' ')) {
        final wasShowing = _showMentionList;
        setState(() => _showMentionList = false);
        if (wasShowing) _ensureFocusAndKeyboard();
        return;
      }

      setState(() {
        _showMentionList = true;
        _filteredUsers = filtered;
      });
    } else {
      final wasShowingMentionList = _showMentionList;

      setState(() {
        _showMentionList = false;
      });

      // Only nudge focus/keyboard back when the dropdown was actually open
      // and just closed (e.g. backspacing an "@name" tag away) — not on
      // every ordinary keystroke, which would otherwise trigger this on
      // every character typed outside a mention.
      if (wasShowingMentionList) {
        _ensureFocusAndKeyboard();
      }
    }
  }

  void _selectMention(MentionModel user, {bool fromPointer = true}) {
    final text = _controller.text;
    final cursorPos = _controller.selection.baseOffset;
    if (cursorPos < 0 || cursorPos > text.length) return;
    final subText = text.substring(0, cursorPos);

    final match = _activeTagRegex.firstMatch(subText);

    if (match != null) {
      // Position of the typed "@" (it is replaced by the name).
      final mentionStart = match.start + match.group(0)!.indexOf('@');

      // The tag is inserted as the NAME ONLY — no "@" stays in the field.
      final mentionText = '${user.name} ';
      final end = mentionStart + mentionText.length;

      final newText = text.replaceRange(mentionStart, cursorPos, mentionText);

      // Register the tag BEFORE the text changes so the listener (which drops
      // tags whose name is no longer in the text) keeps it.
      _mentions.removeWhere((m) => m.uid == user.uid);
      _mentions.add(
        MentionModel(
          uid: user.uid,
          name: user.name,
          start: mentionStart,
          end: end - 1,
        ),
      );

      // Keep the guard on first: picking from the list must never leave the
      // field unfocused.
      _holdFocusFor(const Duration(milliseconds: 1200));

      // One atomic update (text + caret) => the listener runs once.
      _controller.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: end),
      );

      setState(() {
        _showMentionList = false;
      });

      _refocusAfterTag();
    }
  }

  // ── Keeping the caret in the message field ──────────────────────────
  // The whole app sits inside a SelectionArea. Clicking / tapping the
  // mention list makes that area take keyboard focus, so the message field
  // lost its caret and needed another click. While the guard below is
  // active, any loss of focus gives it straight back to the field.
  DateTime? _focusGuardUntil;

  void _holdFocusFor(Duration d) {
    _focusGuardUntil = DateTime.now().add(d);
  }

  void _onFocusChanged() {
    final until = _focusGuardUntil;
    if (until == null || !mounted || focusNode.hasFocus) return;
    if (DateTime.now().isAfter(until)) {
      _focusGuardUntil = null;
      return;
    }
    // Not inside the focus notification itself.
    Future<void>.microtask(_giveFocusBack);
  }

  /// Puts the caret in the message box after "Reply" was picked.
  ///
  /// The message's context menu / hover bar is still closing and the
  /// SelectionArea can take focus right after the click, so the request is
  /// repeated a few times; it never steals focus once the box has it.
  void _focusAfterReply() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _giveFocusBack());
    for (final ms in const [120, 300, 600]) {
      Future<void>.delayed(Duration(milliseconds: ms), () {
        if (!mounted || !_isReply) return;
        _giveFocusBack();
      });
    }
  }

  void _giveFocusBack() {
    if (!mounted || focusNode.hasFocus) return;
    FocusScope.of(context).requestFocus(focusNode);
    try {
      SystemChannels.textInput.invokeMethod('TextInput.show');
    } catch (_) {
      // Not fatal on platforms without a soft keyboard.
    }
  }

  /// Every click / tap that ends on the message field: make sure ONE click
  /// always puts the caret back.
  void _onComposerPointerUp() {
    if (kIsMobile && _showEmojiPicker) {
      setState(() => _showEmojiPicker = false);
      _ensureFocusAndKeyboard();
    }
    Future<void>.delayed(const Duration(milliseconds: 30), () {
      if (!mounted || focusNode.hasFocus) return;
      FocusScope.of(context).requestFocus(focusNode);
    });
  }

  /// Puts the caret back at the end of the inserted tag after a name was
  /// picked from the list (mouse, finger or Enter).
  void _refocusAfterTag() {
    _giveFocusBack();
    // The click on the list can close the browser / OS text input while
    // Flutter still believes the field is focused (so a plain requestFocus()
    // does nothing). A REAL unfocus -> refocus re-attaches the text input and
    // brings the caret back. It runs after the click has finished.
    Future<void>.delayed(const Duration(milliseconds: 80), () async {
      if (!mounted) return;
      final guard = _focusGuardUntil;
      _focusGuardUntil = null; // don't let the guard undo our own unfocus
      focusNode.unfocus();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;
      _focusGuardUntil = guard;
      _giveFocusBack();
    });
    // The SelectionArea may also grab focus a moment later: check again.
    for (final ms in const [300, 550, 850]) {
      Future<void>.delayed(Duration(milliseconds: ms), _giveFocusBack);
    }
  }

  Future<List<FileModel>> _uploadFiles(List<PlatformFile> files) async {
    List<FileModel> uploadedFiles = [];

    for (final pf in files) {
      final fileName = pf.name;
      final ext = fileName.split('.').last.toLowerCase();
      final size = pf.size;

      final String url;
      if (kIsWeb) {
        url = await StorageService.uploadBytes(
          bytes: pf.bytes!,
          fileName: fileName,
          folder: StorageFolder.chats,
        );
      } else {
        url = await StorageService.uploadFile(
          file: File(pf.path!),
          folder: StorageFolder.chats,
        );
      }

      uploadedFiles.add(
        FileModel(
          url: url,
          name: fileName,
          size: (size / 1024).round(),
          extension: ext,
          mimeType: _getMimeType(ext),
          createdAt: ServerClock.now(),
        ),
      );
    }
    return uploadedFiles;
  }

  @override
  void dispose() {
    _typingIdleTimer?.cancel();
    if (_draftChatId != null && _draftChatId!.isNotEmpty) {
      ChatService.sendTyping(chatId: _draftChatId!, isTyping: false);
    }
    if (_draftChatId != null && !_isEdit) {
      ChatService.setDraft(_draftChatId!, _controller.text);
    }
    _messageProvider?.removeListener(_onMessageProviderChange);
    _webClipboardEvents?.unregisterPasteEventListener(_onWebPaste);
    // Temp copies made by paste / drop that were never sent.
    for (final f in _pickedFiles) {
      AttachmentIntake.discard(f);
    }
    _voice.dispose();
    _controller.dispose();
    focusNode.removeListener(_onFocusChanged);
    focusNode.dispose();
    super.dispose();
  }

  // ───────────────────────────────────────────────────────────────────
  // Voice messages (WhatsApp style)
  //
  //  • Touch devices: press & hold the mic, release to send, slide left to
  //    cancel, slide up to lock hands-free. A quick tap also starts a
  //    locked recording.
  //  • Desktop / web (mouse): click the mic to start, click send to send,
  //    trash to cancel, pause to pause.
  // ───────────────────────────────────────────────────────────────────

  Future<void> _beginVoice({required bool held}) async {
    if (_voice.isActive || _voiceFinishing) return;
    setState(() {
      _voiceHeld = held;
      _voiceWillCancel = false;
      _voiceDragDx = 0;
    });
    if (_isTouchPlatform()) HapticFeedback.mediumImpact();

    final ok = await _voice.start();
    if (!ok && mounted) {
      setState(() => _voiceHeld = false);
      FlushBar.show(
        context,
        _voice.lastError ?? 'Could not start recording',
        isSuccess: false,
      );
    }
  }

  void _onVoiceMove(LongPressMoveUpdateDetails d) {
    if (!_voiceHeld) return;
    final dx = d.offsetFromOrigin.dx;
    final dy = d.offsetFromOrigin.dy;

    if (dy < -_lockDistance) {
      // Slid up: keep recording hands-free.
      HapticFeedback.selectionClick();
      setState(() {
        _voiceHeld = false;
        _voiceWillCancel = false;
        _voiceDragDx = 0;
      });
      return;
    }

    final willCancel = dx < -_cancelDistance;
    if (willCancel != _voiceWillCancel) HapticFeedback.selectionClick();
    setState(() {
      _voiceDragDx = dx.clamp(-_cancelDistance * 1.4, 0.0);
      _voiceWillCancel = willCancel;
    });
  }

  void _onVoiceHoldEnd() {
    if (!_voiceHeld) return; // locked: the user finishes with the buttons
    _finishVoice(send: !_voiceWillCancel);
  }

  Future<void> _finishVoice({required bool send}) async {
    if (_voiceFinishing) return;
    _voiceFinishing = true;
    final elapsed = _voice.elapsed;
    if (mounted) {
      setState(() {
        _voiceHeld = false;
        _voiceWillCancel = false;
        _voiceDragDx = 0;
      });
    }

    try {
      if (!send) {
        await _voice.cancel();
        return;
      }
      final recording = await _voice.stop();
      if (recording == null) {
        if (mounted && elapsed < VoiceRecorder.minDuration) {
          FlushBar.show(
            context,
            'Hold the mic and speak, then release to send',
            isSuccess: false,
          );
        }
        return;
      }
      // Don't block the composer while uploading.
      unawaited(_sendVoiceMessage(recording));
    } finally {
      _voiceFinishing = false;
    }
  }

  Future<void> _sendVoiceMessage(VoiceRecording recording) async {
    if (!mounted) return;
    final uid = ChatData.of(context).uid;
    final replyId = _isReply ? _chat?.uid : null;
    final threadId = widget.threadId;

    // Voice message consumes the pending reply, like a normal message.
    _messageProvider?.clearMessage();

    setState(() => _voiceUploads++);
    try {
      final Uint8List bytes;
      if (kIsWeb) {
        // `blob:` URLs only work inside this browser tab, so read the bytes
        // now and upload them like any other picked file.
        final response = await http.get(Uri.parse(recording.path));
        if (response.statusCode != 200) {
          throw Exception(
            'Failed to read recorded audio (status ${response.statusCode})',
          );
        }
        bytes = response.bodyBytes;
      } else {
        bytes = await File(recording.path).readAsBytes();
      }

      final ext = recording.extension;
      final fileName = 'voice_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final url = await StorageService.uploadBytes(
        bytes: bytes,
        fileName: fileName,
        folder: StorageFolder.chats,
      );

      final file = FileModel(
        url: url,
        name: fileName,
        size: (bytes.length / 1024).round(),
        extension: ext,
        mimeType: _getMimeType(ext),
        createdAt: ServerClock.now(),
        isVoice: true,
        durationMs: recording.duration.inMilliseconds,
        waveform: recording.waveform,
      );

      await ChatService.sendChatMessage(
        chatId: uid,
        message: '',
        attachments: [file],
        replyFor: replyId,
        mentions: const [],
        threadId: threadId,
      );
      ChatService.sendNotification(
        chatId: uid,
        message: '🎤 Voice message',
        isChat: true,
      );

      if (!kIsWeb) {
        try {
          await File(recording.path).delete();
        } catch (_) {}
      }
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (mounted) {
        FlushBar.show(
          context,
          'Failed to send voice message. Please try again.',
          isSuccess: false,
        );
      }
    } finally {
      if (mounted) setState(() => _voiceUploads--);
    }
  }

  late final FocusNode focusNode;

  // Keeps the TextField's State alive when the mention list is inserted above
  // it in the Column. Without a key Flutter re-creates the TextField every time
  // the list opens/closes, which drops the IME connection (typing after "@"
  // did nothing until the user clicked the box again).
  final GlobalKey _textFieldKey = GlobalKey(debugLabel: 'chat_input_field');

  @override
  Widget build(BuildContext context) {
    final chatData = ChatData.of(context);
    final currentUser = chatData.currentUser;
    final canPost = widget.chat.canPostMessage(currentUser);
    _canPost = canPost;

    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    if (keyboardInset > 150) _keyboardHeight = keyboardInset;

    if (!canPost) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          border: Border(
            top: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
              width: 1.0,
            ),
          ),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.announcement_outlined,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Text(
              "Only administrators can post in this channel.",
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    }

    // Phones: the system Back button first closes the emoji panel.
    return PopScope(
      canPop: !(kIsMobile && _showEmojiPicker),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeEmojiPicker();
      },
      child: Column(
      children: [
          if (_isReply) _replyMessage(_chat, context, _messageProvider),
          if (_isEdit) _editMessage(_chat, context, _messageProvider),
          if (_voiceUploads > 0)
            LinearProgressIndicator(
              minHeight: 2,
              backgroundColor: Colors.transparent,
              color: Theme.of(context).colorScheme.primary,
            ),
          if (_pickedFiles.isNotEmpty) _pickedFilesView(),
          if (_showEmojiPicker && !_voiceActive)
            _emojiPickerBar(chatData.uid),
          ListenableBuilder(
            listenable: _voice,
            builder: (context, _) {
              // Auto-stop at the maximum length.
              if (_voice.reachedMax && !_voiceFinishing) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _finishVoice(send: true);
                });
              }
              return Row(
            children: [
              if (!_voiceActive)
              IconButton(
                icon: Icon(
                  Icons.add_circle_outline,
                  color: Theme.of(context).colorScheme.primary,
                ),
                onPressed: () async {
                  // var result = await Sheet.showSheet(context,
                  //     widget: const PickOption(uploadDoc: true), size: 0.3);
                  // if (result != null) {
                  //   if (result == 1) {
                  //     var image = await PickImage.captureImage();
                  //     if (image != null) {
                  //       _pickedFiles.add(image);
                  //       setState(() {});
                  //     }
                  //   } else if (result == 2) {
                  //     var images = await PickImage.pickMultipleImages();
                  //     if (images.isNotEmpty) {
                  //       _pickedFiles.addAll(images);
                  //       setState(() {});
                  //     }
                  //   } else {
                  await AttachRecovery.begin(widget.chat.uid ?? '', 'files');
                  if (!mounted) return;
                  var files = await FilePick.pickFiles(context);
                  await AttachRecovery.end();
                  if (!mounted) return;
                  if (files != null) {
                    if (files.isNotEmpty) {
                      _pickedFiles.addAll(files);
                      setState(() {});
                    }
                  }
                  _focusAfterAttach();
                  //   }
                  // }
                },
              ),
              if (!_voiceActive)
                TapRegion(
                  groupId: _emojiTapGroup,
                  child: IconButton(
                    tooltip: _showEmojiPicker
                        ? (kIsMobile ? 'Keyboard' : 'Close emoji')
                        : 'Emoji',
                    icon: Icon(
                      _showEmojiPicker && kIsMobile
                          ? Icons.keyboard_alt_outlined
                          : Icons.emoji_emotions_outlined,
                      color: _showEmojiPicker
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    onPressed: _toggleEmojiPicker,
                  ),
                ),
              Expanded(
                child: _voiceActive
                    ? _voiceBar(context)
                    : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_showMentionList)
                      KeyedSubtree(
                        key: const ValueKey('mention_list'),
                        // Taps on the list count as taps inside the message
                        // field, and the list itself can never take focus.
                        child: TextFieldTapRegion(
                          child: ExcludeFocus(child: _mentionList()),
                        ),
                      ),
                    Container(
                      key: _textFieldKey,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      margin: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).inputDecorationTheme.fillColor,
                        borderRadius: BorderRadius.circular(25),
                        boxShadow: [
                          BoxShadow(
                            color: Theme.of(
                              context,
                            ).colorScheme.shadow.withValues(alpha: 0.05),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                        border: Border.all(
                          color: Theme.of(
                            context,
                          ).colorScheme.outline.withValues(alpha: 0.5),
                          width: 1.2,
                        ),
                      ),
                      child: Listener(
                        behavior: HitTestBehavior.translucent,
                        onPointerUp: (_) => _onComposerPointerUp(),
                        child: TextField(
                        controller: _controller,
                        focusNode: focusNode,
                        keyboardType: TextInputType.multiline,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.newline,
                        
                        minLines: 1,
                        maxLines: 5,
                        // Android keyboards inserting an image.
                        contentInsertionConfiguration:
                            ContentInsertionConfiguration(
                              onContentInserted: _onKeyboardContent,
                            ),
                        // Long-press / right-click menu gets an extra
                        // "Paste image / file" entry (the standard Paste only
                        // handles text).
                        contextMenuBuilder: (context, editableTextState) {
                          // Web: let the browser show its normal right-click
                          // menu instead of Flutter's toolbar.
                          if (kIsWeb) return const SizedBox.shrink();
                          final items = [
                            ...editableTextState.contextMenuButtonItems,
                            if (!kIsWeb)
                              ContextMenuButtonItem(
                                label: 'Paste image / file',
                                onPressed: () {
                                  editableTextState.hideToolbar();
                                  _pasteAttachmentsFromClipboard(explicit: true);
                                },
                              ),
                          ];
                          return AdaptiveTextSelectionToolbar.buttonItems(
                            anchors: editableTextState.contextMenuAnchors,
                            buttonItems: items,
                          );
                        },
                        onChanged: (value) async {
                          if (_draftChatId != null && !_isEdit) {
                            ChatService.setDraft(_draftChatId!, value);
                          }
                          _emitTyping(
                            ChatData.of(context).uid,
                            value.trim().isNotEmpty,
                          );
                          setState(() {});
                        },
                        onEditingComplete: () async {
                          _emitTyping(ChatData.of(context).uid, false);
                        },
                        onTapOutside: (event) async {
                          _emitTyping(ChatData.of(context).uid, false);
                        },
                        decoration: InputDecoration(
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                          hintText: "Send a message...",
                          border: InputBorder.none,
                          filled: true,
                          fillColor: AppColors.transparent,
                          suffixIcon: _hasCamera || (!hasText && _pickedFiles.isEmpty)
                              ? IconButton(
                                  icon: Icon(
                                    Icons.attach_file,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                                  // Phones get the sheet, desktop web the
                                  // file dialog.
                                  onPressed: _hasCamera
                                      ? _showAttachSheet
                                      : _pickFiles,
                                )
                              : null,
                        ),
                      ),
                      ),
                    ),
                  ],
                ),
              ),
              _trailingAction(context),
            ],
          );
            },
          ),
        ],
      ),
    );
  }

  /// "@" at the start / after whitespace, NOT followed by a space, then the
  /// text typed so far (spaces allowed, so "@Rock Le" still matches).
  static final RegExp _activeTagRegex = RegExp(r'(?:^|\s)@([^\s@][^@\n]*)?$');

  static final RegExp _wordChar = RegExp(r'[\p{L}\p{N}_]', unicode: true);

  /// Turns what the user typed into the message that is really sent:
  ///  * every "@Name" that matches a user (full name, any case, spaces
  ///    allowed) becomes a tag; the "@" is removed from the text;
  ///  * "@" followed by a space, e-mail like text, or an unknown name stays
  ///    as normal text.
  /// The returned mentions hold offsets into the returned text.
  _TaggedMessage _buildTaggedMessage(String raw) {
    final users = [
      ..._allUsers,
      if (_canMentionAll) _allMembersOption,
    ].where((u) => u.name.trim().isNotEmpty).toList()
      ..sort((a, b) => b.name.trim().length.compareTo(a.name.trim().length));

    final out = StringBuffer();
    final mentions = <MentionModel>[];
    var i = 0;
    while (i < raw.length) {
      final ch = raw[i];
      final startsTag =
          ch == '@' &&
          (i == 0 || raw[i - 1].trim().isEmpty) &&
          i + 1 < raw.length &&
          raw[i + 1].trim().isNotEmpty;

      if (startsTag) {
        MentionModel? hit;
        for (final u in users) {
          final name = u.name.trim();
          final end = i + 1 + name.length;
          if (end > raw.length) continue;
          if (raw.substring(i + 1, end).toLowerCase() != name.toLowerCase()) {
            continue;
          }
          // The name must end here (not in the middle of another word).
          if (end < raw.length && _wordChar.hasMatch(raw[end])) continue;
          // Same name used by two people: prefer the one picked from the list.
          final picked = _mentions.where((m) => m.name.trim() == name);
          hit = MentionModel(
            uid: picked.isNotEmpty ? picked.first.uid : u.uid,
            name: name,
            image: u.image,
          );
          break;
        }

        if (hit != null) {
          final start = out.length;
          out.write(hit.name);
          mentions.add(
            MentionModel(
              uid: hit.uid,
              name: hit.name,
              start: start,
              end: out.length,
            ),
          );
          i += 1 + hit.name.length;
          continue;
        }
      }

      out.write(ch);
      i++;
    }

    // Tags picked from the list are in the text as plain "Name" (no "@"):
    // find them by name, whole words only.
    final built = out.toString();
    final lower = built.toLowerCase();
    for (final picked in _mentions) {
      final name = picked.name.trim();
      if (name.isEmpty) continue;
      if (mentions.any((m) => m.uid == picked.uid)) continue;
      final needle = name.toLowerCase();
      var from = 0;
      while (true) {
        final at = lower.indexOf(needle, from);
        if (at == -1) break;
        final end = at + needle.length;
        final okBefore = at == 0 || !_wordChar.hasMatch(built[at - 1]);
        final okAfter = end >= built.length || !_wordChar.hasMatch(built[end]);
        final overlaps = mentions.any(
          (m) => at < (m.end ?? 0) && end > (m.start ?? 0),
        );
        if (okBefore && okAfter && !overlaps) {
          mentions.add(
            MentionModel(uid: picked.uid, name: name, start: at, end: end),
          );
          break;
        }
        from = at + 1;
      }
    }
    mentions.sort((a, b) => (a.start ?? 0).compareTo(b.start ?? 0));

    return _TaggedMessage(built, mentions);
  }

  Future<void> _sendMessage() async {
    if (!mounted || _isSending) return;

    final chatData = ChatData.of(context);
    final uid = chatData.uid;

    final rawMessage = _controller.text.trim();

    if (_pickedFiles.isEmpty && rawMessage.isEmpty) return;

    // "@Name" -> "Name" + a saved tag (the "@" must not show after sending).
    final tagged = _buildTaggedMessage(rawMessage);
    final message = tagged.text;

    _isSending = true;
    try {
      // Store local copies BEFORE clearing UI
      final pickedFiles = List<PlatformFile>.from(_pickedFiles);

      // Tags found in the typed text (group chats and one-to-one chats).
      final updatedMentions = <MentionModel>[...tagged.mentions];
      // Editing: keep tags the message already had while their name is
      // still in the text (the edit box shows names without "@").
      if (_isEdit) {
        for (final old in _chat?.mentions ?? const <MentionModel>[]) {
          if (updatedMentions.any((m) => m.uid == old.uid)) continue;
          final at = message.indexOf(old.name);
          if (at == -1) continue;
          updatedMentions.add(
            MentionModel(
              uid: old.uid,
              name: old.name,
              start: at,
              end: at + old.name.length,
            ),
          );
        }
      }

      final replyId = _isReply ? _chat?.uid : null;

      // Capture edit state BEFORE clearing the provider. clearMessage() notifies
      // listeners, which resets _isEdit/_chat to false/null; reading them after
      // that made an edit get sent as a brand new message.
      final isEditing = _isEdit;
      final editingMessageId = _chat?.uid ?? '';

      // 🚀 INSTANT UI CLEAR + clear saved draft
      _emitTyping(uid, false);
      _showEmojiPicker = false;
      ChatService.clearDraft(uid);
      _controller.clear();
      _pickedFiles.clear();
      _mentions.clear();

      _messageProvider?.clearMessage();

      if (mounted) {
        setState(() {});
      }

      if (!(isEditing && editingMessageId.isNotEmpty)) {
        // New message: show it in the chat immediately (local previews + upload
        // progress). Uploading and saving continue in the background, and the
        // store also cleans up paste / drop temp copies when it is done.
        PendingMessageStore.instance.send(
          chatId: uid,
          message: message,
          files: pickedFiles,
          participants: widget.chat.participants,
          threadId: widget.threadId,
          replyFor: replyId,
          mentions: updatedMentions,
        );
        return;
      }

      // Editing an existing message keeps the original (awaited) flow.
      try {
        List<FileModel> attachments = [];
        if (pickedFiles.isNotEmpty) {
          attachments = await _uploadFiles(pickedFiles);
        }

        // uid = the message being edited, chatId = the chat it belongs to.
        await ChatService.editChatMessage(
          uid: editingMessageId,
          chatId: uid,
          message: message,
          attachments: attachments,
          mentions: updatedMentions,
        );
        // Edited existing message: no new-message notification.
      } catch (e) {
        debugPrint("Edit message error: $e");
        if (mounted) {
          FlushBar.show(context, e.toString(), isSuccess: false);
        }
      } finally {
        // Temp copies made by paste / drop are no longer needed.
        for (final f in pickedFiles) {
          AttachmentIntake.discard(f);
        }
      }
    } finally {
      _isSending = false;
    }
  }

  final imageExtensions = ["png", "jpg", "jpeg", "webp", "bmp", "gif", "tiff"];
  final videoExtensions = ['mp4', 'mov', 'avi', 'mkv', 'webm'];
  final audioExtensions = ['mp3', 'wav', 'aac'];
  final docExtensions = ['pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx'];

  /// Attachments waiting to be sent. Wraps onto new rows (no horizontal
  /// scrolling); only scrolls vertically once there are a lot of files.
  Widget _pickedFilesView() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 176),
        child: SingleChildScrollView(
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(_pickedFiles.length, (index) {
                final pf = _pickedFiles[index];
                final ext = pf.name.split('.').last.toLowerCase();
                return SizedBox(
                  width: 76,
                  height: 76,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildFilePreview(pf, ext),
                      Positioned(
                        top: 3,
                        right: 3,
                        child: GestureDetector(
                          onTap: () => _removeFile(index),
                          child: CircleAvatar(
                            radius: 10,
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.shadow.withValues(alpha: 0.6),
                            child: Icon(
                              Icons.close,
                              size: 13,
                              color: Theme.of(context).colorScheme.onInverseSurface,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilePreview(PlatformFile pf, String ext) {
    if (_kImageExt.contains(ext)) {
      // NOTE: PlatformFile.path throws on web, so check kIsWeb first.
      ImageProvider? provider;
      if (!kIsWeb && pf.path != null) {
        provider = FileImage(File(pf.path!));
      } else if (pf.bytes != null) {
        provider = MemoryImage(pf.bytes!);
      }
      if (provider != null) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image(
            image: ResizeImage(provider, width: 240),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                _iconPreview(Colors.black45, Icons.image_outlined, ext, pf.name),
          ),
        );
      }
    }

    if (_kVideoExt.contains(ext)) {
      return _iconPreview(Colors.black87, Icons.videocam, ext, pf.name);
    }
    if (_kAudioExt.contains(ext)) {
      return _iconPreview(Colors.teal, Icons.audiotrack, ext, pf.name);
    }
    if (ext == "pdf") {
      return _iconPreview(Colors.red.shade400, Icons.picture_as_pdf, ext, pf.name);
    }
    if (["doc", "docx"].contains(ext)) {
      return _iconPreview(Colors.blue, Icons.description, ext, pf.name);
    }
    if (["xls", "xlsx"].contains(ext)) {
      return _iconPreview(Colors.green, Icons.table_chart, ext, pf.name);
    }
    if (["ppt", "pptx"].contains(ext)) {
      return _iconPreview(Colors.deepOrange, Icons.slideshow, ext, pf.name);
    }
    if (["zip", "rar", "7z"].contains(ext)) {
      return _iconPreview(Colors.grey, Icons.archive, ext, pf.name);
    }
    if (["txt", "csv", "json"].contains(ext)) {
      return _iconPreview(Colors.brown, Icons.notes, ext, pf.name);
    }
    return _iconPreview(Colors.black45, Icons.insert_drive_file, ext, pf.name);
  }

  Widget _iconPreview(Color color, IconData icon, String ext, String name) {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: color,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: Colors.white, size: 26),
          const SizedBox(height: 2),
          Text(
            ext.toUpperCase(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 9),
          ),
        ],
      ),
    );
  }

  Padding _replyMessage(
    MessagesModel? chat,
    BuildContext context,
    MessageProvider? messageProvider,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: SizedBox(
        height: 70,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(10),
              topRight: Radius.circular(10),
            ),
            boxShadow: [
              BoxShadow(
                color: Theme.of(
                  context,
                ).colorScheme.shadow.withValues(alpha: 0.1),
                offset: const Offset(0, -3),
                blurRadius: 6,
                spreadRadius: -1,
              ),
            ],
            color: Theme.of(context).cardTheme.color,
          ),
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 6,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          // Avatar
                          ((CacheService.getUserByUid(
                                        chat?.senderId ?? '',
                                      )?.profileImageUrl) !=
                                      null &&
                                  (CacheService.getUserByUid(
                                    chat?.senderId ?? '',
                                  )?.profileImageUrl)!.isNotEmpty)
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(100),
                                  child: CachedNetworkImage(
                                    imageUrl: (CacheService.getUserByUid(
                                      chat?.senderId ?? '',
                                    )?.profileImageUrl)!,
                                    placeholder: (context, url) =>
                                        Shimmer.fromColors(
                                          baseColor: AppColors.grey300,
                                          highlightColor: AppColors.grey100,
                                          child: Container(
                                            color: Theme.of(
                                              context,
                                            ).cardTheme.color,
                                          ),
                                        ),
                                    errorWidget: (context, url, error) =>
                                        const Icon(Icons.error),
                                    height: 20,
                                    width: 20,
                                    fit: BoxFit.cover,
                                  ),
                                )
                              : CircleAvatar(
                                  radius: 8,
                                  backgroundColor: Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest,
                                  child:
                                      ((CacheService.getUserByUid(
                                                chat?.senderId ?? '',
                                              )?.profileImageUrl) ==
                                              null ||
                                          (CacheService.getUserByUid(
                                            chat?.senderId ?? '',
                                          )?.profileImageUrl)!.isEmpty)
                                      ? const Icon(Iconsax.user, size: 12)
                                      : null,
                                ),

                          const SizedBox(width: 5),
                          // Name
                          Text(
                            CacheService.getUserByUid(
                                  chat?.senderId ?? '',
                                )?.name ??
                                '',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      // Message with ellipsis
                      SizedBox(
                        width: double.infinity, // Force width constraint
                        child: Text(
                          chat?.message ?? '',
                          style: Theme.of(context).textTheme.bodyMedium!
                              .copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  onPressed: () =>
                      setState(() => messageProvider?.clearMessage()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mentionList() {
    if (_filteredUsers.isEmpty) {
      return Container(
        height: 120,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Theme.of(context).cardTheme.color,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 8,
            ),
          ],
        ),
        child: Text(
          "No users found",
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: Colors.grey),
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(maxHeight: 250),
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: _filteredUsers.length,
        itemBuilder: (context, index) {
          final user = _filteredUsers[index];

          return InkWell(
            onTap: () => _selectMention(user),
            // Prevent this tile from ever taking keyboard focus itself,
            // so tapping it never unfocuses the message text field —
            // the user can keep tagging or typing without interruption.
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  /// Avatar
                  _buildMentionAvatar(user),

                  const SizedBox(width: 10),

                  /// Name + subtitle
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _highlightName(user.name),
                        const SizedBox(height: 2),
                        Text(
                          user.isAll
                              ? "Notify everyone in this group"
                              : "Tap to mention",
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: Colors.grey),
                        ),
                      ],
                    ),
                  ),

                  /// Optional icon
                  Icon(
                    Icons.alternate_email_rounded,
                    size: 18,
                    color: Colors.grey.shade400,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMentionAvatar(MentionModel user) {
    if (user.isAll) {
      final cs = Theme.of(context).colorScheme;
      return CircleAvatar(
        radius: 18,
        backgroundColor: cs.primary,
        child: Icon(Icons.groups_rounded, size: 20, color: cs.onPrimary),
      );
    }
    if (user.image != null && user.image!.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(100),
        child: CachedNetworkImage(
          imageUrl: user.image!,
          height: 36,
          width: 36,
          fit: BoxFit.cover,
          placeholder: (_, _) => CircleAvatar(
            radius: 18,
            backgroundColor: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest,
          ),
          errorWidget: (_, _, _) => _initialAvatar(user.name),
        ),
      );
    }

    return _initialAvatar(user.name);
  }

  Widget _initialAvatar(String name) {
    return CircleAvatar(
      radius: 18,
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      child: Text(
        name[0].toUpperCase(),
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.onPrimaryContainer,
        ),
      ),
    );
  }

  Widget _highlightName(String name) {
    final text = _controller.text;
    final cursorPos = _controller.selection.baseOffset;

    if (cursorPos < 0) return Text(name);

    final subText = text.substring(0, cursorPos);
    // Same rule as the typing logic: the tag text may contain spaces
    // ("@Rock L"), so the matching letters stay highlighted after a space.
    final match = _activeTagRegex.firstMatch(subText);

    if (match == null) return Text(name);

    final query = match.group(1)?.toLowerCase() ?? '';

    if (query.isEmpty) {
      return Text(name, style: const TextStyle(fontWeight: FontWeight.w500));
    }

    final startIndex = name.toLowerCase().indexOf(query);

    if (startIndex == -1) {
      return Text(name);
    }

    final endIndex = startIndex + query.length;

    return RichText(
      text: TextSpan(
        children: [
          TextSpan(
            text: name.substring(0, startIndex),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
          TextSpan(
            text: name.substring(startIndex, endIndex),
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          TextSpan(
            text: name.substring(endIndex),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
        ],
      ),
    );
  }

  Padding _editMessage(
    MessagesModel? chat,
    BuildContext context,
    MessageProvider? messageProvider,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: SizedBox(
        height: 70,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(10),
              topRight: Radius.circular(10),
            ),
            boxShadow: [
              BoxShadow(
                color: Theme.of(
                  context,
                ).colorScheme.shadow.withValues(alpha: 0.1),
                offset: const Offset(0, -3),
                blurRadius: 6,
                spreadRadius: -1,
              ),
            ],
            color: Theme.of(context).cardTheme.color,
          ),
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 6,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            "You",
                            style: Theme.of(context).textTheme.bodyMedium!
                                .copyWith(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      // Message with ellipsis
                      SizedBox(
                        width: double.infinity,
                        child: Text(
                          chat?.message ?? '',
                          style: Theme.of(context).textTheme.bodyMedium!
                              .copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  onPressed: () =>
                      setState(() => messageProvider?.clearMessage()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Voice UI ────────────────────────────────────────────────────────

  /// The slot at the right of the composer: send-message button, mic, or the
  /// send-voice button while a locked recording is running.
  Widget _trailingAction(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    // Hands-free recording: this button sends the voice message.
    if (_voiceActive && !_voiceHeld) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
        child: IconButton(
          tooltip: 'Send voice message',
          icon: Icon(Iconsax.send_2, color: cs.onPrimary, size: 18),
          onPressed: () => _finishVoice(send: true),
        ),
      );
    }

    final showMic = !hasText && _pickedFiles.isEmpty && !_isEdit;
    if (!showMic) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
        child: IconButton(
          icon: Icon(Iconsax.send_2, color: cs.onPrimary, size: 18),
          onPressed: () async => await _sendMessage(),
        ),
      );
    }

    final touch = _isTouchPlatform();
    return GestureDetector(
      key: const ValueKey('voice_mic_button'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _beginVoice(held: false),
      // Press-and-hold is touch-only; with a mouse a slow click would
      // otherwise start (and instantly discard) a hold recording.
      onLongPressStart: touch ? (_) => _beginVoice(held: true) : null,
      onLongPressMoveUpdate: touch ? _onVoiceMove : null,
      onLongPressEnd: touch ? (_) => _onVoiceHoldEnd() : null,
      onLongPressCancel: touch
          ? () {
              if (_voiceHeld) _finishVoice(send: false);
            }
          : null,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: AnimatedScale(
          scale: _voiceHeld ? 1.7 : 1.0,
          duration: const Duration(milliseconds: 150),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: _voiceHeld
                  ? (_voiceWillCancel ? cs.outline : AppColors.danger)
                  : cs.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Tooltip(
              message: touch ? 'Hold to record' : 'Record voice message',
              child: Icon(
                Icons.mic_rounded,
                size: 22,
                color: _voiceHeld ? Colors.white : cs.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Replaces the text field while a voice message is being recorded.
  Widget _voiceBar(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final paused = _voice.isPaused;

    // Blinking red dot (steady when paused).
    final blinkOn = paused || (_voice.elapsed.inMilliseconds ~/ 500) % 2 == 0;

    final timer = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedOpacity(
          opacity: blinkOn ? 1 : 0.25,
          duration: const Duration(milliseconds: 200),
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: paused ? cs.outline : AppColors.danger,
              shape: BoxShape.circle,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          _formatVoiceDuration(_voice.elapsed),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );

    Widget middle;
    if (_voiceHeld) {
      // Press-and-hold: show the slide-to-cancel hint.
      final fade = (1 - (_voiceDragDx.abs() / _cancelDistance)).clamp(0.2, 1.0);
      middle = Expanded(
        child: Transform.translate(
          offset: Offset(_voiceDragDx / 2, 0),
          child: Opacity(
            opacity: fade,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.chevron_left, size: 18, color: cs.onSurfaceVariant),
                Flexible(
                  child: Text(
                    _voiceWillCancel ? 'Release to cancel' : 'Slide to cancel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _voiceWillCancel
                          ? AppColors.danger
                          : cs.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Icon(
                  Icons.lock_outline_rounded,
                  size: 15,
                  color: cs.onSurfaceVariant,
                ),
                Icon(
                  Icons.keyboard_arrow_up_rounded,
                  size: 15,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      );
    } else {
      // Locked / desktop: live waveform.
      middle = Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(
            height: 28,
            child: CustomPaint(
              painter: _WaveformPainter(
                levels: _voice.liveLevels,
                progress: 1,
                activeColor: paused ? cs.outline : cs.primary,
                inactiveColor: cs.outline,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 48,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: theme.inputDecorationTheme.fillColor,
        borderRadius: BorderRadius.circular(25),
        border: Border.all(
          color: cs.outline.withValues(alpha: 0.5),
          width: 1.2,
        ),
      ),
      child: Row(
        children: [
          if (!_voiceHeld)
            IconButton(
              tooltip: 'Discard',
              icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
              onPressed: () => _finishVoice(send: false),
            )
          else
            const SizedBox(width: 8),
          timer,
          middle,
          if (!_voiceHeld)
            IconButton(
              tooltip: paused ? 'Resume' : 'Pause',
              icon: Icon(
                paused ? Icons.mic_rounded : Icons.pause_rounded,
                color: paused ? AppColors.danger : cs.onSurfaceVariant,
              ),
              onPressed: paused ? _voice.resume : _voice.pause,
            ),
        ],
      ),
    );
  }
}

/// Result of [_ChatInputBarState._buildTaggedMessage].
class _TaggedMessage {
  final String text;
  final List<MentionModel> mentions;
  const _TaggedMessage(this.text, this.mentions);
}

/// Text controller that paints tagged names (picked from the "@" list) in the
/// theme's primary colour and bold, so a tag is visible without an "@".
class _MentionTextController extends TextEditingController {
  List<String> Function()? tagNames;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final names =
        (tagNames?.call() ?? const <String>[])
            .map((n) => n.trim())
            .where((n) => n.isNotEmpty)
            .toSet()
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length));

    final composing = value.composing;
    final isComposing =
        withComposing && composing.isValid && !composing.isCollapsed;
    if (names.isEmpty || text.isEmpty || isComposing) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final pattern = RegExp(
      names.map(RegExp.escape).join('|'),
      caseSensitive: false,
    );
    final tagStyle = (style ?? const TextStyle()).copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w600,
    );

    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start), style: style));
      }
      spans.add(TextSpan(text: text.substring(m.start, m.end), style: tagStyle));
      last = m.end;
    }
    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last), style: style));
    }
    return TextSpan(style: style, children: spans);
  }
}