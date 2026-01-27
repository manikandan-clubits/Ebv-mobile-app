import 'dart:convert';
import 'chat_model.dart'; // 🎯 Import for ReplyToMessage

class GroupChat {
  final int groupID;
  final String groupName;
  final int createdBy;
  final DateTime createdAt;
  final String? lastMessage;
  final DateTime lastMessageTime;
  final int unreadCount;
  final String? iv;
  final String? encryptedAesKeyForSender;
  final String? encryptedAesKeyForReceiver;
  final String? groupReceiversKeys;
  final String? lastMessageSender; // Add this field
  final bool? isLastMessageNew; // Add this field
  final int? messageID;
  String? decryptedLastMessage;

  GroupChat({
    required this.groupID,
    required this.groupName,
    required this.createdBy,
    required this.createdAt,
    this.lastMessage,
    required this.lastMessageTime,
    required this.unreadCount,
    this.iv,
    this.encryptedAesKeyForSender,
    this.encryptedAesKeyForReceiver,
    this.groupReceiversKeys,
    this.lastMessageSender, // Add to constructor
    this.isLastMessageNew, // Add to constructor
    this.messageID,
    this.decryptedLastMessage,
  });

  GroupChat copyWith({
    int? groupID,
    String? groupName,
    int? createdBy,
    DateTime? createdAt,
    String? lastMessage,
    DateTime? lastMessageTime,
    int? unreadCount,
    String? iv,
    String? encryptedAesKeyForSender,
    String? encryptedAesKeyForReceiver,
    String? groupReceiversKeys,
    String? lastMessageSender,
    bool? isLastMessageNew,
    int? messageID,
    String? decryptedLastMessage,
  }) {
    return GroupChat(
      groupID: groupID ?? this.groupID,
      groupName: groupName ?? this.groupName,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      lastMessage: lastMessage ?? this.lastMessage,
      lastMessageTime: lastMessageTime ?? this.lastMessageTime,
      unreadCount: unreadCount ?? this.unreadCount,
      iv: iv ?? this.iv,
      encryptedAesKeyForSender:
          encryptedAesKeyForSender ?? this.encryptedAesKeyForSender,
      encryptedAesKeyForReceiver:
          encryptedAesKeyForReceiver ?? this.encryptedAesKeyForReceiver,
      groupReceiversKeys: groupReceiversKeys ?? this.groupReceiversKeys,
      lastMessageSender: lastMessageSender ?? this.lastMessageSender,
      isLastMessageNew: isLastMessageNew ?? this.isLastMessageNew,
      messageID: messageID ?? this.messageID,
      decryptedLastMessage: decryptedLastMessage ?? this.decryptedLastMessage,
    );
  }

  factory GroupChat.fromJson(Map<String, dynamic> json) {
    return GroupChat(
      groupID: _parseInt(json['GroupID']),
      groupName: json['GroupName']?.toString() ?? '',
      createdBy: _parseInt(json['CreatedBy']),
      createdAt: _parseDateTime(json['CreatedAt']),
      lastMessage: json['lastMessage']?.toString(),
      lastMessageTime: _parseDateTime(json['lastMessageTime']),
      unreadCount: _parseInt(json['unreadCount']),
      iv: json['iv']?.toString(),
      encryptedAesKeyForSender: json['encryptedAesKeyForSender']?.toString(),
      encryptedAesKeyForReceiver:
          json['encryptedAesKeyForReceiver']?.toString(),
      groupReceiversKeys: json['groupReceiversKeys']?.toString(),
      decryptedLastMessage: json['lastMessage']?.toString(),
    );
  }

// Helper methods for safe parsing
  static int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    if (value is double) return value.toInt();
    return 0;
  }

  static DateTime _parseDateTime(dynamic value) {
    if (value == null) return DateTime(1970); // Return epoch time for null values
    if (value is DateTime) return value;
    if (value is String) {
      try {
        return DateTime.parse(value);
      } catch (e) {
        return DateTime(1970); // Return epoch time on parse error
      }
    }
    return DateTime(1970); // Return epoch time as fallback
  }

  Map<String, dynamic> toJson() {
    return {
      'GroupID': groupID,
      'GroupName': groupName,
      'CreatedBy': createdBy,
      'CreatedAt': createdAt.toIso8601String(),
      'lastMessage': lastMessage,
      'lastMessageTime': lastMessageTime.toIso8601String(),
      'unreadCount': unreadCount,
      'iv': iv,
      'encryptedAesKeyForSender': encryptedAesKeyForSender,
      'encryptedAesKeyForReceiver': encryptedAesKeyForReceiver,
      'groupReceiversKeys': groupReceiversKeys,
    };
  }
}

class GroupMessage {
  final int messageID;
  final int? chatID;
  final int senderID;
  final int? receiverID;
  final String? attachment;
  final dynamic uploadedUrls; // Changed to dynamic to handle both String and List
  final String content;
  final DateTime sentAt;
  final bool isDeleted;
  final bool isPinned;
  final bool isSeenBySender;
  final bool isSeenByReceiver;
  final int groupID;
  final int isSeenAll;
  final String? senderName;
  final List<dynamic>? seenBy;
  final String? iv;
  final String? encryptedAesKeyForSender;
  final List<Map<String, String>>? groupReceivers;
  final String? author;
  final bool? hasAttachment;
  final String? attachmentType;
  final bool isNewMessage;
  final ReplyToMessage? replyTo; // 🎯 Add replyTo field

  GroupMessage({
    required this.messageID,
    this.chatID,
    required this.senderID,
    this.receiverID,
    this.attachment,
    this.uploadedUrls,
    required this.content,
    required this.sentAt,
    required this.isDeleted,
    required this.isPinned,
    required this.isSeenBySender,
    required this.isSeenByReceiver,
    required this.groupID,
    required this.isSeenAll,
    this.senderName,
    this.seenBy,
    this.iv,
    this.encryptedAesKeyForSender,
    this.groupReceivers,
    this.author,
    this.hasAttachment = false,
    this.attachmentType,
    this.isNewMessage = false,
    this.replyTo, // 🎯 Add to constructor
  });

  GroupMessage copyWith({
    int? messageID,
    int? chatID,
    int? senderID,
    int? receiverID,
    String? attachment,
    final dynamic uploadedUrls,
    String? content,
    DateTime? sentAt,
    bool? isDeleted,
    bool? isPinned,
    bool? isSeenBySender,
    bool? isSeenByReceiver,
    int? groupID,
    int? isSeenAll,
    String? senderName,
    List<dynamic>? seenBy,
    String? iv,
    String? encryptedAesKeyForSender,
    List<Map<String, String>>? groupReceivers,
    String? author,
    bool? hasAttachment,
    String? attachmentType,
    bool? isNewMessage,
    ReplyToMessage? replyTo, // 🎯 Add to copyWith
  }) {
    return GroupMessage(
      messageID: messageID ?? this.messageID,
      chatID: chatID ?? this.chatID,
      senderID: senderID ?? this.senderID,
      receiverID: receiverID ?? this.receiverID,
      attachment: attachment ?? this.attachment,
      uploadedUrls: uploadedUrls ?? this.uploadedUrls,
      content: content ?? this.content,
      sentAt: sentAt ?? this.sentAt,
      isDeleted: isDeleted ?? this.isDeleted,
      isPinned: isPinned ?? this.isPinned,
      isSeenBySender: isSeenBySender ?? this.isSeenBySender,
      isSeenByReceiver: isSeenByReceiver ?? this.isSeenByReceiver,
      groupID: groupID ?? this.groupID,
      isSeenAll: isSeenAll ?? this.isSeenAll,
      senderName: senderName ?? this.senderName,
      seenBy: seenBy ?? this.seenBy,
      iv: iv ?? this.iv,
      encryptedAesKeyForSender:
          encryptedAesKeyForSender ?? this.encryptedAesKeyForSender,
      groupReceivers: groupReceivers ?? this.groupReceivers,
      author: author ?? this.author,
      hasAttachment: hasAttachment ?? this.hasAttachment,
      attachmentType: attachmentType ?? this.attachmentType,
      isNewMessage: isNewMessage ?? this.isNewMessage,
      replyTo: replyTo ?? this.replyTo, // 🎯 Add to copyWith
    );
  }

  factory GroupMessage.fromJson(Map<String, dynamic> json) {
    // DEBUG: Print all keys to see what's available
    print("🔍 JSON keys available: ${json.keys.toList()}");

    // Helper function to safely convert uploadedUrls
    dynamic parseUploadedUrls(dynamic value) {
      if (value == null) return [];
      if (value is List) return value;
      if (value is String) {
        try {
          final parsed = jsonDecode(value);
          return parsed is List ? parsed : [value];
        } catch (e) {
          return [value];
        }
      }
      return [];
    }

    // Helper function to safely convert seenBy
    List<dynamic>? parseSeenBy(dynamic value) {
      if (value == null) return null;
      if (value is List) return value;
      if (value is String) {
        try {
          final parsed = jsonDecode(value);
          return parsed is List ? parsed : [value];
        } catch (e) {
          return [value];
        }
      }
      return null;
    }

    // Helper function to find group receivers - check EXACT key
    List<Map<String, String>>? parseGroupReceivers(dynamic value) {
      print("🔍 Looking for group receivers...");

      // First check the exact key from your logs
      if (json.containsKey('groupReceiversKeys')) {
        print("✅ Found 'groupReceiversKeys' in JSON");
        value = json['groupReceiversKeys'];
      }

      // Also check other possible variations
      if (value == null) {
        final alternateKeys = [
          'groupReceivers',
          'GroupReceiversKeys',
          'GroupReceivers',
          'group_receivers',
          'groupReceiversKey',
        ];

        for (var key in alternateKeys) {
          if (json.containsKey(key)) {
            print("✅ Found group receivers in key: $key");
            value = json[key];
            break;
          }
        }
      }

      print("🔍 Raw group receivers value: $value");
      print("🔍 Value type: ${value?.runtimeType}");

      if (value == null) {
        print("❌ groupReceivers is null - no receivers found");
        return null;
      }

      try {
        // Handle string format (THIS IS THE KEY FIX)
        if (value is String) {
          print("🔍 Parsing string value");
          if (value.isEmpty || value == '[]' || value == 'null') {
            print("❌ Empty string value");
            return null;
          }

          // Clean the string if needed
          String cleanValue = value.trim();

          // Check if it's already a JSON array string
          if (cleanValue.startsWith('[') && cleanValue.endsWith(']')) {
            try {
              print("🔍 Parsing JSON array string...");
              final parsed = jsonDecode(cleanValue);
              print("🔍 Parsed to: ${parsed.runtimeType}");

              if (parsed is List) {
                print(
                    "✅ Successfully parsed list of ${parsed.length} receivers");

                return parsed
                    .map((e) {
                      try {
                        if (e is Map<String, dynamic>) {
                          // Convert Map<String, dynamic> to Map<String, String>
                          return Map<String, String>.from(e.map((key, val) =>
                              MapEntry(key, val?.toString() ?? '')));
                        } else if (e is Map) {
                          // Convert dynamic map to typed map
                          final dynamicMap = Map<String, dynamic>.from(e);
                          return Map<String, String>.from(dynamicMap.map(
                              (key, val) =>
                                  MapEntry(key, val?.toString() ?? '')));
                        } else {
                          print(
                              "⚠️ Unexpected receiver type: ${e.runtimeType}");
                          return <String, String>{};
                        }
                      } catch (e) {
                        print("⚠️ Error converting receiver: $e");
                        return <String, String>{};
                      }
                    })
                    .where((e) => e.isNotEmpty)
                    .toList();
              }
            } catch (e, stackTrace) {
              print("❌ Failed to parse JSON string: $e");
              print("Stack trace: $stackTrace");
              print("Problematic string: $cleanValue");
              return null;
            }
          } else {
            print("⚠️ String doesn't look like JSON array");
            return null;
          }
        }

        // Handle list format
        if (value is List) {
          print("✅ Direct list format with ${value.length} items");
          return value
              .map((e) {
                try {
                  if (e is Map<String, dynamic>) {
                    return Map<String, String>.from(e.map(
                        (key, val) => MapEntry(key, val?.toString() ?? '')));
                  } else if (e is Map) {
                    final dynamicMap = Map<String, dynamic>.from(e);
                    return Map<String, String>.from(dynamicMap.map(
                        (key, val) => MapEntry(key, val?.toString() ?? '')));
                  } else {
                    print("⚠️ Unexpected list item type: ${e.runtimeType}");
                    return <String, String>{};
                  }
                } catch (e) {
                  print("⚠️ Error converting receiver map: $e");
                  return <String, String>{};
                }
              })
              .where((e) => e.isNotEmpty)
              .toList();
        }

        print(
            "⚠️ Unexpected value type for groupReceivers: ${value.runtimeType}");
        return null;
      } catch (e, stackTrace) {
        print("❌ Error parsing group receivers: $e");
        print("Stack trace: $stackTrace");
        return null;
      }
    }

    // Helper for encrypted AES key
    String? parseEncryptedAesKey(dynamic value) {
      if (value != null && value.toString().isNotEmpty) {
        return value.toString();
      }

      // Try alternate key names
      final alternateKeys = [
        'encryptedAesKey',
        'EncryptedAesKey',
        'aesKey',
        'AesKey',
        'encryptedKey',
      ];

      for (var key in alternateKeys) {
        if (json.containsKey(key) &&
            json[key] != null &&
            json[key].toString().isNotEmpty) {
          print("✅ Found encrypted key in: $key");
          return json[key].toString();
        }
      }

      return null;
    }

    // Parse the group receivers
    final groupReceivers = parseGroupReceivers(json['groupReceiversKeys']);

    print(
        "🎯 Final groupReceivers parsed: ${groupReceivers != null ? "${groupReceivers.length} items" : "null"}");
    if (groupReceivers != null && groupReceivers.isNotEmpty) {
      print("🎯 First receiver keys: ${groupReceivers.first.keys.toList()}");
    }

    return GroupMessage(
      messageID: json['MessageID'] ?? json['messageID'] ?? 0,
      chatID: json['ChatID'] ?? json['chatID'],
      senderID: json['SenderID'] ?? json['senderID'] ?? 0,
      receiverID: json['ReceiverID'] ?? json['receiverID'],
      attachment: json['attachment'],
      uploadedUrls: parseUploadedUrls(json['uploadedUrls']),
      content: json['Content'] ?? json['content'] ?? '',
      sentAt: json['SentAt'] != null ? DateTime.parse(json['SentAt']) : json['sentAt'] != null
              ? DateTime.parse(json['sentAt']) : DateTime.now(),
      isDeleted: json['IsDeleted'] ?? json['isDeleted'] ?? false,
      isPinned: json['IsPinned'] ?? json['isPinned'] ?? false,
      isSeenBySender: json['IsSeenBySender'] ?? json['isSeenBySender'] ?? true,
      isSeenByReceiver: json['IsSeenByReceiver'] ?? json['isSeenByReceiver'] ?? false,
      groupID: json['groupID'] ?? json['GroupID'] ?? 0,
      isSeenAll: json['isSeenAll'] ?? json['IsSeenAll'] ?? 0,
      senderName: json['senderName'] ?? json['SenderName'],
      seenBy: parseSeenBy(json['seenBy']),
      iv: json['iv']?.toString(),
      encryptedAesKeyForSender: parseEncryptedAesKey(json['encryptedAesKeyForSender']),
      groupReceivers: groupReceivers,
      author: json['author'] ?? json['Author'] ?? 'Unknown',
      replyTo: json['replyTo'] != null ? ReplyToMessage.fromJson(json['replyTo']) : null, // 🎯 Parse replyTo
    );
  }
}

class GroupMember {
  final int userID;
  final String name;
  final String email;
  final String? profilePicture;
  final String role;
  final DateTime joinedAt;
  final bool isActive;

  GroupMember({
    required this.userID,
    required this.name,
    required this.email,
    this.profilePicture,
    required this.role,
    required this.joinedAt,
    required this.isActive,
  });

  factory GroupMember.fromJson(Map<String, dynamic> json) {
    return GroupMember(
      userID: json['UserID'],
      name: json['Username'],
      email: json['email'] ?? json['Email'] ?? '',
      profilePicture: json['profilePicture'] ?? json['ProfilePicture'],
      role: json['role'] ?? json['Role'] ?? 'member',
      joinedAt: json['joinedAt'] != null
          ? DateTime.parse(json['joinedAt'])
          : json['JoinedAt'] != null
              ? DateTime.parse(json['JoinedAt'])
              : DateTime.now(),
      isActive: json['isActiveStatus'],
    );
  }
}

class GroupListResponse {
  final List<GroupChat> groupList;

  GroupListResponse({required this.groupList});

  factory GroupListResponse.fromJson(Map<String, dynamic> json) {
    final groups = (json['groupList'] as List)
        .map((group) => GroupChat.fromJson(group))
        .toList();
    return GroupListResponse(groupList: groups);
  }
}
