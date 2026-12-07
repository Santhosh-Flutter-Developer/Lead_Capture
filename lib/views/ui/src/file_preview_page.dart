import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import 'package:url_launcher/url_launcher.dart';
import '/models/models.dart';
import '/utils/utils.dart';
import '/views/views.dart';

/// In-app preview for an already-uploaded attachment.
///
///  * PDF                         -> PDF viewer
///  * text / code / SQL / CSV ... -> scrollable, selectable text with line numbers
///  * everything else (Word, Excel, ZIP, APK ...) -> a details card with a proper
///    icon, size and a Download button (no viewer exists for these).
///
/// Images, video and audio keep using GalleryScreen / VideoPlay / AudioPlay
/// (see [previewAttachment]).
class FilePreviewPage extends StatefulWidget {
  final FileModel file;
  const FilePreviewPage({super.key, required this.file});

  @override
  State<FilePreviewPage> createState() => _FilePreviewPageState();
}

class _FilePreviewPageState extends State<FilePreviewPage> {
  /// Text previews are capped so a huge log / SQL dump can't freeze the app.
  static const int _maxTextBytes = 2 * 1024 * 1024;

  late final FileKind _kind;
  late final String _ext;
  final CancelToken _cancel = CancelToken();
  final ScrollController _scroll = ScrollController();

  bool _loading = false;
  double? _progress;
  String? _error;

  Uint8List? _pdfBytes;
  List<String> _lines = const [];
  bool _truncated = false;

  bool get _asText =>
      isTextPreviewable(_kind) || _ext == 'csv' || _ext == 'tsv';
  bool get _needsFetch => _kind == FileKind.pdf || _asText;

  @override
  void initState() {
    super.initState();
    _ext = fileExtensionOf(
      name: widget.file.name,
      extension: widget.file.extension,
    );
    _kind = fileKindOf(
      name: widget.file.name,
      extension: widget.file.extension,
      mime: widget.file.mimeType,
    );
    if (_needsFetch) _load();
  }

  @override
  void dispose() {
    if (!_cancel.isCancelled) _cancel.cancel('closed');
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _progress = null;
    });
    try {
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(minutes: 2),
        ),
      );
      final res = await dio.get<List<int>>(
        widget.file.url,
        options: Options(responseType: ResponseType.bytes),
        cancelToken: _cancel,
        onReceiveProgress: (received, total) {
          if (!mounted || total <= 0) return;
          setState(() => _progress = received / total);
        },
      );
      if (!mounted) return;
      final data = res.data ?? const <int>[];
      if (data.isEmpty) throw Exception('The file is empty.');

      if (_kind == FileKind.pdf) {
        _pdfBytes = Uint8List.fromList(data);
      } else {
        var bytes = data;
        _truncated = bytes.length > _maxTextBytes;
        if (_truncated) bytes = bytes.sublist(0, _maxTextBytes);
        var text = utf8.decode(bytes, allowMalformed: true);
        if (_ext == 'json' && !_truncated) {
          try {
            text = const JsonEncoder.withIndent('  ').convert(jsonDecode(text));
          } catch (_) {}
        }
        _lines = text.replaceAll('\r\n', '\n').split('\n');
      }
      setState(() => _loading = false);
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) return;
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendly(e);
      });
    }
  }

  String _friendly(Object e) {
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
          return 'Loading took too long. Please try again.';
        case DioExceptionType.connectionError:
          return 'Could not reach the server. Check your connection.';
        case DioExceptionType.badResponse:
          return 'The server could not send this file '
              '(${e.response?.statusCode ?? 'error'}).';
        default:
          break;
      }
    }
    return 'This file could not be previewed.';
  }

  Future<void> _openInBrowser() async {
    final uri = Uri.tryParse(widget.file.url);
    final ok =
        uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      FlushBar.show(context, 'Could not open file', isSuccess: false);
    }
  }

  void _download() =>
      Download.downloadWithLoading(context, widget.file.url, widget.file.name);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final f = widget.file;
    final sizeText = formatFileSize(f.size);
    final subtitle = [
      fileKindLabel(_kind, _ext),
      if (sizeText.isNotEmpty) sizeText,
    ].join(' • ');

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            FileTypeBadge(
              name: f.name,
              extension: f.extension,
              mime: f.mimeType,
              size: 36,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    f.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Open in browser',
            icon: const Icon(Icons.open_in_new_rounded),
            onPressed: _openInBrowser,
          ),
          IconButton(
            tooltip: 'Download',
            icon: const Icon(Iconsax.document_download),
            onPressed: _download,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (!_needsFetch) return _infoView(context);
    if (_loading) return _loadingView(context);
    if (_error != null) return _errorView(context, _error!);
    if (_kind == FileKind.pdf && _pdfBytes != null) {
      return SfPdfViewer.memory(
        _pdfBytes!,
        canShowScrollHead: true,
        canShowScrollStatus: true,
        onDocumentLoadFailed: (_) {
          if (!mounted) return;
          setState(() => _error = 'This PDF could not be opened.');
        },
      );
    }
    return _textView(context);
  }

  // ── Loading ──────────────────────────────────────────────────────────────
  Widget _loadingView(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pct = _progress == null ? null : (_progress! * 100).toInt();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FileTypeBadge(
              name: widget.file.name,
              extension: widget.file.extension,
              mime: widget.file.mimeType,
              size: 64,
            ),
            const SizedBox(height: 20),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: _progress, minHeight: 6),
            ),
            const SizedBox(height: 10),
            Text(
              pct == null ? 'Loading preview...' : 'Loading preview... $pct%',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  // ── Error ────────────────────────────────────────────────────────────────
  Widget _errorView(BuildContext context, String message) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 44, color: scheme.error),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: _needsFetch ? _load : null,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retry'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _download,
                    icon: const Icon(Iconsax.document_download, size: 18),
                    label: const Text('Download'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openInBrowser,
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Open in browser'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Text / code / SQL / CSV ──────────────────────────────────────────────
  Widget _textView(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gutter = _lines.length.toString().length * 9.0 + 14;
    final mono = TextStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Consolas', 'Courier New', 'Menlo'],
      fontSize: 12.5,
      height: 1.45,
      color: scheme.onSurface,
    );

    return Column(
      children: [
        if (_truncated)
          Container(
            width: double.infinity,
            color: scheme.tertiaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'Showing the first 2 MB only. Download the file to see everything.',
              style: TextStyle(
                fontSize: 12,
                color: scheme.onTertiaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        Expanded(
          child: Container(
            color: scheme.surfaceContainerLowest,
            child: SelectionArea(
              child: Scrollbar(
                controller: _scroll,
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  itemCount: _lines.length,
                  itemBuilder: (_, i) => Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: gutter,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Text(
                            '${i + 1}',
                            textAlign: TextAlign.right,
                            style: mono.copyWith(
                              color: scheme.onSurfaceVariant.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 14),
                          child: Text(
                            _lines[i].isEmpty ? ' ' : _lines[i],
                            style: mono,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ── Files with no viewer (Word, Excel, PowerPoint, ZIP, APK ...) ─────────
  Widget _infoView(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final f = widget.file;
    final created = f.createdAt;
    final sizeText = formatFileSize(f.size);

    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FileTypeBadge(
                  name: f.name,
                  extension: f.extension,
                  mime: f.mimeType,
                  size: 84,
                ),
                const SizedBox(height: 16),
                Text(
                  f.name,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 14),
                row('Type', fileKindLabel(_kind, _ext)),
                if (sizeText.isNotEmpty) row('Size', sizeText),
                if (created != null) row('Shared on', created.listingDateTime),
                const SizedBox(height: 12),
                Text(
                  'A preview is not available for this file type. '
                  'Download it to open it on your device.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _download,
                    icon: const Icon(Iconsax.document_download, size: 18),
                    label: const Text('Download'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}