import '/utils/src/server_clock.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:leadcapture/models/src/download_model.dart';
import 'package:path/path.dart' as path;
import 'package:url_launcher/url_launcher.dart';
import '/services/services.dart' show ErrorService, Spdb, DownloadHistoryStore;
import '/theme/theme.dart';
import '/views/views.dart';
import '/utils/utils.dart';

// Conditional import: on web → dart:html blob download.
//                    on native → dart:io filesystem save.
import 'download_io.dart'
    if (dart.library.html) 'download_web.dart' show saveFileToDownloads, runNativeUrlDownload;

/// Builds a safe local file name for a download.
///
/// The old code used `path.basename(url)` when no name was given. For a
/// Firebase Storage URL that is e.g. `voice.m4a?alt=media&token=...`, and
/// `?` / `:` / `"` are illegal in Windows file names, so saving failed.
/// Also strips any folder part and characters no OS accepts.
String deriveDownloadFileName(String? name, String url) {
  var base = (name ?? '').trim();
  if (base.isEmpty) {
    try {
      final segs = Uri.parse(url).pathSegments; // already percent-decoded
      if (segs.isNotEmpty) base = segs.last;
    } catch (_) {}
  }
  base = path.basename(base.replaceAll('\\', '/'));
  base = base.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
  if (base.isEmpty) {
    base = 'download_${DateTime.now().millisecondsSinceEpoch}';
  }
  return base;
}

class Download {
  /// URLs that are being downloaded right now. A second tap on the same file
  /// used to start another download on top of the first one (the browser's
  /// download list showed several copies, some of them "Canceled").
  static final Set<String> _active = <String>{};

  /// Download with a progress dialog (percentage + Cancel) that is ALWAYS
  /// closed again - on success, failure, cancel or exception.
  ///
  /// The dialog now closes as soon as the file itself has been saved. The
  /// "download history" entry is written in the background; before, the
  /// dialog waited for that extra server call, so a slow / failing history
  /// request kept the spinner on screen "forever" even though the file was
  /// already downloaded.
  static Future<void> downloadWithLoading(
    BuildContext context,
    String url,
    String? name,
  ) async {
    if (url.isEmpty) {
      FlushBar.show(context, 'Invalid file URL', isSuccess: false);
      return;
    }
    if (_active.contains(url)) {
      FlushBar.show(
        context,
        'This file is already downloading',
        isSuccess: true,
        duration: const Duration(seconds: 2),
      );
      return;
    }
    _active.add(url);

    // The progress UI is an OverlayEntry, NOT a dialog route. FlushBar (used
    // for "Download Completed") is itself a Navigator route, so closing a
    // dialog with Navigator.pop() popped the flush bar instead and left the
    // spinner stuck, and mixing the two tripped Flutter's
    // "!_debugLocked" navigator assertion.
    final progress = ValueNotifier<double?>(null);
    final cancelToken = CancelToken();
    final fileName = deriveDownloadFileName(name, url);

    OverlayEntry? entry;
    var closed = false;
    void closeProgress() {
      if (closed) return;
      closed = true;
      entry?.remove();
    }

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay != null) {
      entry = OverlayEntry(
        builder: (_) => Stack(
          children: [
            const ModalBarrier(dismissible: false, color: Colors.black54),
            _DownloadProgressDialog(
              fileName: fileName,
              progress: progress,
              onCancel: () {
                if (!cancelToken.isCancelled) cancelToken.cancel('cancelled');
              },
            ),
          ],
        ),
      );
      overlay.insert(entry);
    }

    try {
      await downloadFromUrl(
        context,
        url,
        name,
        cancelToken: cancelToken,
        onProgress: (p) => progress.value = p,
      ).timeout(
        const Duration(minutes: 5),
        onTimeout: () {
          if (!cancelToken.isCancelled) cancelToken.cancel('timeout');
          throw TimeoutException('The download took too long.');
        },
      );
    } catch (e, st) {
      debugPrint('${e.toString()}, ${st.toString()}');
      if (context.mounted) {
        FlushBar.show(
          context,
          'Download Failed',
          isSuccess: false,
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      _active.remove(url);
      closeProgress();
    }
  }

  /// Best-effort history entry. Runs in the background and can never fail or
  /// block a finished download.
  static void _logHistoryInBackground({
    required String fileName,
    required String filePath,
    required String url,
    required int fileSize,
    required bool ok,
  }) {
    unawaited(() async {
      try {
        final uid = await Spdb.getUid() ?? '';
        await DownloadHistoryStore.add(
          DownloadHistoryModel(
            fileName: fileName,
            filePath: filePath,
            url: url,
            fileSize: fileSize,
            downloadedAt: ServerClock.now(),
            isSuccess: ok,
            userId: uid,
          ),
        ).timeout(const Duration(seconds: 20));
      } catch (e) {
        debugPrint('download_history not saved: $e');
      }
    }());
  }

  static Future<void> _logHistory(DownloadHistoryModel model) async {
    try {
      await DownloadHistoryStore.add(model);
    } catch (e) {
      debugPrint('download_history not saved: $e');
    }
  }

  /// Friendly text for the common network failures.
  static String _friendlyError(Object e) {
    final server = FileFetch.serverMessage(e);
    if (server != null) return server;
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          return 'Download timed out. Please check your connection and try again.';
        case DioExceptionType.connectionError:
          return 'Could not reach the server. Please check your connection.';
        case DioExceptionType.badResponse:
          return 'The server could not send this file (${e.response?.statusCode ?? 'error'}).';
        default:
          break;
      }
    }
    return 'Download Failed';
  }

  // ── URL download ──────────────────────────────────────────────────────────
  static Future<void> downloadFromUrl(
    BuildContext context,
    String url,
    String? name, {
    CancelToken? cancelToken,
    void Function(double?)? onProgress,
  }) async {
    if (kIsWeb) {
      await _webDownloadFromUrl(
        context,
        url,
        name,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    } else {
      await _nativeDownloadFromUrl(
        context,
        url,
        name,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    }
  }

  // Web: fetch via Dio bytes + trigger browser download
  static Future<void> _webDownloadFromUrl(
    BuildContext context,
    String url,
    String? name, {
    CancelToken? cancelToken,
    void Function(double?)? onProgress,
  }) async {
    final String fileName = deriveDownloadFileName(name, url);
    try {
      // Goes through api/download.php (CORS-enabled). Fetching the R2 URL
      // directly from the browser is blocked and threw
      // "XMLHttpRequest onError callback was called".
      final bytes = await FileFetch.bytes(
        url,
        name: fileName,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
      await saveFileToDownloads(bytes, fileName: fileName);
      onProgress?.call(1);

      if (context.mounted) {
        FlushBar.show(context, "Download Completed", isSuccess: true);
      }
      _logHistoryInBackground(
        fileName: fileName,
        filePath: url,
        url: url,
        fileSize: bytes.length,
        ok: true,
      );
    } catch (e, st) {
      if (e is DioException && CancelToken.isCancel(e)) {
        if (context.mounted) {
          FlushBar.show(
            context,
            'Download cancelled',
            isSuccess: false,
            duration: const Duration(seconds: 2),
          );
        }
        return;
      }
      debugPrint("${e.toString()}, ${st.toString()}");
      // Last resort when the proxy itself is unreachable (for example
      // download.php has not been uploaded to the server yet): let the
      // browser open the file in a new tab. Navigation is not subject to CORS.
      if (e is DioException && e.type == DioExceptionType.connectionError) {
        try {
          final uri = Uri.tryParse(FileFetch.absoluteUrl(url));
          if (uri != null &&
              await launchUrl(uri, mode: LaunchMode.externalApplication)) {
            if (context.mounted) {
              FlushBar.show(context, 'Opening file in a new tab',
                  isSuccess: true);
            }
            return;
          }
        } catch (_) {}
      }
      try {
        await ErrorService.recordError(e, st);
      } catch (_) {}
      if (context.mounted) {
        FlushBar.show(
          context,
          _friendlyError(e),
          isSuccess: false,
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  // Native: Dio HTTP download → save to filesystem → open
  static Future<void> _nativeDownloadFromUrl(
    BuildContext context,
    String url,
    String? name, {
    CancelToken? cancelToken,
    void Function(double?)? onProgress,
  }) async {
    await _NativeUrlDownloader.run(
      context,
      url,
      name,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }

  // ── Asset download ────────────────────────────────────────────────────────
  static Future<void> downloadFromAsset(
    BuildContext context,
    String assetPath,
    String fileName,
  ) async {
    int progress = 0;
    final overlayState = Overlay.maybeOf(context, rootOverlay: true);
    OverlayEntry? overlayEntry;
    bool removed = false;
    void removeEntry() {
      if (overlayEntry != null && !removed) {
        removed = true;
        overlayEntry!.remove();
      }
    }

    if (overlayState != null) {
      overlayEntry = OverlayEntry(
        builder: (context) => Positioned(
          bottom: 80,
          left: 0,
          right: 0,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: _DownloadProgressIndicator(progress: progress),
          ),
        ),
      );
      overlayState.insert(overlayEntry);
    }

    try {
      final ByteData data = await rootBundle.load(assetPath);
      progress = 50;
      overlayEntry?.markNeedsBuild();

      final Uint8List bytes = data.buffer.asUint8List();
      // saveFileToDownloads is resolved by the conditional import above:
      //   web    → dart:html blob download (returns fileName as pseudo-path)
      //   native → writes to filesystem (returns real file path)
      final String savePath =
          await saveFileToDownloads(bytes, fileName: fileName);

      progress = 100;
      overlayEntry?.markNeedsBuild();
      removeEntry();

      if (context.mounted) {
        FlushBar.show(context, "Download Completed", isSuccess: true);
        // On native, open the saved file; on web the browser already downloaded it.
        if (!kIsWeb) openfile(savePath, context);
      }
      await _logHistory(
        DownloadHistoryModel(
          fileName: fileName,
          filePath: savePath,
          url: assetPath,
          fileSize: bytes.length,
          downloadedAt: ServerClock.now(),
          isSuccess: true,
          userId: await Spdb.getUid() ?? '',
        ),
      );
    } catch (e, st) {
      debugPrint("${e.toString()}, ${st.toString()}");
      await ErrorService.recordError(e, st);
      removeEntry();
      if (context.mounted) {
        FlushBar.show(context, "Download Failed",
            isSuccess: false, error: e, stackTrace: st);
      }
    } finally {
      removeEntry();
    }
  }
}

// ─── Progress indicator widget (unchanged) ────────────────────────────────────
class _DownloadProgressIndicator extends StatelessWidget {
  final int progress;
  const _DownloadProgressIndicator({required this.progress});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.transparent,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.black87,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(value: progress / 100),
            const SizedBox(width: 10),
            Text(
              'Downloading... $progress%',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: AppColors.white),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Native URL downloader (private — only instantiated under !kIsWeb) ────────
// Kept as a private class so dart:io imports stay in download_io.dart only.
// This class itself does NOT import dart:io — it delegates to download_io.dart.
class _NativeUrlDownloader {
  static Future<void> run(
    BuildContext context,
    String url,
    String? name, {
    CancelToken? cancelToken,
    void Function(double?)? onProgress,
  }) async {
    await runNativeUrlDownload(
      context,
      url,
      name,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }
}

/// Progress dialog shown while a file downloads: file name, a progress bar
/// with percentage and a Cancel button.
class _DownloadProgressDialog extends StatelessWidget {
  final String fileName;
  final ValueListenable<double?> progress;
  final VoidCallback onCancel;

  const _DownloadProgressDialog({
    required this.fileName,
    required this.progress,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Material(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
              child: ValueListenableBuilder<double?>(
                valueListenable: progress,
                builder: (context, value, _) {
                  final pct = value == null
                      ? null
                      : (value * 100).clamp(0, 100).toInt();
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          FileTypeBadge(name: fileName, size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  fileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  pct == null
                                      ? 'Downloading...'
                                      : 'Downloading... $pct%',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: value,
                          minHeight: 6,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: onCancel,
                          child: const Text('Cancel'),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
    );
  }
}

// Forward declaration resolved by the conditional import at the top of this file.
// download_io.dart   exports `_runNativeUrlDownload` for native.
// download_web.dart  exports a no-op for web (never called due to kIsWeb check).