import 'package:file_picker/file_picker.dart' show PlatformFile;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, XFile;
import 'package:shared_preferences/shared_preferences.dart';
import '/services/services.dart';
import '/views/screens/chat/messages/src/chat_messages.dart';

/// Android may close the app's activity while the camera or a file app is in
/// front (low memory / battery saver). The app then restarts on the dashboard.
/// This remembers which chat was attaching, reopens it after the restart and
/// hands the camera photo / video back to the message box to be sent.
class AttachRecovery {
  AttachRecovery._();

  static const _key = 'lc_pending_attach';
  static const _maxAge = Duration(minutes: 10);

  static String? _chatId;
  static List<PlatformFile> _files = [];

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Call just before opening the camera / picker.
  /// [source] is `photo`, `video` or `files`.
  static Future<void> begin(String chatId, String source) async {
    if (!_isAndroid) return;
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList(_key, [
      chatId,
      source,
      '${DateTime.now().millisecondsSinceEpoch}',
      await Spdb.getUid() ?? '',
    ]);
  }

  /// Call when the camera / picker returns normally.
  static Future<void> end() async {
    if (!_isAndroid) return;
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_key);
  }

  /// Camera files waiting for this chat (returned only once).
  static List<PlatformFile> take(String chatId) {
    if (_chatId != chatId) return const [];
    final files = _files;
    _chatId = null;
    _files = [];
    return files;
  }

  /// Call once when the phone's main screen starts.
  static Future<void> resume(BuildContext context) async {
    if (!_isAndroid) return;
    try {
      final sp = await SharedPreferences.getInstance();
      final data = sp.getStringList(_key);
      if (data == null) return;
      await sp.remove(_key);

      final uid = await Spdb.getUid() ?? '';
      final age =
          DateTime.now().millisecondsSinceEpoch - (int.tryParse(data[2]) ?? 0);
      if (uid.isEmpty || data[3] != uid || age > _maxAge.inMilliseconds) return;

      final chatId = data[0];
      final source = data[1];
      final files = <PlatformFile>[];
      if (source != 'files') {
        final lost = await ImagePicker().retrieveLostData();
        for (final XFile x in lost.files ?? const <XFile>[]) {
          final ext = x.path.split('.').last.toLowerCase();
          files.add(
            PlatformFile(
              name: '${source}_${DateTime.now().millisecondsSinceEpoch}.$ext',
              size: await x.length(),
              path: x.path,
            ),
          );
        }
      }

      final chat = await ChatService.getChat(uid: chatId);
      if (chat == null || !context.mounted) return;
      _chatId = chatId;
      _files = files;

      Navigator.of(context).push(
        CupertinoPageRoute(
          builder: (_) => ChatMessages(
            chat: chat,
            currentUser: uid,
            opponentUid: chat.participants.firstWhere(
              (id) => id != uid,
              orElse: () => '',
            ),
            onOpenChat: null,
          ),
        ),
      );
    } catch (e, st) {
      await ErrorService.recordError(e, st);
    }
  }
}