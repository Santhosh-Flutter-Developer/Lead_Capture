import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

/// Broad kind of a file, used to pick the icon / colour / preview style.
enum FileKind {
  image,
  video,
  audio,
  pdf,
  word,
  excel,
  powerpoint,
  archive,
  text,
  code,
  database,
  apk,
  other,
}

// svg / heic are not drawn by the image viewer, so they are NOT listed here
// (svg opens as text, heic falls back to the download card).
const Set<String> _imageExt = {
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'tif', 'tiff',
};
const Set<String> _videoExt = {'mp4', 'mov', 'avi', 'mkv', 'webm', 'm4v', '3gp'};
const Set<String> _audioExt = {'mp3', 'wav', 'aac', 'm4a', 'ogg', 'opus', 'wma'};
const Set<String> _wordExt = {'doc', 'docx', 'rtf', 'odt', 'dot', 'dotx'};
const Set<String> _excelExt = {'xls', 'xlsx', 'xlsm', 'csv', 'ods', 'tsv'};
const Set<String> _pptExt = {'ppt', 'pptx', 'pps', 'ppsx', 'odp'};
const Set<String> _archiveExt = {'zip', 'rar', '7z', 'tar', 'gz', 'tgz', 'bz2'};
const Set<String> _textExt = {'txt', 'md', 'log', 'ini', 'cfg', 'conf', 'env'};
const Set<String> _codeExt = {
  'json', 'xml', 'svg', 'html', 'htm', 'css', 'js', 'ts', 'dart', 'php', 'py',
  'java', 'kt', 'yaml', 'yml', 'sh', 'bat', 'c', 'cpp', 'cs', 'go', 'rb',
};
const Set<String> _dbExt = {'sql', 'db', 'sqlite', 'bak'};

/// Lower-case extension without the dot, taken from [extension] when given,
/// otherwise from the file [name].
String fileExtensionOf({String? name, String? extension}) {
  var e = (extension ?? '').trim().toLowerCase();
  if (e.startsWith('.')) e = e.substring(1);
  if (e.isEmpty && name != null && name.isNotEmpty) {
    e = path.extension(name).toLowerCase();
    if (e.startsWith('.')) e = e.substring(1);
  }
  return e;
}

/// Works out what kind of file this is. The extension wins; the MIME type is
/// only the fallback (pasted images, for example, can arrive with a generic
/// MIME type and used to be listed as plain documents).
FileKind fileKindOf({String? name, String? extension, String? mime}) {
  final e = fileExtensionOf(name: name, extension: extension);
  if (_imageExt.contains(e)) return FileKind.image;
  if (_videoExt.contains(e)) return FileKind.video;
  if (_audioExt.contains(e)) return FileKind.audio;
  if (e == 'pdf') return FileKind.pdf;
  if (_wordExt.contains(e)) return FileKind.word;
  if (_excelExt.contains(e)) return FileKind.excel;
  if (_pptExt.contains(e)) return FileKind.powerpoint;
  if (_archiveExt.contains(e)) return FileKind.archive;
  if (_dbExt.contains(e)) return FileKind.database;
  if (_codeExt.contains(e)) return FileKind.code;
  if (_textExt.contains(e)) return FileKind.text;
  if (e == 'apk') return FileKind.apk;

  final m = (mime ?? '').toLowerCase();
  if (m.startsWith('image/')) return FileKind.image;
  if (m.startsWith('video/')) return FileKind.video;
  if (m.startsWith('audio/')) return FileKind.audio;
  if (m == 'application/pdf') return FileKind.pdf;
  if (m.startsWith('text/')) return FileKind.text;
  if (m == 'application/json' || m == 'application/xml') return FileKind.code;
  return FileKind.other;
}

/// Kinds the in-app preview can show as text.
bool isTextPreviewable(FileKind k) =>
    k == FileKind.text || k == FileKind.code || k == FileKind.database;

IconData fileKindIcon(FileKind k) {
  switch (k) {
    case FileKind.image:
      return Icons.image_rounded;
    case FileKind.video:
      return Icons.video_file_rounded;
    case FileKind.audio:
      return Icons.audio_file_rounded;
    case FileKind.pdf:
      return Icons.picture_as_pdf_rounded;
    case FileKind.word:
      return Icons.description_rounded;
    case FileKind.excel:
      return Icons.table_chart_rounded;
    case FileKind.powerpoint:
      return Icons.slideshow_rounded;
    case FileKind.archive:
      return Icons.folder_zip_rounded;
    case FileKind.text:
      return Icons.text_snippet_rounded;
    case FileKind.code:
      return Icons.code_rounded;
    case FileKind.database:
      return Icons.storage_rounded;
    case FileKind.apk:
      return Icons.android_rounded;
    case FileKind.other:
      return Icons.insert_drive_file_rounded;
  }
}

Color fileKindColor(FileKind k) {
  switch (k) {
    case FileKind.image:
      return const Color(0xFF8E24AA);
    case FileKind.video:
      return const Color(0xFFD81B60);
    case FileKind.audio:
      return const Color(0xFF00897B);
    case FileKind.pdf:
      return const Color(0xFFE53935);
    case FileKind.word:
      return const Color(0xFF2B579A);
    case FileKind.excel:
      return const Color(0xFF217346);
    case FileKind.powerpoint:
      return const Color(0xFFD24726);
    case FileKind.archive:
      return const Color(0xFFF9A825);
    case FileKind.text:
      return const Color(0xFF546E7A);
    case FileKind.code:
      return const Color(0xFF3949AB);
    case FileKind.database:
      return const Color(0xFF00838F);
    case FileKind.apk:
      return const Color(0xFF2E9E5B);
    case FileKind.other:
      return const Color(0xFF607D8B);
  }
}

/// Human readable label, e.g. "PDF document".
String fileKindLabel(FileKind k, String ext) {
  switch (k) {
    case FileKind.image:
      return 'Image';
    case FileKind.video:
      return 'Video';
    case FileKind.audio:
      return 'Audio';
    case FileKind.pdf:
      return 'PDF document';
    case FileKind.word:
      return 'Word document';
    case FileKind.excel:
      return ext == 'csv' ? 'CSV file' : 'Excel spreadsheet';
    case FileKind.powerpoint:
      return 'PowerPoint presentation';
    case FileKind.archive:
      return 'Compressed archive';
    case FileKind.text:
      return 'Text file';
    case FileKind.code:
      return 'Code / data file';
    case FileKind.database:
      return 'Database / SQL file';
    case FileKind.apk:
      return 'Android package';
    case FileKind.other:
      return ext.isEmpty ? 'File' : '${ext.toUpperCase()} file';
  }
}

/// Formats a size given in BYTES ("812 B", "41.4 KB", "3.2 MB").
/// The chat attachment list used to print the raw byte count followed by
/// "KB" (e.g. "41357 KB"), which was wrong by a factor of 1024.
String formatFileSize(num bytes) {
  if (bytes <= 0) return '';
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(2)} GB';
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  if (bytes >= kb) {
    final v = bytes / kb;
    return '${v.toStringAsFixed(v < 100 ? 1 : 0)} KB';
  }
  return '${bytes.toInt()} B';
}

/// Rounded square with the file-type icon on a tinted background.
class FileTypeBadge extends StatelessWidget {
  final String? name;
  final String? extension;
  final String? mime;
  final double size;

  const FileTypeBadge({
    super.key,
    this.name,
    this.extension,
    this.mime,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    final kind = fileKindOf(name: name, extension: extension, mime: mime);
    final color = fileKindColor(kind);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Icon(fileKindIcon(kind), color: color, size: size * 0.54),
    );
  }
}