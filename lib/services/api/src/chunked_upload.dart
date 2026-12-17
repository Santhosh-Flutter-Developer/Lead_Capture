import 'dart:math';
import 'dart:typed_data';

import 'api_client.dart';
import 'api_exception.dart';
import 'api_response.dart';

/// The server rejected the very first chunk (e.g. the endpoint has no
/// chunk support yet). Callers may fall back to a normal single upload.
class ChunkedUploadUnsupported implements Exception {
  final String message;
  const ChunkedUploadUnsupported(this.message);
  @override
  String toString() => message;
}

/// Fast upload of big files: the file is cut into [chunkSize] pieces which
/// are sent in parallel (each piece is a small, quick request, retried on
/// its own if it fails) and then stitched together on the server.
///
/// Server contract (same as chats.php `upload_chat_attachment_chunk` /
/// `complete_chat_attachment_chunk`):
///   chunk    POST multipart: upload_id, chunk_index, total_chunks,
///            file_name (+ [extraFields]) and the piece in field `chunk`
///   complete POST: upload_id, total_chunks, file_name (+ [extraFields])
class ChunkedUpload {
  ChunkedUpload._();

  /// Files bigger than this use chunked upload.
  static const int threshold = 8 * 1024 * 1024;
  static const int chunkSize = 5 * 1024 * 1024;
  static const int parallel = 3;
  static const int _attempts = 3;

  static bool shouldChunk(int bytes) => bytes > threshold;

  static String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(1 << 30)}';

  static Future<ApiResponse> upload({
    required String endpoint,
    required String chunkAction,
    required String completeAction,
    required Uint8List bytes,
    required String fileName,
    Map<String, dynamic> extraFields = const {},
    void Function(double progress)? onProgress,
  }) async {
    final total = max(1, (bytes.length / chunkSize).ceil());
    final uploadId = _newId();
    final sent = List<int>.filled(total, 0); // bytes sent per chunk

    void report() {
      if (onProgress == null) return;
      final done = sent.fold<int>(0, (a, b) => a + b);
      // last 2% is the server assembling the file / storing it.
      onProgress((done / bytes.length) * 0.98);
    }

    Future<ApiResponse> sendChunk(int i) async {
      final start = i * chunkSize;
      final end = min(start + chunkSize, bytes.length);
      final piece = Uint8List.sublistView(bytes, start, end);
      Object? lastError;
      for (var attempt = 1; attempt <= _attempts; attempt++) {
        try {
          final res = await ApiClient.instance.multipart(
            endpoint,
            action: chunkAction,
            fields: {
              'upload_id': uploadId,
              'chunk_index': i,
              'total_chunks': total,
              'file_name': fileName,
              ...extraFields,
            },
            files: [ApiUploadFile(field: 'chunk', fileName: '$fileName.part', bytes: piece)],
            onProgress: (p) {
              sent[i] = (p.clamp(0.0, 1.0) * piece.length).round();
              report();
            },
          );
          sent[i] = piece.length;
          report();
          return res;
        } catch (e) {
          lastError = e;
          sent[i] = 0;
          if (attempt < _attempts) {
            await Future<void>.delayed(Duration(milliseconds: 600 * attempt));
          }
        }
      }
      throw lastError ?? const ApiException('Upload failed', type: ApiErrorType.network);
    }

    onProgress?.call(0);

    // Chunk 0 first: tells us whether the server supports chunking at all.
    final first = await sendChunk(0);
    if (!first.status) {
      throw ChunkedUploadUnsupported(
        first.message.isEmpty ? 'Chunk upload failed' : first.message,
      );
    }

    // Remaining chunks: [parallel] workers pulling the next index.
    var next = 1;
    Object? failure;
    Future<void> worker() async {
      while (failure == null) {
        final i = next++;
        if (i >= total) return;
        try {
          final res = await sendChunk(i);
          if (!res.status) {
            failure = ApiException(
              res.message.isEmpty ? 'Chunk ${i + 1} failed' : res.message,
              type: ApiErrorType.validation,
            );
          }
        } catch (e) {
          failure = e;
        }
      }
    }

    await Future.wait(List.generate(min(parallel, max(total - 1, 0)), (_) => worker()));
    if (failure != null) throw failure!;

    final done = await ApiClient.instance.multipart(
      endpoint,
      action: completeAction,
      fields: {
        'upload_id': uploadId,
        'total_chunks': total,
        'file_name': fileName,
        ...extraFields,
      },
    );
    onProgress?.call(1.0);
    return done;
  }
}