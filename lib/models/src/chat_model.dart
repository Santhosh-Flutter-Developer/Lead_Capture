import '/utils/src/server_clock.dart';
import 'dart:convert';
import '/models/models.dart';

class ChatModel {
  final String? uid;
  final String createdBy;
  final List<String> participants;
  final String participantsKey;
  final String? title;
  final String? description;
  final bool isGroupChat;
  final LastMessageModel? lastMessage;
  final bool isPinned;
  final Map<String, dynamic>? isPinnedBy;
  final bool isFavorite;
  final Map<String, dynamic>? isFavoriteBy;
  final bool isMuted;
  final Map<String, dynamic>? isMutedBy;
  final List<String>? deletedFor;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final Map<String, String>? roles;
  final bool isAnnouncementChannel;

  ChatModel({
    this.uid,
    required this.createdBy,
    required this.participants,
    required this.participantsKey,
    this.title,
    this.description,
    this.isGroupChat = false,
    this.lastMessage,
    required this.isPinned,
    this.isPinnedBy,
    required this.isFavorite,
    this.isFavoriteBy,
    this.isMuted = false,
    this.isMutedBy,
    this.deletedFor,
    this.createdAt,
    this.updatedAt,
    this.roles,
    this.isAnnouncementChannel = false,
  });

  ChatModel copyWith({
    String? uid,
    String? createdBy,
    List<String>? participants,
    String? participantsKey,
    String? title,
    String? description,
    bool? isGroupChat,
    LastMessageModel? lastMessage,
    Map<String, List<String>>? reactions,
    bool? isPinned,
    Map<String, dynamic>? isPinnedBy,
    bool? isFavorite,
    Map<String, dynamic>? isFavoriteBy,
    bool? isMuted,
    Map<String, dynamic>? isMutedBy,
    List<String>? deletedFor,
    DateTime? createdAt,
    DateTime? updatedAt,
    Map<String, String>? roles,
    bool? isAnnouncementChannel,
  }) {
    return ChatModel(
      uid: uid ?? this.uid,
      createdBy: createdBy ?? this.createdBy,
      participants: participants ?? this.participants,
      participantsKey: participantsKey ?? this.participantsKey,
      title: title ?? this.title,
      description: description ?? this.description,
      isGroupChat: isGroupChat ?? this.isGroupChat,
      lastMessage: lastMessage ?? this.lastMessage,
      isPinned: isPinned ?? this.isPinned,
      isPinnedBy: isPinnedBy ?? this.isPinnedBy,
      isFavorite: isFavorite ?? this.isFavorite,
      isFavoriteBy: isFavoriteBy ?? this.isFavoriteBy,
      isMuted: isMuted ?? this.isMuted,
      isMutedBy: isMutedBy ?? this.isMutedBy,
      deletedFor: deletedFor ?? this.deletedFor,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      roles: roles ?? this.roles,
      isAnnouncementChannel:
          isAnnouncementChannel ?? this.isAnnouncementChannel,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'uid': uid,
      'createdBy': createdBy,
      'participants': participants,
      'participantsKey': participantsKey,
      'title': title,
      'description': description,
      'isGroupChat': isGroupChat,
      'lastMessage': lastMessage?.toMap(),
      'isPinned': isPinned,
      'isPinnedBy': isPinnedBy,
      'isFavorite': isFavorite,
      'isFavoriteBy': isFavoriteBy,
      'isMuted': isMuted,
      'isMutedBy': isMutedBy,
      'deletedFor': deletedFor,
      'createdAt': createdAt?.millisecondsSinceEpoch,
      'updatedAt': updatedAt?.millisecondsSinceEpoch,
      'roles': roles,
      'isAnnouncementChannel': isAnnouncementChannel,
    };
  }

  factory ChatModel.fromMap(String uid, Map<String, dynamic> map) {
    return ChatModel(
      uid: uid,
      createdBy: map['createdBy'] is String ? map['createdBy'] as String : '',
      participants: map['participants'] != null && map['participants'] is List
          ? List<String>.from(
              (map['participants'] as List).map((e) => e.toString()),
            )
          : [],
      participantsKey:
          map['participantsKey'] != null && map['participantsKey'] is String
          ? map['participantsKey'] as String
          : '',
      title: map['title'] != null && map['title'] is String
          ? map['title'] as String
          : null,
      description: map['description'] != null && map['description'] is String
          ? map['description'] as String
          : null,
      isGroupChat: map['isGroupChat'] is bool
          ? map['isGroupChat'] as bool
          : false,
      lastMessage:
          map['lastMessage'] != null &&
              map['lastMessage'] is Map<String, dynamic>
          ? LastMessageModel.fromMap(map['lastMessage'] as Map<String, dynamic>)
          : null,
      isPinned: map['isPinned'] != null ? map['isPinned'] as bool : false,
      isPinnedBy: map['isPinnedBy'] != null
          ? Map<String, dynamic>.from(map['isPinnedBy'])
          : {},
      isFavorite: map['isFavorite'] != null ? map['isFavorite'] as bool : false,
      isFavoriteBy: map['isFavoriteBy'] != null
          ? Map<String, dynamic>.from(map['isFavoriteBy'])
          : {},
      isMuted: map['isMuted'] != null ? map['isMuted'] as bool : false,
      isMutedBy: map['isMutedBy'] != null
          ? Map<String, dynamic>.from(map['isMutedBy'])
          : {},
      deletedFor: map['deletedFor'] != null
          ? List<String>.from(map['deletedFor'])
          : [],
      createdAt: map['createdAt'] is int
          ? DateTime.fromMillisecondsSinceEpoch(map['createdAt'] as int)
          : null,
      updatedAt: map['updatedAt'] is int
          ? DateTime.fromMillisecondsSinceEpoch(map['updatedAt'] as int)
          : null,
      roles: map['roles'] != null
          ? Map<String, String>.from(
              (map['roles'] as Map).map(
                (k, v) => MapEntry(k.toString(), v.toString()),
              ),
            )
          : null,
      isAnnouncementChannel: map['isAnnouncementChannel'] is bool
          ? map['isAnnouncementChannel'] as bool
          : false,
    );
  }

  String getUserRole(String userId) {
    if (roles != null && roles!.containsKey(userId)) {
      return roles![userId]!;
    }
    return userId == createdBy ? 'owner' : 'member';
  }

  bool canPostMessage(String userId) {
    if (!isAnnouncementChannel) return true;
    final role = getUserRole(userId);
    return role == 'owner' || role == 'admin';
  }

  String toJson() => json.encode(toMap());

  factory ChatModel.fromJson(String uid, String source) =>
      ChatModel.fromMap(uid, json.decode(source) as Map<String, dynamic>);

  bool isFavoriteForUser(String uid) {
    return isFavoriteBy?[uid] ?? isFavorite;
  }

  bool isPinnedForUser(String uid) {
    return isPinnedBy?[uid] == true;
  }

  bool isMutedForUser(String uid) {
    return isMutedBy?[uid] ?? isMuted;
  }

  bool isDeletedForUser(String uid) {
    return deletedFor?.contains(uid) ?? false;
  }

  @override
  String toString() {
    return 'ChatModel(uid: $uid, createdBy: $createdBy, participants: $participants, title: $title, description: $description, isGroupChat: $isGroupChat, lastMessage: $lastMessage, createdAt: $createdAt, updatedAt: $updatedAt)';
  }
}

class MessagesModel {
  final String? uid;
  final String chatId;
  final String senderId;
  final String? senderName;
  String message;
  final List<String> receiverId;
  final List<FileModel> attachments;
  final bool edited;
  final List<MessagesEditHistory> editHistory;
  final String? replyFor;
  final String? replyForMessageId;
  final String? forwardFrom;
  final String? forwardFromMessageId;
  final String? forwardFromChatId;
  final List<String> seenBy;
  final Map<String, List<String>> reactions;
  final List<String> deletedFor;
  final bool isPinned;
  final DateTime? pinnedTimeStamp;
  final List<MentionModel>? mentions;
  final DateTime timestamp;
  final List<String> searchKeywords;
  final String? threadId;

  /// Tick state of MY message, from the API: 'sent' | 'delivered' | 'read'
  /// ('' = unknown, e.g. message of someone else / older API).
  final String deliveryStatus;
  final int deliveredCount;
  final int readCount;
  final int recipientCount;

  MessagesModel({
    this.uid,
    required this.chatId,
    required this.senderId,
    this.senderName,
    required this.receiverId,
    required this.message,
    this.attachments = const [],
    this.edited = false,
    this.editHistory = const [],
    this.replyFor,
    this.replyForMessageId,
    this.forwardFrom,
    this.forwardFromMessageId,
    this.forwardFromChatId,
    this.seenBy = const [],
    this.reactions = const {},
    this.deletedFor = const [],
    this.isPinned = false,
    this.pinnedTimeStamp,
    this.mentions,
    DateTime? timestamp,
    this.searchKeywords = const [],
    this.threadId,
    this.deliveryStatus = '',
    this.deliveredCount = 0,
    this.readCount = 0,
    this.recipientCount = 0,
  }) : timestamp = timestamp ?? ServerClock.now();

  /// 0 = sent (single grey tick), 1 = delivered (double grey tick),
  /// 2 = read by everyone (double blue tick). Never goes backwards: the API
  /// status and the read list are combined, the higher one wins.
  int get tickLevel {
    var level = switch (deliveryStatus) {
      'read' => 2,
      'delivered' => 1,
      _ => 0,
    };
    final others =
        seenBy.where((u) => u.isNotEmpty && u != senderId).toSet().length;
    if (others > 0) {
      final seenLevel =
          (recipientCount == 0 || others >= recipientCount) ? 2 : 1;
      if (seenLevel > level) level = seenLevel;
    }
    return level;
  }

  Map<String, dynamic> toMap() {
    return {
      'chatId': chatId,
      'senderId': senderId,
      'senderName': senderName,
      'receiverId': receiverId,
      'message': message,
      'attachments': attachments.map((x) => x.toMap()).toList(),
      'edited': edited,
      'editHistory': editHistory.map((x) => x.toMap()).toList(),
      'replyFor': replyFor,
      'replyForMessageId': replyForMessageId,
      'forwardFrom': forwardFrom,
      'forwardFromMessageId': forwardFromMessageId,
      'forwardFromChatId': forwardFromChatId,
      'seenBy': seenBy,
      'reactions': reactions,
      'deletedFor': deletedFor,
      'isPinned': isPinned,
      'pinnedTimeStamp': pinnedTimeStamp?.millisecondsSinceEpoch,
      'mentions': mentions?.map((e) => e.toMap()).toList(),
      'timestamp': timestamp.millisecondsSinceEpoch,
      'searchKeywords': [
        ...buildSearchKeywords(message),
        ...attachments.expand((f) => buildSearchKeywords(f.name)),
      ],
      'threadId': threadId,
    };
  }

  factory MessagesModel.fromMap(String id, Map<String, dynamic> map) {
    return MessagesModel(
      uid: id,
      chatId: map['chatId'],
      senderId: map['senderId'],
      senderName: map['senderName'],
      receiverId: List<String>.from(map['receiverId'] ?? []),
      message: map['message'],
      attachments: (map['attachments'] as List? ?? [])
          .map((e) => FileModel.fromMap(e))
          .toList(),
      edited: map['edited'] ?? false,
      replyFor: map['replyFor'],
      replyForMessageId: map['replyForMessageId'],
      forwardFrom: map['forwardFrom'],
      forwardFromMessageId: map['forwardFromMessageId'],
      forwardFromChatId: map['forwardFromChatId'],
      seenBy: List<String>.from(map['seenBy'] ?? []),
      reactions: map['reactions'] != null
          ? Map<String, List<String>>.from(
              (map['reactions'] as Map).map(
                (k, v) => MapEntry(k, List<String>.from(v)),
              ),
            )
          : {},
      deletedFor: List<String>.from(map['deletedFor'] ?? []),
      isPinned: map['isPinned'] ?? false,
      mentions: (map['mentions'] as List?)
          ?.map((e) => MentionModel.fromMap(e))
          .toList(),
      pinnedTimeStamp: map['pinnedTimeStamp'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['pinnedTimeStamp'])
          : null,
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        map['timestamp'] ?? ServerClock.now().millisecondsSinceEpoch,
      ),
      threadId: map['threadId'],
    );
  }
}

class LastMessageModel {
  final String senderId;
  final String? messageId;
  final String message;
  final String? type;
  final DateTime? timestamp;
  final List<FileModel>? attachments;
  LastMessageModel({
    required this.senderId,
    this.messageId,
    required this.message,
    this.type,
    this.timestamp,
    this.attachments,
  });

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'senderId': senderId,
      'messageId': messageId,
      'message': message,
      'type': type,
      'timestamp': ServerClock.now().millisecondsSinceEpoch,
      'attachments': attachments?.map((x) => x.toMap()).toList(),
    };
  }

  factory LastMessageModel.fromMap(Map<String, dynamic> map) {
    return LastMessageModel(
      senderId: map['senderId'] as String,
      messageId: map['messageId'] as String?,
      message: map['message'] as String,
      type: map['type'] as String?,
      timestamp: map['timestamp'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int)
          : null,
      attachments: map['attachments'] != null
          ? (map['attachments'] as List)
              .map((e) => FileModel.fromMap(e))
              .toList()
          : null,
    );
  }

  factory LastMessageModel.empty() {
    return LastMessageModel(senderId: '', message: '');
  }
}

class MessagesEditHistory {
  final String message;
  final DateTime? timestamp;
  MessagesEditHistory({required this.message, this.timestamp});

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'message': message,
      'timestamp': ServerClock.now().millisecondsSinceEpoch,
    };
  }

  factory MessagesEditHistory.fromMap(Map<String, dynamic> map) {
    return MessagesEditHistory(
      message: map['message'] as String,
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int),
    );
  }
}

List<String> buildSearchKeywords(String text) {
  return text
      .toLowerCase()
      .replaceAll(RegExp(r'[^\w\s]'), '')
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toSet() // avoid duplicates
      .toList();
}

class MentionModel {
  /// Special mention for "@All members" in a group chat. It is saved as ONE
  /// mention (uid `all`) so it also works for groups with more members than
  /// the server's per-message mention limit.
  static const String allUid = 'all';
  static const String allName = 'All members';

  /// `true` for the "@All members" mention (notifies / highlights everyone).
  bool get isAll => uid == allUid;

  final String uid;
  final String name;
  final String? image;
  final int? start;
  final int? end;

  MentionModel({
    required this.uid,
    required this.name,
    this.image,
    this.start,
    this.end,
  });

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'name': name,
      'image': image,
      'start': start,
      'end': end,
    };
  }

  factory MentionModel.fromMap(Map<String, dynamic> map) {
    return MentionModel(
      uid: map['uid'] ?? '',
      name: map['name'] ?? '',
      image: map['image'],
      start: map['start'],
      end: map['end'],
    );
  }
}


/// One receiver's delivery / read state of a message (message info screen).
class MessageReceiptModel {
  final String uid;
  final String name;
  final String photoUrl;
  final String status; // sent | delivered | read
  final bool delivered;
  final bool read;
  final DateTime? deliveredAt;
  final DateTime? readAt;
  final String deliveredDisplay;
  final String readDisplay;

  const MessageReceiptModel({
    required this.uid,
    required this.name,
    this.photoUrl = '',
    this.status = 'sent',
    this.delivered = false,
    this.read = false,
    this.deliveredAt,
    this.readAt,
    this.deliveredDisplay = '',
    this.readDisplay = '',
  });
}

/// Result of chats.php `message_info`.
class MessageInfoModel {
  final String messageId;
  final String message;
  final DateTime? sentAt;
  final String sentAtDisplay;
  final String status; // sent | delivered | read
  final bool isGroup;
  final int recipientCount;
  final int deliveredCount;
  final int readCount;
  final List<MessageReceiptModel> readBy;
  final List<MessageReceiptModel> deliveredTo; // delivered, not read yet
  final List<MessageReceiptModel> pending; // not delivered yet

  const MessageInfoModel({
    required this.messageId,
    this.message = '',
    this.sentAt,
    this.sentAtDisplay = '',
    this.status = 'sent',
    this.isGroup = false,
    this.recipientCount = 0,
    this.deliveredCount = 0,
    this.readCount = 0,
    this.readBy = const [],
    this.deliveredTo = const [],
    this.pending = const [],
  });
}