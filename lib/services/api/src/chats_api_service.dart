import 'dart:convert';
import 'dart:typed_data';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'api_constants.dart';
import 'api_response.dart';
import 'chunked_upload.dart';

/// chats.php – REST only. There is no documented realtime/WebSocket channel,
/// so callers poll `threads` / `messages` (see ChatService).
class ChatsApiService {
  ChatsApiService._();
  static final _c = ApiClient.instance;

  /// Generic POST (body fields exactly as chats.php reads them).
  static Future<ApiResponse> call(String action, [Map<String, dynamic>? body]) =>
      _c.post(ApiEndpoints.chats, action: action, body: body ?? {});

  static Future<ApiResponse> threads() => _c.get(ApiEndpoints.chats, action: 'threads');
  static Future<ApiResponse> groupMembers(String chatUid) =>
      _c.get(ApiEndpoints.chats, action: 'group_members', query: {'chat_uid': chatUid});
  /// Fetches messages; marks unread messages as read only when [markRead] is true.
  static Future<ApiResponse> messages(
    String chatUid, {
    bool markRead = true,
    int beforeId = 0,
    int limit = 300,
  }) =>
      _c.get(
        ApiEndpoints.chats,
        action: 'messages',
        query: {
          'chat_uid': chatUid,
          'mark_read': markRead ? '1' : '0',
          if (beforeId > 0) 'before_id': beforeId.toString(),
          if (limit > 0 && limit != 300) 'limit': limit.toString(),
        },
      );
  static Future<ApiResponse> chatAttachments(String chatUid) =>
      _c.get(ApiEndpoints.chats, action: 'chat_attachments', query: {'chat_uid': chatUid});

  /// Sends text and/or attachments (multipart when [files] is non-empty).
  static Future<ApiResponse> sendMessage({
    required String chatUid,
    String? message,
    int? replyToId,
    String? replyToSnippet,
    List<Map<String, dynamic>> mentions = const [],
    List<ApiUploadFile> files = const [],
    // Files already uploaded in chunks (see [uploadAttachmentChunked]).
    List<Map<String, dynamic>> uploadedAttachments = const [],
    void Function(double progress)? onProgress,
  }) {
    final fields = {
      'chat_uid': chatUid,
      if (message != null) 'message': message,
      if (replyToId != null) 'reply_to_id': replyToId,
      if (replyToSnippet != null) 'reply_to_snippet': replyToSnippet,
      // @mentions travel as a JSON string (works for JSON and multipart).
      if (mentions.isNotEmpty) 'mentions': jsonEncode(mentions),
      if (uploadedAttachments.isNotEmpty)
        'uploaded_attachments': jsonEncode(uploadedAttachments),
    };
    for (final f in files) {
      if (ApiConfig.exceedsUploadLimit(f.bytes.length)) {
        throw ApiException(ApiConfig.uploadTooLargeMessage(f.fileName), type: ApiErrorType.validation);
      }
    }
    if (files.isEmpty) return _c.post(ApiEndpoints.chats, action: 'send_message', body: fields);
    return _c.multipart(
      ApiEndpoints.chats,
      action: 'send_message',
      fields: fields,
      files: files
          .map((f) => ApiUploadFile(field: 'attachments[]', fileName: f.fileName, bytes: f.bytes))
          .toList(),
      onProgress: onProgress,
    );
  }

  /// Big file → chunks sent in parallel, stitched on the server
  /// (chats.php `upload_chat_attachment_chunk` / `complete_chat_attachment_chunk`).
  /// Returns the stored attachment map to pass as `uploadedAttachments`.
  static Future<Map<String, dynamic>> uploadAttachmentChunked({
    required Uint8List bytes,
    required String fileName,
    void Function(double progress)? onProgress,
  }) async {
    if (ApiConfig.exceedsUploadLimit(bytes.length)) {
      throw ApiException(ApiConfig.uploadTooLargeMessage(fileName), type: ApiErrorType.validation);
    }
    try {
      final res = (await ChunkedUpload.upload(
        endpoint: ApiEndpoints.chats,
        chunkAction: 'upload_chat_attachment_chunk',
        completeAction: 'complete_chat_attachment_chunk',
        bytes: bytes,
        fileName: fileName,
        onProgress: onProgress,
      ))
          .ensureSuccess();
      final att = res.dataMap['attachment'];
      if (att is! Map) {
        throw const ApiException('Upload failed', type: ApiErrorType.validation);
      }
      return Map<String, dynamic>.from(att);
    } on ChunkedUploadUnsupported catch (e) {
      throw ApiException(e.message, type: ApiErrorType.validation);
    }
  }
}