enum MessageType { text, image, video, document, audio }

// models/chat_keys_model.dart
class ChatKeys {
  final String publicKey;
  final String privateKey;

  ChatKeys({
    required this.publicKey,
    required this.privateKey,
  });

  factory ChatKeys.fromJson(Map<String, dynamic> json) {
    return ChatKeys(
      publicKey: json['publicKey'] ?? '',
      privateKey: json['privateKey'] ?? '',
    );
  }

  ChatKeys copyWith({
    String? publicKey,
    String? privateKey,
  }) {
    return ChatKeys(
      publicKey: publicKey ?? this.publicKey,
      privateKey: privateKey ?? this.privateKey,
    );
  }
}

class ReceiverPublicKey {
  final int recvId;
  final String publicKey;

  ReceiverPublicKey({
    required this.recvId,
    required this.publicKey,
  });

  factory ReceiverPublicKey.fromJson(Map<String, dynamic> json) {
    return ReceiverPublicKey(
      recvId: json['recvId'] ?? '',
      publicKey: json['publicKey'] ?? '',
    );
  }
}

class EncryptedMessage {
  final String encryptedText;
  final String iv;
  final String encryptedAesKeyForSender;
  final String encryptedAesKeyForReceiver;
  final int senderId;
  final int receiverId;

  EncryptedMessage({
    required this.encryptedText,
    required this.iv,
    required this.encryptedAesKeyForSender,
    required this.encryptedAesKeyForReceiver,
    required this.senderId,
    required this.receiverId,
  });
}

class GroupEncryptedMessage {
  final String encryptedText;
  final String iv;
  final String encryptedAesKeyForSender;
  final List<Map<String, String>> groupReceivers;
  final String groupId;

  GroupEncryptedMessage({
    required this.encryptedText,
    required this.iv,
    required this.encryptedAesKeyForSender,
    required this.groupReceivers,
    required this.groupId,
  });
}

class ReceiverKeys {
  final String publicKey;
  final int receiverId; // Store as int

  ReceiverKeys({
    required this.publicKey,
    required this.receiverId,
  });
}

class GroupPublicKey {
  final int userId;
  final String publicKey;

  GroupPublicKey({
    required this.userId,
    required this.publicKey,
  });
}

// Reply message data structure
class ReplyToMessage {
  final int? messageID;
  final int? senderID;
  final String? content;
  final DateTime? sentAt;
  final dynamic file; // Can be String, List, or null

  ReplyToMessage({
    this.messageID,
    this.senderID,
    this.content,
    this.sentAt,
    this.file,
  });

  factory ReplyToMessage.fromJson(Map<String, dynamic> json) {
    return ReplyToMessage(
      messageID: _parseInt(json['MessageID']),
      senderID: _parseInt(json['SenderID']),
      content: json['Content']?.toString(),
      sentAt: json['SentAt'] != null ? _parseDateTime(json['SentAt']) : null,
      file: json['file'], // Keep as dynamic - can be string, list, or null
    );
  }

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is String) return int.tryParse(value);
    return null;
  }

  static DateTime _parseDateTime(dynamic value) {
    if (value == null) return DateTime.now();
    try {
      if (value is String) return DateTime.parse(value);
      if (value is DateTime) return value;
      return DateTime.now();
    } catch (e) {
      return DateTime.now();
    }
  }

  Map<String, dynamic> toJson() {
    return {
      if (messageID != null) 'MessageID': messageID,
      if (senderID != null) 'SenderID': senderID,
      if (content != null) 'Content': content,
      if (sentAt != null) 'SentAt': sentAt!.toIso8601String(),
      if (file != null) 'file': file,
    };
  }
}

class Message {
  final int? messageID;
  final int senderID;
  final int receiverID;
  final String content;
  final String attachment;
  final List<dynamic> uploadedUrls;
  final DateTime sentAt;
  final bool? isDeleted;
  final bool isPinned;
  final bool isGroup;
  final bool isSeenBySender;
  final bool isSeenByReceiver;
  final int? chatID;
  final MessageType type;

  final String? iv;
  final String? encryptedAesKeyForSender;
  final String? encryptedAesKeyForReceiver;
  final List<Map<String, dynamic>>? groupReceivers;
  final bool isSending;
  final String? error;
  final bool isEdited;

  final DateTime? editedAt;
  final DateTime? deletedAt;
  final bool deleteForEveryone;
  final ReplyToMessage? replyTo; // Reply message data

  Message({
    this.messageID,
    required this.senderID,
    required this.receiverID,
    required this.content,
    required this.attachment,
    required this.uploadedUrls,
    required this.sentAt,
    this.isDeleted = false,
    this.isGroup = false,
    this.isPinned = false,
    this.isSeenBySender = false,
    this.isSeenByReceiver = false,
    this.chatID,
    this.type = MessageType.text,
    this.iv,
    this.encryptedAesKeyForSender,
    this.encryptedAesKeyForReceiver,
    this.groupReceivers,
    this.isSending = false,
    this.error,
    this.isEdited = false,
    this.editedAt,
    this.deletedAt,
    this.deleteForEveryone = false,
    this.replyTo, // Add replyTo parameter
  });

  Message copyWith({
    int? messageID,
    String? content,
    String? iv,
    String? encryptedAesKeyForSender,
    String? encryptedAesKeyForReceiver,
    List<Map<String, String>>? groupReceivers,
    bool? isSending,
    String? error,
    bool? isDeleted,
    bool? isSeenBySender,
    bool? isSeenByReceiver,
    bool? isEdited,
    DateTime? editedAt,
    DateTime? deletedAt,
    bool? deleteForEveryone,
    ReplyToMessage? replyTo,
  }) {
    return Message(
      messageID: messageID,
      senderID: senderID,
      receiverID: receiverID,
      content: content ?? this.content,
      attachment: attachment,
      uploadedUrls: uploadedUrls,
      sentAt: sentAt,
      isDeleted: isDeleted,
      isGroup: isGroup,
      isPinned: isPinned,
      isSeenBySender: isSeenBySender ?? this.isSeenBySender,
      isSeenByReceiver: isSeenByReceiver ?? this.isSeenByReceiver,
      chatID: chatID,
      type: type,
      iv: iv ?? this.iv,
      encryptedAesKeyForSender:
          encryptedAesKeyForSender ?? this.encryptedAesKeyForSender,
      encryptedAesKeyForReceiver:
          encryptedAesKeyForReceiver ?? this.encryptedAesKeyForReceiver,
      groupReceivers: groupReceivers ?? this.groupReceivers,
      isSending: isSending ?? this.isSending,
      error: error ?? this.error,
      isEdited: isEdited ?? this.isEdited,
      editedAt: editedAt ?? this.editedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      deleteForEveryone: deleteForEveryone ?? this.deleteForEveryone,
      replyTo: replyTo ?? this.replyTo,
    );
  }

  factory Message.fromJson(Map<String, dynamic> json) {
    final uploadedUrls = (json['uploadedUrls'] as List?)?.cast<String>() ?? [];

    // Parse replyTo if present
    ReplyToMessage? replyTo;
    if (json['replyTo'] != null) {
      try {
        if (json['replyTo'] is Map) {
          replyTo = ReplyToMessage.fromJson(
              Map<String, dynamic>.from(json['replyTo']));
        }
      } catch (e) {
        print('Error parsing replyTo: $e');
      }
    }

    return Message(
      messageID: _parseInt(json['MessageID']),
      senderID: _parseInt(json['SenderID']) ?? 0,
      receiverID: _parseInt(json['receiverID']) ?? 0, // Use ReceiverID
      content: json['Content']?.toString() ?? '',
      attachment: json['attachment']?.toString() ?? '',
      uploadedUrls: uploadedUrls,
      sentAt: _parseDateTime(json['SentAt']),
      isDeleted: json['IsDeleted'] == true,
      isGroup: json['isGroup'] == true,
      isPinned: json['IsPinned'] == true,
      isSeenBySender: json['IsSeenBySender'] == true,
      isSeenByReceiver: json['IsSeenByReceiver'] == true,
      chatID: _parseInt(json['ChatID']),
      type: MessageType.text,
      iv: json['iv']?.toString(),
      encryptedAesKeyForSender: json['encryptedAesKeyForSender']?.toString(),
      encryptedAesKeyForReceiver:
          json['encryptedAesKeyForReceiver']?.toString(),
      groupReceivers: json['groupReceivers'] != null
          ? List<Map<String, String>>.from(json['groupReceivers'])
          : null,
      isEdited: json['IsEdited'] ?? json['isEdited'] ?? false,
      editedAt:
          json['EditedAt'] != null ? DateTime.parse(json['EditedAt']) : null,
      deletedAt:
          json['DeletedAt'] != null ? DateTime.parse(json['DeletedAt']) : null,
      deleteForEveryone:
          json['DeleteForEveryone'] ?? json['deleteForEveryone'] ?? false,
      replyTo: replyTo, // Add parsed replyTo
    );
  }

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is String) return int.tryParse(value);
    return null;
  }

  static DateTime _parseDateTime(dynamic value) {
    if (value == null) return DateTime.now();
    try {
      if (value is String) return DateTime.parse(value);
      if (value is DateTime) return value;
      return DateTime.now();
    } catch (e) {
      return DateTime.now();
    }
  }

  Map<String, dynamic> toJson() {
    return {
      if (messageID != null) 'MessageID': messageID,
      'SenderID': senderID,
      'ReceiverID': receiverID,
      'Content': content,
      'attachment': attachment,
      'SentAt': sentAt.toIso8601String(),
      'IsDeleted': isDeleted,
      'IsPinned': isPinned,
      'IsSeenBySender': isSeenBySender,
      'IsSeenByReceiver': isSeenByReceiver,
      if (chatID != null) 'ChatID': chatID,
      'Type': type.name, // Convert enum to string
      'isSending': isSending,
      'error': error,
      if (replyTo != null) 'replyTo': replyTo!.toJson(), // Include replyTo
    };
  }

  bool isSentBy(int userId) => senderID == userId;
  bool get isSeen => isSeenBySender && isSeenByReceiver!;
}

class ChatUser {
  final String chatType; // "SINGLE" or "GROUP"
  final int userID;
  final String username;
  final String email;
  final String firstName;
  final String lastName;
  final String? profilePicture;
  final bool status;
  final DateTime lastSeen;
  final dynamic isMaster;
  final String? adminID;
  final bool isActive;
  final bool isLastMessageNew;
  final String? attachment;
  final String? lastMessage;
  final DateTime? createdAt;
  final DateTime? lastMessageTime;
  final bool isSeenByReceiver;
  final bool isSeenBySender;
  final int? chatID;
  final int? receiverID;
  final int? messageID;
  final dynamic unreadCount;
  final String? iv;
  final String? encryptedAesKeyForSender;
  final String? encryptedAesKeyForReceiver;
  final int? senderID;
  final int? unreadMessageCount;
  final String? userGuid;
  final String? mobileNumber;
  final int? groupID;
  final String? groupName;
  final String? createdBy;
  final List<dynamic>? groupReceiversKeys;
  String? decryptedLastMessage;

  ChatUser({
    this.chatType = "SINGLE",
    required this.userID,
    required this.username,
    required this.email,
    required this.firstName,
    required this.lastName,
    this.attachment,
    this.profilePicture,
    required this.status,
    required this.lastSeen,
    this.isMaster,
    this.adminID,
    required this.isActive,
    this.lastMessage,
    this.lastMessageTime,
    this.createdAt,
    required this.isSeenByReceiver,
    required this.isSeenBySender,
    this.chatID,
    this.receiverID,
    this.messageID,
    required this.unreadCount,
    this.isLastMessageNew = false,

    // Encryption fields
    this.iv,
    this.encryptedAesKeyForSender,
    this.encryptedAesKeyForReceiver,
    this.senderID,
    this.unreadMessageCount,

    // Additional fields
    this.userGuid,
    this.mobileNumber,
    this.groupID,
    this.groupName,
    this.createdBy,
    this.groupReceiversKeys,

    // Cached decryption
    this.decryptedLastMessage,
  });

  factory ChatUser.fromJson(Map<String, dynamic> json) {
    final unreadMsgCount = json['unreadMessageCount'] ??
        json['UnreadMessageCount'] ??
        json['unreadCount'] ??
        0;

    return ChatUser(
      chatType: _parseString(json['ChatType'] ?? 'SINGLE'),
      userID: _parseInt(json['UserID']),
      username: _parseString(json['Username'] ?? json['UserName']),
      email: _parseString(json['Email']),
      firstName: _parseString(json['FirstName']),
      lastName: _parseString(json['LastName']),
      attachment: json['attachment']?.toString() ?? '',
      profilePicture: _parseString(json['ProfilePicture']),
      status: _parseBool(json['Status']),
      lastSeen: _parseDateTime(json['LastSeen']),
      isMaster: json['IsMaster'],
      adminID: _parseString(json['AdminID']),
      isActive: _parseBool(json['isActive']),
      isLastMessageNew: json['isLastMessageNew'] ?? false,
      // Message fields
      lastMessage: _parseString(json['lastMessage']),
      lastMessageTime: _parseNullableDateTime(json['lastMessageTime']),
      createdAt: _parseNullableDateTime(
          json['CreatedAt'] ?? json['createdAt'] ?? json['CreatedAt']),
      isSeenByReceiver:
          _parseBool(json['IsSeenByReceiver'] ?? json['isSeenByReceiver']),
      isSeenBySender:
          _parseBool(json['IsSeenBySender'] ?? json['isSeenBySender']),
      chatID: _parseInt(json['ChatID'] ?? json['chatID']),
      receiverID: _parseInt(json['receiverID']),
      messageID: _parseInt(json['MessageID'] ?? json['messageID']),
      unreadCount: json['unreadCount'],
      unreadMessageCount: _parseInt(unreadMsgCount),

      // Encryption fields
      iv: _parseString(json['iv']),
      encryptedAesKeyForSender: _parseString(json['encryptedAesKeyForSender']),
      encryptedAesKeyForReceiver:
          _parseString(json['encryptedAesKeyForReceiver']),
      senderID: _parseInt(json['SenderID'] ?? json['senderID']),

      // Additional fields
      userGuid: _parseString(json['UserGuid']),
      mobileNumber: _parseString(json['MobileNumber']),
      groupID: _parseInt(json['GroupID']),
      groupName: _parseString(json['GroupName']),
      createdBy: _parseString(json['CreatedBy']),
      groupReceiversKeys: json['groupReceiversKeys'] as List<dynamic>?,

      // Cached decryption
      decryptedLastMessage: null,
    );
  }

  // Helper methods for safe parsing
  static int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static String _parseString(dynamic value) {
    if (value == null) return '';
    if (value is String) return value.trim();
    return value.toString().trim();
  }

  static bool _parseBool(dynamic value) {
    if (value == null) return false;
    if (value is bool) return value;
    if (value is int) return value == 1;
    if (value is String) {
      return value.toLowerCase() == 'true' || value == '1';
    }
    return false;
  }

  static DateTime _parseDateTime(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is String) {
      try {
        // Handle "1900-01-01 03:00:00.0000000 +00:00" format
        final cleanedValue = value.trim();
        if (cleanedValue.contains(' ')) {
          final parts = cleanedValue.split(' ');
          if (parts.length >= 2) {
            return DateTime.parse(
                '${parts[0]}T${parts[1].split('+')[0].trim()}');
          }
        }
        return DateTime.parse(cleanedValue);
      } catch (e) {
        return DateTime.now();
      }
    }
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    return DateTime.now();
  }

  static DateTime? _parseNullableDateTime(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is String) {
      try {
        final cleanedValue = value.trim();
        if (cleanedValue.isEmpty) return null;
        if (cleanedValue.contains(' ')) {
          final parts = cleanedValue.split(' ');
          if (parts.length >= 2) {
            return DateTime.parse(
                '${parts[0]}T${parts[1].split('+')[0].trim()}');
          }
        }
        return DateTime.parse(cleanedValue);
      } catch (e) {
        return null;
      }
    }
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    return null;
  }

  Map<String, dynamic> toJson() {
    return {
      'ChatType': chatType,
      'UserID': userID,
      'Username': username,
      'Email': email,
      'FirstName': firstName,
      'LastName': lastName,
      'ProfilePicture': profilePicture,
      'Status': status,
      'LastSeen': lastSeen.toIso8601String(),
      'IsMaster': isMaster,
      'AdminID': adminID,
      'isActive': isActive,
      'lastMessage': lastMessage,
      'attachment': attachment,
      'lastMessageTime': lastMessageTime?.toIso8601String(),
      'CreatedAt': createdAt?.toIso8601String(),
      'IsSeenByReceiver': isSeenByReceiver,
      'IsSeenBySender': isSeenBySender,
      'ChatID': chatID,
      'receiverID': receiverID,
      'MessageID': messageID,
      'unreadCount': unreadCount,
      'unreadMessageCount': unreadMessageCount,
      'isLastMessageNew': isLastMessageNew,
      // Encryption fields
      'iv': iv,
      'encryptedAesKeyForSender': encryptedAesKeyForSender,
      'encryptedAesKeyForReceiver': encryptedAesKeyForReceiver,
      'SenderID': senderID,
      // Additional fields
      'UserGuid': userGuid,
      'MobileNumber': mobileNumber,
      'GroupID': groupID,
      'GroupName': groupName,
      'CreatedBy': createdBy,
      'groupReceiversKeys': groupReceiversKeys,
    };
  }

  ChatUser copyWith({
    String? chatType,
    int? userID,
    String? username,
    String? email,
    String? firstName,
    String? lastName,
    String? profilePicture,
    bool? status,
    DateTime? lastSeen,
    dynamic? isMaster,
    String? adminID,
    bool? isActive,
    String? lastMessage,
    DateTime? lastMessageTime,
    DateTime? createdAt,
    bool? isSeenByReceiver,
    bool? isSeenBySender,
    int? chatID,
    int? receiverID,
    int? messageID,
    dynamic? unreadCount,
    String? iv,
    String? encryptedAesKeyForSender,
    String? encryptedAesKeyForReceiver,
    int? senderID,
    int? unreadMessageCount,
    String? decryptedLastMessage,
    bool? isLastMessageNew,
    String? attachment,
    String? userGuid,
    String? mobileNumber,
    int? groupID,
    String? groupName,
    String? createdBy,
    List<dynamic>? groupReceiversKeys,
  }) {
    return ChatUser(
      chatType: chatType ?? this.chatType,
      userID: userID ?? this.userID,
      username: username ?? this.username,
      email: email ?? this.email,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      attachment: attachment ?? this.attachment,
      profilePicture: profilePicture ?? this.profilePicture,
      status: status ?? this.status,
      lastSeen: lastSeen ?? this.lastSeen,
      isMaster: isMaster ?? this.isMaster,
      adminID: adminID ?? this.adminID,
      isActive: isActive ?? this.isActive,
      lastMessage: lastMessage ?? this.lastMessage,
      lastMessageTime: lastMessageTime ?? this.lastMessageTime,
      createdAt: createdAt ?? this.createdAt,
      isSeenByReceiver: isSeenByReceiver ?? this.isSeenByReceiver,
      isSeenBySender: isSeenBySender ?? this.isSeenBySender,
      chatID: chatID ?? this.chatID,
      receiverID: receiverID ?? this.receiverID,
      messageID: messageID ?? this.messageID,
      unreadCount: unreadCount ?? this.unreadCount,
      isLastMessageNew: isLastMessageNew ?? this.isLastMessageNew,
      // Encryption fields
      iv: iv ?? this.iv,
      encryptedAesKeyForSender:
          encryptedAesKeyForSender ?? this.encryptedAesKeyForSender,
      encryptedAesKeyForReceiver:
          encryptedAesKeyForReceiver ?? this.encryptedAesKeyForReceiver,
      senderID: senderID ?? this.senderID,
      unreadMessageCount: unreadMessageCount ?? this.unreadMessageCount,
      // Additional fields
      userGuid: userGuid ?? this.userGuid,
      mobileNumber: mobileNumber ?? this.mobileNumber,
      groupID: groupID ?? this.groupID,
      groupName: groupName ?? this.groupName,
      createdBy: createdBy ?? this.createdBy,
      groupReceiversKeys: groupReceiversKeys ?? this.groupReceiversKeys,

      // Cached decryption
      decryptedLastMessage: decryptedLastMessage ?? this.decryptedLastMessage,
    );
  }

  // Helper method to check if message can be decrypted
  bool get canDecryptMessage {
    return lastMessage != null &&
        lastMessage!.isNotEmpty &&
        iv != null &&
        iv!.isNotEmpty &&
        (encryptedAesKeyForSender != null ||
            encryptedAesKeyForReceiver != null);
  }

  // Get the correct AES key based on current user ID
  String? getEncryptedAesKeyForUser(int currentUserId) {
    if (senderID == currentUserId) {
      return encryptedAesKeyForSender;
    } else {
      return encryptedAesKeyForReceiver;
    }
  }

  @override
  String toString() {
    return 'ChatUser(userID: $userID, firstName: $firstName, lastMessage: $lastMessage, decrypted: $decryptedLastMessage)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChatUser && other.userID == userID;
  }

  @override
  int get hashCode => userID.hashCode;
}
