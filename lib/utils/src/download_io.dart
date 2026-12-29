// download_io.dart — native filesystem implementation
// Only compiled on non-web (conditional import in download.dart).
// Freely uses dart:io since web never loads this file.
import '/utils/src/server_clock.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:downloadsfolder/downloadsfolder.dart';
import 'package:flutter/material.dart';
import 'package:leadcapture/models/src/download_model.dart';
import 'package:open_file/open_file.dart' as open_file;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';
import '/services/services.dart' show ErrorService, Spdb, DownloadHistoryStore;
import '/theme/theme.dart';
import '/views/views.dart';
import '/utils/utils.dart';

/// Android 9 and older still need the runtime storage permission to write to
/// the public Downloads folder. Android 10+ uses MediaStore (no permission).
Future<void> _ensureLegacyStoragePermission() async {
  if (!Platform.isAndroid) return;
  try {
    final info = await DeviceInfoPlugin().androidInfo;
    if (info.version.sdkInt < 29) {
      await Permission.storage.request();
    }
  } catch (e) {
    debugPrint('storage permission check failed: $e');
  }
}

/// Copies [filePath] into the phone's public "Download" folder so the user
/// can find it in the Files / Downloads app. Returns false (never throws) if
/// that is not possible - the app copy is still usable.
Future<bool> _copyToAndroidDownloads(String filePath, String fileName) async {
  if (!Platform.isAndroid) return false;
  try {
    await _ensureLegacyStoragePermission();
    return (await copyFileIntoDownloadFolder(filePath, fileName)) ?? false;
  } catch (e) {
    debugPrint('copy to public Downloads failed: $e');
    return false;
  }
}

/// Saves [bytes] to the platform Downloads folder and returns the file path.
Future<String> saveFileToDownloads(Uint8List bytes, {String? fileName}) async {
  Directory? dir;

  if (Platform.isAndroid) {
    final baseDir = await getExternalStorageDirectory();
    if (baseDir == null) throw Exception('Could not get external storage directory.');
    dir = Directory('${baseDir.path}/Download');
    if (!await dir.exists()) await dir.create(recursive: true);
  } else if (Platform.isIOS) {
    dir = await getApplicationDocumentsDirectory();
  } else if (Platform.isWindows) {
    dir = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  } else if (Platform.isMacOS || Platform.isLinux) {
    final downloads = await getDownloadsDirectory();
    if (downloads != null) {
      dir = downloads;
    } else {
      final home = Platform.environment['HOME'];
      dir = home != null
          ? Directory('$home/Downloads')
          : await getApplicationDocumentsDirectory();
    }
  } else {
    dir = await getApplicationDocumentsDirectory();
  }

  if (!await dir.exists()) await dir.create(recursive: true);

  final safeFileName =
      (fileName == null || fileName.isEmpty) ? const Uuid().v4() : fileName;
  final file = File('${dir.path}/$safeFileName');
  await file.writeAsBytes(bytes, flush: true);

  // Android: also publish to the public Downloads folder (visible to the user).
  if (Platform.isAndroid) {
    await _copyToAndroidDownloads(file.path, safeFileName);
  }
  return file.path;
}

/// Returns a path inside [dir] that does not exist yet ("a.m4a",
/// "a (1).m4a", ...). Overwriting a file that is still open in a player
/// fails on Windows (file locked), which broke the second download.
Future<String> _uniquePath(String dir, String fileName) async {
  var candidate = path.join(dir, fileName);
  if (!await File(candidate).exists()) return candidate;
  final ext = path.extension(fileName);
  final stem = path.basenameWithoutExtension(fileName);
  for (var i = 1; i < 200; i++) {
    candidate = path.join(dir, '$stem ($i)$ext');
    if (!await File(candidate).exists()) return candidate;
  }
  return path.join(
    dir,
    '${stem}_${DateTime.now().millisecondsSinceEpoch}$ext',
  );
}

/// Best-effort history entry (never fails the download).
Future<void> _logNativeDownload({
  required String fileName,
  required String filePath,
  required String url,
  required int fileSize,
  required bool ok,
}) async {
  try {
    await DownloadHistoryStore.add(
      DownloadHistoryModel(
        fileName: fileName,
        filePath: filePath,
        url: url,
        fileSize: fileSize,
        downloadedAt: ServerClock.now(),
        isSuccess: ok,
        userId: await Spdb.getUid() ?? '',
      ),
    );
  } catch (e) {
    debugPrint('download_history not saved: $e');
  }
}

/// Opens a finished download. On Windows a file type with no registered app
/// (.sql, .log, .apk ...) used to end with an error toast right after
/// "Download Completed"; now Explorer opens with the file selected instead.
Future<void> _openDownloaded(String filePath, BuildContext context) async {
  if (Platform.isWindows) {
    try {
      final r = await open_file.OpenFile.open(filePath);
      if (r.type == open_file.ResultType.done) return;
    } catch (e) {
      debugPrint('OpenFile failed: $e');
    }
    try {
      await Process.run('explorer.exe', ['/select,$filePath']);
    } catch (e) {
      debugPrint('explorer failed: $e');
    }
    return;
  }
  if (context.mounted) openfile(filePath, context);
}

/// Performs an HTTP download, saves to filesystem, opens the file.
/// Called only from _NativeUrlDownloader.run() under !kIsWeb.
///
/// Order of attempts: the file URL directly, then the authenticated
/// `download.php` proxy. The progress overlay is removed exactly once on
/// EVERY path.
Future<void> runNativeUrlDownload(
  BuildContext context,
  String url,
  String? name, {
  CancelToken? cancelToken,
  void Function(double?)? onProgress,
}) async {
  final String fileName = deriveDownloadFileName(name, url);
  final ValueNotifier<int> progress = ValueNotifier<int>(0);

  OverlayEntry? overlayEntry;
  bool removed = false;
  void removeEntry() {
    if (overlayEntry != null && !removed) {
      removed = true;
      overlayEntry!.remove();
    }
  }

  String? savePath;
  try {
    // The caller (Download.downloadWithLoading) already shows a progress
    // dialog when it passes onProgress; only show our own pill otherwise.
    final overlayState = Overlay.maybeOf(context, rootOverlay: true);
    if (overlayState != null && onProgress == null) {
      overlayEntry = OverlayEntry(
        builder: (context) => Positioned(
          bottom: 80,
          left: 0,
          right: 0,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ValueListenableBuilder<int>(
              valueListenable: progress,
              builder: (_, value, _) => _NativeProgressWidget(progress: value),
            ),
          ),
        ),
      );
      overlayState.insert(overlayEntry);
    }

    Directory directory = await getApplicationDocumentsDirectory();
    if (Platform.isWindows) {
      directory = await getDownloadsDirectory() ?? directory;
    }
    if (!await directory.exists()) await directory.create(recursive: true);
    savePath = await _uniquePath(directory.path, fileName);

    Object? lastError;
    StackTrace? lastStack;
    var downloaded = false;
    for (final src in await FileFetch.sources(url, name: fileName)) {
      try {
        await FileFetch.newDio().download(
          src.url,
          savePath,
          options: Options(headers: src.headers),
          cancelToken: cancelToken,
          onReceiveProgress: (received, total) {
            if (total > 0) {
              progress.value = (received / total * 100).toInt();
              onProgress?.call(received / total);
            }
          },
        );
        if (await File(savePath).length() == 0) {
          throw Exception('The downloaded file is empty.');
        }
        downloaded = true;
        break;
      } catch (e, st) {
        if (e is DioException && CancelToken.isCancel(e)) rethrow;
        lastError = e;
        lastStack = st;
        debugPrint(
          'download via ${src.isProxy ? 'proxy' : 'direct'} failed: $e',
        );
        try {
          final f = File(savePath);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
    if (!downloaded) {
      Error.throwWithStackTrace(
        lastError ?? Exception('Download failed'),
        lastStack ?? StackTrace.current,
      );
    }

    final fileSize = await File(savePath).length();

    // Android: also put a copy in the public Downloads folder.
    final inPublicDownloads = await _copyToAndroidDownloads(savePath, fileName);
    removeEntry();

    if (context.mounted) {
      FlushBar.show(
        context,
        inPublicDownloads
            ? 'Download Completed - saved in your Downloads folder'
            : 'Download Completed',
        isSuccess: true,
      );
      await _openDownloaded(savePath, context);
    }
    unawaited(_logNativeDownload(
      fileName: fileName,
      filePath: savePath,
      url: url,
      fileSize: fileSize,
      ok: true,
    ));
  } catch (e, st) {
    final cancelled = e is DioException && CancelToken.isCancel(e);
    if (!cancelled) {
      debugPrint("${e.toString()}, ${st.toString()}");
      try {
        await ErrorService.recordError(e, st);
      } catch (_) {}
    }
    // Don't leave a half-written file behind.
    try {
      if (savePath != null) {
        final f = File(savePath);
        if (await f.exists()) await f.delete();
      }
    } catch (_) {}
    removeEntry();
    if (context.mounted) {
      if (cancelled) {
        FlushBar.show(context, 'Download cancelled', isSuccess: false);
      } else {
        FlushBar.show(
          context,
          FileFetch.serverMessage(e) ?? 'Download Failed',
          isSuccess: false,
          error: e,
          stackTrace: st,
        );
      }
    }
    if (!cancelled) {
      unawaited(_logNativeDownload(
        fileName: fileName,
        filePath: '',
        url: url,
        fileSize: 0,
        ok: false,
      ));
    }
  } finally {
    removeEntry();
  }
}

class _NativeProgressWidget extends StatelessWidget {
  final int progress;
  const _NativeProgressWidget({required this.progress});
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