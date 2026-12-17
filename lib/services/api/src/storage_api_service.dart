import 'dart:io' show File;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'api_client.dart';
import 'api_config.dart';
import 'api_constants.dart';
import 'api_exception.dart';
import 'chunked_upload.dart';

/// Result of upload.php (`id, file_name, file_url, file_size, file_type`).
class UploadedFile {
  final int? id;
  final String fileName;
  final String fileUrl; // as returned (relative path)
  final int fileSize;
  final String fileType;
  const UploadedFile({this.id, required this.fileName, required this.fileUrl, required this.fileSize, required this.fileType});

  /// Absolute, displayable URL.
  String get absoluteUrl => ApiConfig.resolveFileUrl(fileUrl);

  factory UploadedFile.fromMap(Map<String, dynamic> m) => UploadedFile(
        id: int.tryParse('${m['id']}'),
        fileName: (m['file_name'] ?? '').toString(),
        fileUrl: (m['file_url'] ?? '').toString(),
        fileSize: int.tryParse('${m['file_size']}') ?? 0,
        fileType: (m['file_type'] ?? '').toString(),
      );
}

/// Replacement for Firebase Storage. upload.php has NO delete endpoint, so
/// there is intentionally no delete method here.
class StorageApiService {
  StorageApiService._();

  // Set once upload.php turns out to have no chunk actions: from then on big
  // files use the normal single upload without probing again.
  static bool _chunkUnsupported = false;

  static Future<UploadedFile> uploadBytes({
    required Uint8List bytes,
    required String fileName,
    required String module,
    void Function(double)? onProgress,
  }) async {
    if (ApiConfig.exceedsUploadLimit(bytes.length)) {
      throw ApiException(ApiConfig.uploadTooLargeMessage(fileName), type: ApiErrorType.validation);
    }
    if (ChunkedUpload.shouldChunk(bytes.length) && !_chunkUnsupported) {
      try {
        final r = (await ChunkedUpload.upload(
          endpoint: ApiEndpoints.upload,
          chunkAction: 'upload_chunk',
          completeAction: 'complete_chunk',
          bytes: bytes,
          fileName: fileName,
          extraFields: {'module': module},
          onProgress: onProgress,
        ))
            .ensureSuccess();
        return UploadedFile.fromMap(r.dataMap);
      } on ChunkedUploadUnsupported {
        _chunkUnsupported = true; // old upload.php: use the normal upload below
      }
    }
    final res = await ApiClient.instance.multipart(
      ApiEndpoints.upload,
      fields: {'module': module},
      files: [ApiUploadFile(field: 'file', fileName: fileName, bytes: bytes)],
      onProgress: onProgress,
    );
    if (!res.status) {
      throw ApiException(res.message.isEmpty ? 'Upload failed' : res.message, type: ApiErrorType.validation);
    }
    return UploadedFile.fromMap(res.dataMap);
  }

  /// Native only (dart:io). On web use [uploadBytes].
  static Future<UploadedFile> uploadFile({
    required File file,
    required String module,
    void Function(double)? onProgress,
  }) async {
    assert(!kIsWeb, 'Use uploadBytes on web');
    final bytes = await file.readAsBytes();
    final name = file.path.split(RegExp(r'[\\/]')).last;
    return uploadBytes(bytes: bytes, fileName: name, module: module, onProgress: onProgress);
  }
}