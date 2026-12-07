// download_web.dart — web browser download implementation
// Only compiled on web (conditional import in download.dart).
// Uses dart:html Blob + <a download> click to push bytes to the browser.
import 'dart:async';
import 'dart:typed_data';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

/// Triggers a browser file download of [bytes] with the given [fileName].
/// Returns [fileName] as the pseudo-path (browsers have no real filesystem path).
Future<String> saveFileToDownloads(Uint8List bytes, {String? fileName}) async {
  final name = (fileName == null || fileName.isEmpty) ? 'download' : fileName;
  final blob = html.Blob([bytes]);
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..setAttribute('download', name)
    ..style.display = 'none';
  html.document.body!.append(anchor);
  anchor.click();
  anchor.remove();
  // Do NOT revoke the blob URL right away: the browser reads the blob
  // asynchronously after the click, and revoking it immediately made larger
  // downloads stall at "0 B/s" and end up "Canceled". Give it time first.
  Timer(const Duration(minutes: 2), () => html.Url.revokeObjectUrl(url));
  return name;
}

/// No-op on web — _NativeUrlDownloader.run() is never called because
/// download.dart checks kIsWeb before calling it.
Future<void> runNativeUrlDownload(
  dynamic context,
  String url,
  String? name, {
  dynamic cancelToken,
  void Function(double?)? onProgress,
}) async {
  throw UnsupportedError('_runNativeUrlDownload must not be called on web.');
}