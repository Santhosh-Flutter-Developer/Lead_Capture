import 'dart:convert';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'api_constants.dart';
import 'api_response.dart';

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
    void Function(double progress)? onProgress,
  }) {
    final fields = {
      'chat_uid': chatUid,
      if (message != null) 'message': message,
      if (replyToId != null) 'reply_to_id': replyToId,
      if (replyToSnippet != null) 'reply_to_snippet': replyToSnippet,
      // @mentions travel as a JSON string (works for JSON and multipart).
      if (mentions.isNotEmpty) 'mentions': jsonEncode(mentions),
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
}