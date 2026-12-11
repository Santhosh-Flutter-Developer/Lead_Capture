part of 'chat_messages.dart';

// --- UTILITY WIDGETS (Unchanged, but kept in file) ---

/// Renders markdown-formatted text.
class MarkdownText extends StatelessWidget {
  final String message;

  const MarkdownText({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return MarkdownBody(
      data: message,
      onTapLink: (text, href, title) {
        if (href != null) {
          launchUrl(Uri.parse(href));
        }
      },
      styleSheet: MarkdownStyleSheet(
        p: Theme.of(context).textTheme.bodyMedium,
        a: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: AppColors.blue,
          // decoration: TextDecoration.underline,
        ),
        code: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(fontFamily: 'Manrope'),
        strong: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold),
        em: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic),
        blockquote: Theme.of(context).textTheme.bodySmall?.copyWith(
          fontStyle: FontStyle.italic,
          color: AppColors.grey,
        ),
      ),
    );
  }
}

/// Title / description / image of a link, filled from its page metadata.
class _LinkInfo {
  final String title;
  final String desc;
  final String image;
  const _LinkInfo(this.title, this.desc, this.image);

  bool get isEmpty => title.isEmpty && desc.isEmpty && image.isEmpty;
}

/// Renders a preview for a URL.
///
/// Many links (WeTransfer / we.tl, sites that block bots, and on web every
/// site without CORS) return no metadata. [AnyLinkPreview] then drew an empty
/// white card. Here the metadata is fetched first: a card is drawn only when
/// there is something to show, otherwise a small tappable link card (icon +
/// host + url) is used, so the bubble is never blank.
class UrlPreview extends StatefulWidget {
  final String url;
  final bool isSender;
  const UrlPreview({super.key, required this.url, required this.isSender});

  @override
  State<UrlPreview> createState() => _UrlPreviewState();
}

class _UrlPreviewState extends State<UrlPreview> {
  late Future<_LinkInfo> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant UrlPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _future = _load();
  }

  Future<_LinkInfo> _load() async {
    try {
      final m = await AnyLinkPreview.getMetadata(
        link: widget.url,
        cache: const Duration(days: 7),
      ).timeout(const Duration(seconds: 8));
      return _LinkInfo(
        (m?.title ?? '').trim(),
        (m?.desc ?? '').trim(),
        (m?.image ?? '').trim(),
      );
    } catch (_) {
      return const _LinkInfo('', '', '');
    }
  }

  String get _host {
    final host = Uri.tryParse(widget.url)?.host ?? '';
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  void _open() {
    final uri = Uri.tryParse(widget.url);
    if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _card(BuildContext context, {required Widget child}) {
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(12),
      elevation: 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _open,
        child: child,
      ),
    );
  }

  /// Shown while loading and when the site gives no metadata.
  Widget _fallback(BuildContext context, {bool loading = false}) {
    final theme = Theme.of(context).textTheme;
    return _card(
      context,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.blue.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: loading
                  ? const Padding(
                      padding: EdgeInsets.all(9),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.link, size: 20, color: AppColors.blue),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _host.isEmpty ? widget.url : _host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyMedium?.copyWith(
                      color: AppColors.black,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    widget.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodySmall?.copyWith(color: AppColors.grey),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rich(BuildContext context, _LinkInfo info) {
    final theme = Theme.of(context).textTheme;
    return _card(
      context,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (info.image.isNotEmpty)
            ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(12),
              ),
              child: Image.network(
                info.image,
                width: 90,
                height: 90,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (info.title.isNotEmpty)
                    Text(
                      info.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyMedium?.copyWith(
                        color: AppColors.black,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  if (info.desc.isNotEmpty)
                    Text(
                      info.desc,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodySmall?.copyWith(color: AppColors.grey),
                    ),
                  Text(
                    _host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodySmall?.copyWith(color: AppColors.blue),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 300),
      margin: EdgeInsets.only(
        left: widget.isSender ? 40 : 0,
        right: widget.isSender ? 0 : 40,
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: FutureBuilder<_LinkInfo>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return _fallback(context, loading: true);
            }
            final info = snap.data;
            if (info == null || info.isEmpty) return _fallback(context);
            return _rich(context, info);
          },
        ),
      ),
    );
  }
}

/// Renders a preview for file attachments (images, videos, audio, etc.).
class AttachmentPreview extends StatelessWidget {
  final List<FileModel> attachments;

  /// Only used to tint inline voice messages (sent vs received).
  final bool isSender;
  const AttachmentPreview({
    super.key,
    required this.attachments,
    this.isSender = false,
  });

  static bool _isImage(FileModel e) =>
      e.mimeType.toLowerCase().startsWith('image/') ||
      _kImageExt.contains(e.extension.toLowerCase());

  static bool _isVideo(FileModel e) =>
      e.mimeType.toLowerCase().startsWith('video/') ||
      _kVideoExt.contains(e.extension.toLowerCase());

  static bool _isAudio(FileModel e) =>
      e.mimeType.toLowerCase().startsWith('audio/') ||
      _kAudioExt.contains(e.extension.toLowerCase());

  /// Images / videos are laid out WhatsApp-style in a grid (1, 2, 3, or 2x2
  /// with a "+N" overlay) so nothing needs horizontal scrolling. Voice, audio
  /// and documents are stacked below, one per row.
  @override
  Widget build(BuildContext context) {
    final width = _chatMediaWidth(context);
    final media = attachments.where((e) => _isImage(e) || _isVideo(e)).toList();
    final others = attachments
        .where((e) => !(_isImage(e) || _isVideo(e)))
        .toList();
    final images = media.where(_isImage).toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (media.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: MediaGridLayout(
              count: media.length,
              width: width,
              tileBuilder: (context, i) =>
                  _buildMediaTile(media[i], images, context),
            ),
          ),
        for (final e in others)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            // Every audio attachment plays right inside its own bubble (no
            // more jumping to the top panel). The server does not keep the
            // `isVoice` flag, so recorded notes are also recognised by their
            // "voice_" file name; other audio files show their name.
            child: _isAudio(e)
                ? VoiceMessagePlayer(
                    key: ValueKey(e.url),
                    file: e,
                    isSender: isSender,
                    showName: !(e.isVoice ||
                        e.name.toLowerCase().startsWith('voice_')),
                  )
                : _buildDocument(e, context, width),
          ),
      ],
    );
  }

  Widget _buildMediaTile(
    FileModel e,
    List<FileModel> images,
    BuildContext context,
  ) {
    if (_isVideo(e)) {
      return GestureDetector(
        onTap: () => Navigate.route(context, VideoPlay(file: e)),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF3A3A3A), Color(0xFF111111)],
            ),
          ),
          child: Center(
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.22),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 28,
              ),
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: () {
        final index = images.indexOf(e);
        Navigate.route(
          context,
          GalleryScreen(images: images, initialIndex: index < 0 ? 0 : index),
        );
      },
      child: CachedNetworkImage(
        imageUrl: e.url,
        fit: BoxFit.cover,
        memCacheWidth: 600,
        placeholder: (context, url) => Container(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
        ),
        errorWidget: (context, url, error) => Container(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: const Icon(Icons.broken_image_outlined),
        ),
      ),
    );
  }

  Widget _buildDocument(FileModel e, BuildContext context, double width) {
    return GestureDetector(
      onTap: () => previewAttachment(context, e),
      child: Container(
        width: width,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.06),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            FileTypeBadge(
              name: e.name,
              extension: e.extension,
              mime: e.mimeType,
              size: 44,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    path.basename(e.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      _formatFileSize(e.size),
                      fileExtensionOf(name: e.name, extension: e.extension)
                          .toUpperCase(),
                    ].where((v) => v.isNotEmpty).join(' • '),
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: e.extension.toLowerCase() == 'pdf' ? 'Download PDF' : 'Download file',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              icon: Icon(
                Iconsax.document_download,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              onPressed: () => Download.downloadWithLoading(context, e.url, e.name),
            ),
          ],
        ),
      ),
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes <= 0) return '';
    const units = ['B', 'KB', 'MB', 'GB'];
    double size = bytes.toDouble();
    int unitIndex = 0;
    while (size >= 1024 && unitIndex < units.length - 1) {
      size /= 1024;
      unitIndex++;
    }
    return '${size.toStringAsFixed(size >= 10 || unitIndex == 0 ? 0 : 1)} ${units[unitIndex]}';
  }
}

/// A tile that displays the content of a message being replied to.
class ReplyTile extends StatefulWidget {
  final MessagesModel? message;
  const ReplyTile({super.key, this.message});

  @override
  State<ReplyTile> createState() => _ReplyTileState();
}

class _ReplyTileState extends State<ReplyTile> {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: SizedBox(
        height: 50,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 5,
              decoration: BoxDecoration(
                color: AppColors.primary,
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
                      ClipRRect(
                        borderRadius: BorderRadius.circular(100),
                        child: CachedNetworkImage(
                          imageUrl:
                              CacheService.adminByUid(
                                        widget.message?.senderId ?? '',
                                      )?.profileImageUrl !=
                                      null &&
                                  (CacheService.adminByUid(
                                    widget.message?.senderId ?? '',
                                  )?.profileImageUrl)!.isNotEmpty
                              ? (CacheService.adminByUid(
                                  widget.message?.senderId ?? '',
                                )?.profileImageUrl)!
                              : AppStrings.emptyProfilePhotoUrl,
                          placeholder: (context, url) => Shimmer.fromColors(
                            baseColor: AppColors.grey300,
                            highlightColor: AppColors.grey100,
                            child: Container(color: AppColors.white),
                          ),
                          errorWidget: (context, url, error) =>
                              const Icon(Icons.error),
                          height: 20,
                          width: 20,
                          fit: BoxFit.cover,
                        ),
                      ),

                      const SizedBox(width: 5),
                      // Name
                      Text(
                        CacheService.adminByUid(
                              widget.message?.senderId ?? '',
                            )?.name ??
                            '',
                        style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 4),
                  // Message with ellipsis
                  SizedBox(
                    width: double.infinity, // Force width constraint
                    child: Text(
                      widget.message?.message ?? '',
                      style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                        color: AppColors.grey700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A full-screen audio player: play / pause, seek bar, -10s / +10s, speed and
/// download. Works on web (audio is streamed through api/download.php, see
/// [AudioPlayback]), Android and Windows.
class AudioPlay extends StatefulWidget {
  final FileModel file;

  const AudioPlay({super.key, required this.file});

  @override
  State<AudioPlay> createState() => _AudioPlayState();
}

class _AudioPlayState extends State<AudioPlay> {
  final AudioPlayer _player = AudioPlayer();
  final List<StreamSubscription> _subs = [];
  bool _isPlaying = false;
  bool _isLoading = true;
  bool _hasSource = false; // false before load and after the clip ends
  String? _error;
  double _rate = 1.0;
  double? _dragMs; // slider value while the user drags
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    // Every callback checks `mounted`: events arriving after the page is
    // closed (or while a download is running) used to call setState() on a
    // disposed State and crash.
    _subs.addAll([
      _player.onPositionChanged.listen((p) {
        if (mounted && _dragMs == null) setState(() => _position = p);
      }),
      _player.onDurationChanged.listen((d) {
        if (mounted && d > Duration.zero) setState(() => _duration = d);
      }),
      _player.onPlayerComplete.listen((_) {
        if (!mounted) return;
        setState(() {
          _isPlaying = false;
          _position = Duration.zero;
          _hasSource = false;
        });
      }),
      _player.onPlayerStateChanged.listen((state) {
        if (!mounted) return;
        setState(() {
          _isPlaying = state == PlayerState.playing;
          if (state == PlayerState.playing) _isLoading = false;
        });
      }),
    ]);
    _load(autoPlay: true);
  }

  Future<void> _load({bool autoPlay = false, Duration? from}) async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      if (autoPlay || from != null) {
        await AudioPlayback.play(
          _player,
          widget.file.url,
          name: widget.file.name,
          position: from,
        );
      } else {
        await AudioPlayback.prepare(
          _player,
          widget.file.url,
          name: widget.file.name,
        );
      }
      _hasSource = true;
      if (_rate != 1.0) {
        try {
          await _player.setPlaybackRate(_rate);
        } catch (_) {}
      }
      if (mounted) setState(() => _isLoading = false);
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      debugPrint("${e.toString()}, ${st.toString()}");
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isPlaying = false;
        _error = FileFetch.serverMessage(e) ?? 'Could not play this audio.';
      });
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  Future<void> _togglePlayPause() async {
    if (_isLoading) return;
    try {
      if (_isPlaying) {
        await _player.pause();
      } else if (_hasSource) {
        await _player.resume();
      } else {
        await _load(autoPlay: true); // finished or lost its source
      }
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      _hasSource = false;
      if (mounted) {
        FlushBar.show(context, 'Could not play audio', isSuccess: false);
      }
    }
  }

  Future<void> _seekTo(Duration target) async {
    final max = _duration;
    var t = target < Duration.zero ? Duration.zero : target;
    if (max > Duration.zero && t > max) t = max;
    if (!_hasSource) {
      setState(() => _position = t);
      return;
    }
    try {
      await _player.seek(t);
      if (mounted) setState(() => _position = t);
    } catch (_) {}
  }

  Future<void> _cycleSpeed() async {
    final next = _rate == 1.0 ? 1.5 : (_rate == 1.5 ? 2.0 : 1.0);
    setState(() => _rate = next);
    try {
      await _player.setPlaybackRate(next);
    } catch (_) {}
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds.toDouble()
        : 1.0;
    final curMs = (_dragMs ?? _position.inMilliseconds.toDouble())
        .clamp(0.0, maxMs)
        .toDouble();

    return Scaffold(
      backgroundColor: AppColors.black,
      body: SafeArea(
        child: Column(
          children: [
            // ── top bar ────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(
                      Iconsax.close_circle,
                      color: AppColors.white,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.file.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium!.copyWith(
                            color: AppColors.white,
                          ),
                        ),
                        Text(
                          formatFileSize(widget.file.size),
                          style: theme.textTheme.bodySmall!.copyWith(
                            color: AppColors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Download',
                    icon: const Icon(
                      Icons.file_download_outlined,
                      color: AppColors.white,
                    ),
                    onPressed: () => Download.downloadWithLoading(
                      context,
                      widget.file.url,
                      widget.file.name,
                    ),
                  ),
                ],
              ),
            ),
            // ── player ─────────────────────────────────────────────────
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: _error != null
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: AppColors.white,
                                size: 40,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium!.copyWith(
                                  color: AppColors.white,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 12,
                                children: [
                                  FilledButton.icon(
                                    onPressed: () => _load(autoPlay: true),
                                    icon: const Icon(Icons.refresh),
                                    label: const Text('Retry'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => Download.downloadWithLoading(
                                      context,
                                      widget.file.url,
                                      widget.file.name,
                                    ),
                                    icon: const Icon(
                                      Icons.file_download_outlined,
                                    ),
                                    label: const Text('Download'),
                                  ),
                                ],
                              ),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Slider(
                                value: curMs,
                                max: maxMs,
                                activeColor: AppColors.white,
                                inactiveColor: AppColors.grey,
                                onChanged: _duration > Duration.zero
                                    ? (v) => setState(() => _dragMs = v)
                                    : null,
                                onChangeEnd: (v) async {
                                  setState(() => _dragMs = null);
                                  await _seekTo(
                                    Duration(milliseconds: v.round()),
                                  );
                                },
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      _fmt(Duration(milliseconds: curMs.round())),
                                      style: theme.textTheme.bodySmall!
                                          .copyWith(color: AppColors.white),
                                    ),
                                    Text(
                                      _fmt(_duration),
                                      style: theme.textTheme.bodySmall!
                                          .copyWith(color: AppColors.grey),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  IconButton(
                                    tooltip: 'Back 10 seconds',
                                    iconSize: 30,
                                    color: AppColors.white,
                                    icon: const Icon(Icons.replay_10_rounded),
                                    onPressed: () => _seekTo(
                                      _position - const Duration(seconds: 10),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  SizedBox(
                                    width: 64,
                                    height: 64,
                                    child: _isLoading
                                        ? const Padding(
                                            padding: EdgeInsets.all(16),
                                            child: CircularProgressIndicator(
                                              strokeWidth: 3,
                                              color: AppColors.white,
                                            ),
                                          )
                                        : IconButton(
                                            tooltip:
                                                _isPlaying ? 'Pause' : 'Play',
                                            iconSize: 36,
                                            style: IconButton.styleFrom(
                                              backgroundColor: AppColors.white,
                                              foregroundColor: AppColors.black,
                                            ),
                                            icon: Icon(
                                              _isPlaying
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                            ),
                                            onPressed: _togglePlayPause,
                                          ),
                                  ),
                                  const SizedBox(width: 12),
                                  IconButton(
                                    tooltip: 'Forward 10 seconds',
                                    iconSize: 30,
                                    color: AppColors.white,
                                    icon: const Icon(Icons.forward_10_rounded),
                                    onPressed: () => _seekTo(
                                      _position + const Duration(seconds: 10),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: _cycleSpeed,
                                child: Text(
                                  _rate == 1.0 ? '1x' : '${_rate}x',
                                  style: theme.textTheme.labelLarge!.copyWith(
                                    color: AppColors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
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

/// A full-screen video player.
class VideoPlay extends StatefulWidget {
  final FileModel file;
  const VideoPlay({super.key, required this.file});

  @override
  State<VideoPlay> createState() => _VideoPlayState();
}

class _VideoPlayState extends State<VideoPlay> {
  late VideoPlayerController _controller;
  ChewieController? _chewieController;
  // ignore: unused_field
  bool _isPlaying = false;
  bool _isInitialized = false;
  String? _errorMessage;
  bool _useSystemPlayer = false;

  @override
  void initState() {
    super.initState();
    // On Windows, use system player by default due to video_player limitations.
    // NOTE: uses the web-safe `kIsWindows` helper (lib/utils/src/platform.dart),
    // not dart:io's `Platform.isWindows`, which throws
    // `Unsupported operation: Platform._operatingSystem` on Flutter Web.
    if (kIsWindows) {
      setState(() {
        _useSystemPlayer = true;
      });
    } else {
      _initializeVideo();
    }
  }

  Future<void> _initializeVideo() async {
    try {
      _controller = VideoPlayerController.networkUrl(
        Uri.parse(widget.file.url),
      );
      await _controller.initialize();
      if (mounted) {
        setState(() {
          _isInitialized = true;
        });
        _chewieController = ChewieController(
          videoPlayerController: _controller,
          autoPlay: false,
          looping: false,
          showControls: true,
          aspectRatio: _controller.value.aspectRatio,
        );
      }
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
        });
      }
    }
  }

  /// iPhone screen recordings / camera videos are usually HEVC (H.265).
  /// Safari plays them, but Chrome / Edge on Windows often cannot decode
  /// HEVC, which shows up as MEDIA_ERR_SRC_NOT_SUPPORTED.
  String _friendlyError(String raw) {
    final unsupported = raw.contains('SRC_NOT_SUPPORTED') ||
        raw.contains('not supported') ||
        raw.contains('unsuitable');
    if (kIsWeb && unsupported) {
      return 'This browser cannot play this video format (iPhone recordings '
          'use HEVC / H.265). Download it or open it in Safari / a video '
          'player.';
    }
    return raw;
  }

  Future<void> _openInSystemPlayer() async {
    final uri = Uri.parse(widget.file.url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  void dispose() {
    _chewieController?.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    if (_controller.value.isPlaying) {
      _controller.pause();
    } else {
      _controller.play();
    }
    setState(() {
      _isPlaying = _controller.value.isPlaying;
    });
  }

  String _formatTime(Duration duration) {
    return "${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.black,
      body: Stack(
        children: [
          if (_useSystemPlayer)
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.play_circle_outline,
                    color: AppColors.white,
                    size: 64,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Opening in System Player',
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: AppColors.white),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Video will open in your default video player',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: AppColors.grey),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: _openInSystemPlayer,
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Open Now'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.blue,
                      foregroundColor: AppColors.white,
                    ),
                  ),
                ],
              ),
            )
          else if (_errorMessage != null)
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.error_outline,
                    color: AppColors.white,
                    size: 48,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Failed to load video',
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: AppColors.white),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      _friendlyError(_errorMessage!),
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: AppColors.grey),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: _openInSystemPlayer,
                    icon: const Icon(Icons.open_in_new),
                    label: Text(
                      kIsWeb ? 'Open in new tab' : 'Open in System Player',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.blue,
                      foregroundColor: AppColors.white,
                    ),
                  ),
                ],
              ),
            )
          else if (!_isInitialized)
            const Center(
              child: CircularProgressIndicator(color: AppColors.white),
            )
          else if (_chewieController != null)
            Center(child: Chewie(controller: _chewieController!)),
          Positioned(
            top: MediaQuery.of(context).padding.top + 16,
            left: 0,
            right: 0,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(
                          Iconsax.close_circle,
                          color: AppColors.white,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 5),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.file.name,
                            style: Theme.of(context).textTheme.bodyMedium!
                                .copyWith(color: AppColors.white),
                          ),
                          Text(
                            formatFileSize(widget.file.size),
                            style: Theme.of(context).textTheme.bodySmall!
                                .copyWith(color: AppColors.white),
                          ),
                        ],
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.file_download_outlined,
                      color: AppColors.white,
                    ),
                    onPressed: () => Download.downloadWithLoading(
                      context,
                      widget.file.url,
                      widget.file.name,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}