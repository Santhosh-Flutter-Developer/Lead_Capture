import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '/models/models.dart';
import '/views/views.dart';
import 'file_visuals.dart';
import 'routes.dart';

/// Opens/previews an already-saved attachment. This should only ever be
/// wired up for attachments that already exist on the server (i.e. after a
/// save) - files a user has just picked but not yet uploaded should not be
/// tappable at all.
///
/// Every file type now gets an in-app preview (on web and native alike):
///  * images  -> full-screen gallery (pinch to zoom, swipe, download)
///  * video   -> video player
///  * audio   -> audio player
///  * PDF, text / SQL / JSON / CSV / logs -> [FilePreviewPage] viewer
///  * Word / Excel / PowerPoint / ZIP / APK / anything else -> [FilePreviewPage]
///    details card (proper icon, size, Download button). These have no
///    reliable in-app or browser viewer, so we no longer auto-download them
///    the moment they are tapped.
///
/// Each viewer has its own Download button.
Future<void> previewAttachment(BuildContext context, FileModel file) async {
  if (file.url.isEmpty) {
    FlushBar.show(context, 'File URL is unavailable', isSuccess: false);
    return;
  }

  final kind = fileKindOf(
    name: file.name,
    extension: file.extension,
    mime: file.mimeType,
  );

  switch (kind) {
    case FileKind.image:
      Navigate.route(context, GalleryScreen(images: [file], initialIndex: 0));
      return;
    case FileKind.video:
      Navigate.route(context, VideoPlay(file: file));
      return;
    case FileKind.audio:
      Navigate.route(context, AudioPlay(file: file));
      return;
    default:
      Navigate.route(context, FilePreviewPage(file: file));
      return;
  }
}

/// Opens the attachment's raw URL in the browser (web) or the platform's
/// default external app (native).
Future<void> openAttachmentExternally(
  BuildContext context,
  FileModel file,
) async {
  if (file.url.isEmpty) {
    FlushBar.show(context, 'File URL is unavailable', isSuccess: false);
    return;
  }
  final uri = Uri.tryParse(file.url);
  final launched =
      uri != null &&
      await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!launched && context.mounted) {
    FlushBar.show(context, 'Could not open file', isSuccess: false);
  }
}