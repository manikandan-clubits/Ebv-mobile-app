import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:dio/dio.dart' as dio;
import 'package:ebv/provider/socket_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:socket_io_client/socket_io_client.dart';
import '../models/chat_model.dart';
import '../models/group_model.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/socket_service.dart' hide SocketService;
import 'package:socket_io_client/socket_io_client.dart' as IO;
import '../services/storage_services.dart';
import 'package:flutter/material.dart';
import 'chat_encrpt_provider.dart';
import '../services/encryptions.dart';
import '../services/notification_service.dart';

class ChatState {
  final List<ChatUser> chats;
  final List<Message> messages;
  final List<GroupChat> groups;
  final List<GroupMessage> groupMessages;
  final List<GroupMember> groupMembers;
  final bool isLoading;
  final bool isUpload;
  final bool chatListLoading;
  final bool chatMsgLoading;
  final bool grpMsgLoading;
  final bool grpListLoading;
  final String? currentChatId;
  final String? currentUserName;
  final int? currentUserId;
  final int? currentGroupId;
  final String? currentSingleChatId; // Track current single chat
  final int? currentSingleChatUserId; // Track current single chat user
  final bool isLiveScreen;
  final bool isGrpLiveScreen;
  final bool isConnected;
  final String? error;
  final bool isCreatingGroup;
  final bool isLoadingMember;
  final String? typingStatus;
  final int? typingUserId;
  final DateTime? typingStartedAt;
  final Map<int, bool>? messageSeenStatus; // Track seen status for messages
  final int totalUnreadCount;
  final int groupUnreadCount;
  final int? nextOffset;
  final bool hasMoreMessages;
  final bool isOnline;

  ChatState({
    this.messageSeenStatus = const {},
    this.totalUnreadCount = 0,
    this.groupUnreadCount = 0,
    this.typingStatus,
    this.isLiveScreen = false,
    this.isGrpLiveScreen = false,
    this.typingUserId,
    this.typingStartedAt,
    this.chats = const [],
    this.messages = const [],
    this.groups = const [],
    this.groupMessages = const [],
    this.groupMembers = const [],
    this.isLoading = false,
    this.isUpload = false,
    this.grpMsgLoading = false,
    this.chatListLoading = false,
    this.chatMsgLoading = false,
    this.grpListLoading = false,
    this.currentChatId,
    this.currentUserName,
    this.currentUserId,
    this.currentGroupId,
    this.currentSingleChatId,
    this.currentSingleChatUserId,
    this.isConnected = false,
    this.error,
    this.isCreatingGroup = false,
    this.isLoadingMember = false,
    this.nextOffset,
    this.hasMoreMessages = true,
    this.isOnline = false,
  });

  ChatState copyWith({
    Map<int, bool>? messageSeenStatus,
    int? totalUnreadCount,
    int? groupUnreadCount,
    String? typingStatus,
    int? typingUserId,
    DateTime? typingStartedAt,
    List<ChatUser>? chats,
    List<Message>? messages,
    List<GroupChat>? groups,
    List<GroupMessage>? groupMessages,
    List<GroupMember>? groupMembers,
    bool? isLoading,
    bool? isUpload,
    bool? chatListLoading,
    bool? isLiveScreen,
    bool? isGrpLiveScreen,
    bool? grpMsgLoading,
    bool? chatMsgLoading,
    bool? grpListLoading,
    String? currentChatId,
    String? currentUserName,
    int? currentUserId,
    int? currentGroupId,
    String? currentSingleChatId,
    int? currentSingleChatUserId,
    bool? isConnected,
    String? error,
    bool? isCreatingGroup,
    bool? isLoadingMember,
    int? nextOffset,
    bool? hasMoreMessages,
    bool? isOnline,
  }) {
    return ChatState(
      messageSeenStatus: messageSeenStatus ?? this.messageSeenStatus,
      totalUnreadCount: totalUnreadCount ?? this.totalUnreadCount,
      groupUnreadCount: groupUnreadCount ?? this.groupUnreadCount,
      chats: chats ?? this.chats,
      messages: messages ?? this.messages,
      groups: groups ?? this.groups,
      groupMessages: groupMessages ?? this.groupMessages,
      groupMembers: groupMembers ?? this.groupMembers,
      isLoading: isLoading ?? this.isLoading,
      isUpload: isUpload ?? this.isUpload,
      isLiveScreen: isLiveScreen ?? this.isLiveScreen,
      isGrpLiveScreen: isGrpLiveScreen ?? this.isGrpLiveScreen,
      grpMsgLoading: grpMsgLoading ?? this.grpMsgLoading,
      chatListLoading: chatListLoading ?? this.chatListLoading,
      chatMsgLoading: chatMsgLoading ?? this.chatMsgLoading,
      grpListLoading: grpListLoading ?? this.grpListLoading,
      currentChatId: currentChatId ?? this.currentChatId,
      currentUserId: currentUserId ?? this.currentUserId,
      currentUserName: currentUserName ?? this.currentUserName,
      currentGroupId: currentGroupId ?? this.currentGroupId,
      currentSingleChatId: currentSingleChatId ?? this.currentSingleChatId,
      currentSingleChatUserId:
          currentSingleChatUserId ?? this.currentSingleChatUserId,
      isConnected: isConnected ?? this.isConnected,
      error: error ?? this.error,
      isCreatingGroup: isCreatingGroup ?? this.isCreatingGroup,
      isLoadingMember: isLoadingMember ?? this.isLoadingMember,
      typingStatus: typingStatus ?? this.typingStatus,
      typingUserId: typingUserId ?? this.typingUserId,
      typingStartedAt: typingStartedAt ?? this.typingStartedAt,
      nextOffset: nextOffset ?? this.nextOffset,
      hasMoreMessages: hasMoreMessages ?? this.hasMoreMessages,
      isOnline: isOnline ?? this.isOnline,
    );
  }
}

class ChatNotifier extends StateNotifier<ChatState> {
  final Ref ref;
  late SocketService _socketService;
  IO.Socket get socket => _socketService.socket;

  int? _currentUserId;
  String? _currentChatId;
  String? _currentUserName;
  Timer? _activeUsersTimer;
  Timer? _typingTimer;
  bool _mounted = true; // Track if the notifier is still active

  ChatNotifier(this.ref) : super(ChatState()) {
    _socketService = ref.read(socketServiceProvider);
    initializeSocket();
    loadSingleChatUsers();
    loadGroups();

    // 🔒 Register callback to check if user is viewing a chat
    NotificationService.setIsViewingChatCallback((chatId) {
      // Check if user is viewing this specific chat
      if (state.currentSingleChatId == chatId) {
        return true;
      }
      // Also check by user ID (in case chatId is the user ID)
      if (state.currentSingleChatUserId?.toString() == chatId) {
        return true;
      }
      return false;
    });
  }

  @override
  bool get mounted => _mounted;

  @override
  void dispose() {
    _mounted = false;
    stopActiveUsersPolling();
    _typingTimer?.cancel();
    _typingTimer = null;
    super.dispose();
  }

  Future<void> initializeSocket() async {
    await _getCurrentUserId();
    connectToSocket();

    // 🔒 Register callback to check if user is viewing a specific chat
    NotificationService.setIsViewingChatCallback((chatId) {
      // Check if user is currently viewing this chat
      return state.currentSingleChatId == chatId;
    });
  }

  Future<void> _getCurrentUserId() async {
    _currentUserId = null;
    final userInfo = await StorageServices.read("userInfo");
    _currentUserId = userInfo?['UserId'];
    _currentUserName = userInfo?['UserName'];
    state = state.copyWith(
        currentUserId: _currentUserId, currentUserName: _currentUserName);
  }

  void connectToSocket() {
    _getCurrentUserId();
    _socketService.connect();

    if (_socketService.isConnected) {
      state = state.copyWith(isConnected: true);
      if (_currentUserId != null) {
        _socketService.emit('register', _currentUserId);
      }
    }

    _socketService.on('connect', (_) {
      log('✅ Connected to socket server successfully!');
      state = state.copyWith(isConnected: true);
      if (_currentUserId != null) {
        _socketService.emit('register', _currentUserId);
      } else {
        log('⚠️ Warning: _currentUserId is null, cannot join user room');
      }
    });

    socket.onDisconnect((reason) {
      log('Disconnected from socket server');
      state = state.copyWith(isConnected: false);
    });

    socket.on('messageseenbyreceiver', (data) {
      print("callmessageseenbyreceiver");
      _handleMessageSeenByReceiver(data);
    });

    socket.on('editMessageUpdated', (data) {
      log('📝 Message edited event received: $data');
      _handleMessageEdited(data);
    });

    socket.on('deleteMessageUpdated', (data) {
      log('Message deleted event received: $data');
    });

    socket.onConnectError((error) {
      log('Socket connection error: $error');
      state = state.copyWith(isConnected: false);
    });

    socket.on('typing_response', (data) {
      _handleTypingEvent(data);
    });

    socket.on('stop_typing_response', (data) {
      _handleStopTypingEvent(data);
    });

    // MARK: - Message Receiving
    socket.on('receive_message', (data) {
      log("📩 receive_message event received - Data: ${data.toString().substring(0, data.toString().length > 100 ? 100 : data.toString().length)}...");
      _handleIncomingMessage(data);
    });
  }

  // Future<void> markMessagesAsSeen({
  //   required int otherUserId,
  //   required bool isGroupChat,
  //   int? groupId,
  // }) async {
  //   try {
  //     final currentUserId = state.currentUserId;
  //     if (currentUserId == null) return;
  //     await markAllMessagesFromSenderAsSeen(
  //       senderId: otherUserId,
  //       receiverId: currentUserId,
  //     );
  //
  //     log('✅ Messages marked as seen');
  //   } catch (e) {
  //     log('Failed to mark messages as seen: $e');
  //   }
  // }

// Method 2: Mark all messages from a specific sender as seen
//   Future<void> markAllMessagesFromSenderAsSeen({
//     required int senderId,
//     required int receiverId,
//   }) async {
//     try {
//       log('📝 Marking all messages from sender $senderId as seen');
//
//       final currentUserId = state.currentUserId;
//       if (currentUserId == null) return;
//
//       // Get all unread messages from this sender
//       final unreadMessages = state.messages.where((msg) {
//         return msg.senderID == senderId &&
//             msg.receiverID == receiverId &&
//             !msg.isSeenByReceiver;
//       }).toList();
//
//       if (unreadMessages.isEmpty) {
//         log('ℹ️ No unread messages found from sender $senderId');
//         return;
//       }
//
//       log('📊 Found ${unreadMessages.length} unread messages to mark as seen');
//
//       // Update local state first (optimistic update)
//       final updatedMessages = List<Message>.from(state.messages);
//
//       for (int i = 0; i < updatedMessages.length; i++) {
//         final message = updatedMessages[i];
//         if (message.senderID == senderId && message.receiverID == receiverId && !message.isSeenByReceiver) {
//           updatedMessages[i] = message.copyWith(
//             isSeenByReceiver: true,
//           );
//         }
//       }
//
//       state = state.copyWith(messages: updatedMessages);
//       log('✅ Updated local state for ${unreadMessages.length} messages');
//
//       // Update contact status if you have this method
//       _updateContactSeenStatus(
//         senderId: senderId,
//         receiverId: receiverId,
//       );
//
//       // Call API to notify server - use the existing endpoint
//       final response = await ApiService().post(
//         '/chat/messages/seenbyreceiver',
//         {
//           'senderid': senderId,
//           'receiverid': receiverId,
//         },
//       );
//
//       if (response.data == null) {
//         log('⚠️ No response data received for batch seen');
//         return;
//       }
//       // Handle encrypted response
//       dynamic result = response.data;
//       final encryptedData = response.data['encryptedData'];
//       final iv = response.data['iv'];
//
//       if (encryptedData != null && iv != null) {
//         result = await ApiService().decryptData(encryptedData, iv);
//       }
//
//       final messageData = result['message'] ?? result;
//       log('✅ All messages from sender marked as seen');
//     } catch (e, stackTrace) {
//       log('Stack trace: $stackTrace');
//     }
//   }

  // void updateMessageSeenStatus({required int? messageId, required bool isSeenByReceiver}) {
  //   if (!mounted) return;
  //
  //   try {
  //     log('🔄 Updating message $messageId: isSeenByReceiver=$isSeenByReceiver');
  //     // Find the message
  //     final index = state.messages.indexWhere((msg) => msg.messageID == messageId);
  //     if (index == -1) {
  //       log('⚠️ Message not found: $messageId');
  //       return;
  //     }
  //     // Get original message
  //     final originalMessage = state.messages[index];
  //     // If already in correct state, no need to update
  //     if (originalMessage.isSeenByReceiver == isSeenByReceiver) {
  //       log('✅ Message already has correct status');
  //       return;
  //     }
  //
  //     // Update ONLY isSeenByReceiver, preserve all other fields
  //     final updatedMessage = originalMessage.copyWith(
  //       isSeenByReceiver: isSeenByReceiver,
  //       isSeenBySender: originalMessage.isSeenBySender, // Preserve sender status
  //     );
  //
  //     // Create new list preserving exact order and structure
  //     final updatedMessages = List<Message>.from(state.messages);
  //     updatedMessages[index] = updatedMessage;
  //
  //     // Update state without triggering chat list refresh to prevent message collapse
  //     state = state.copyWith(messages: updatedMessages);
  //
  //     log('✅ Updated message $messageId. isSeenByReceiver: ${originalMessage.isSeenByReceiver} -> $isSeenByReceiver (no chat list refresh)');
  //
  //   } catch (e) {
  //     log('❌ Error updating message: $e');
  //   }
  // }

  void _handleMessageSeenByReceiver(dynamic data) {
    log('📩 _handleMessageSeenByReceiver called with data type: ${data.runtimeType}');

    final messageId = _extractMessageId(data);
    if (messageId == null) {
      log('❌ Could not extract message ID from messageseenbyreceiver event');
      return;
    }

    log('🔍 Looking for message with ID: $messageId in ${state.messages.length} messages');

    final index = state.messages.indexWhere((m) => m.messageID == messageId);

    if (index == -1) {
      log('⚠️ Message $messageId not found in current messages list');
      return;
    }

    final oldMessage = state.messages[index];

    if (oldMessage.isSeenByReceiver == true) {
      log('ℹ️ Message $messageId already marked as seen, skipping');
      return;
    }

    log('✅ Updating message $messageId to seen status');
    final updatedMessages = List<Message>.from(state.messages);

    updatedMessages[index] = oldMessage.copyWith(isSeenByReceiver: true);

    state = state.copyWith(messages: updatedMessages);

    // 🎯 Update chat list seen status as well
    log('📝 Updating chat list seen status for message: $messageId');
    _updateChatListSeenStatus(
        messageId, oldMessage.senderID, oldMessage.receiverID);

    log('🎉 Successfully updated message $messageId seen status on sender side');
  }

  void markMessageSeen(int messageId) {
    if (!mounted) return;

    print('🔍 Marking message as seen locally: $messageId');

    final index = state.messages.indexWhere((m) => m.messageID == messageId);
    if (index == -1) {
      print('⚠️ Message not found: $messageId');
      return;
    }

    final msg = state.messages[index];
    if (msg.isSeenByReceiver == true) {
      print('ℹ️ Message already marked as seen: $messageId');
      return;
    }

    // Update local state (like React: messageContent.IsSeenByReceiver = true)
    final updated = List<Message>.from(state.messages);
    updated[index] = msg.copyWith(isSeenByReceiver: true);

    state = state.copyWith(messages: updated);
    print('✅ Message marked as seen locally: $messageId');
  }

  int? _extractMessageId(dynamic data) {
    try {
      if (data == null) {
        log('⚠️ _extractMessageId: data is null');
        return null;
      }

      Map<String, dynamic> map;
      if (data is Map<String, dynamic>) {
        map = data;
      } else if (data is Map) {
        map = Map<String, dynamic>.from(data);
      } else {
        log('⚠️ _extractMessageId: data is not a Map, type: ${data.runtimeType}');
        return null;
      }

      // Log the structure for debugging
      log('🔍 _extractMessageId: Checking data structure: ${map.keys.toList()}');

      // Try multiple possible structures
      int? messageId;

      // Structure 1: Direct MessageID
      if (map['MessageID'] != null) {
        messageId = int.tryParse(map['MessageID']?.toString() ?? '');
        if (messageId != null) {
          log('✅ Found MessageID directly: $messageId');
          return messageId;
        }
      }

      // Structure 2: message.MessageID
      if (map['message'] is Map) {
        final messageMap = Map<String, dynamic>.from(map['message'] as Map);
        if (messageMap['MessageID'] != null) {
          messageId = int.tryParse(messageMap['MessageID']?.toString() ?? '');
          if (messageId != null) {
            log('✅ Found MessageID in message: $messageId');
            return messageId;
          }
        }

        // Structure 3: message.message.MessageID (nested)
        if (messageMap['message'] is Map) {
          final nestedMap =
              Map<String, dynamic>.from(messageMap['message'] as Map);
          if (nestedMap['MessageID'] != null) {
            messageId = int.tryParse(nestedMap['MessageID']?.toString() ?? '');
            if (messageId != null) {
              log('✅ Found MessageID in nested message: $messageId');
              return messageId;
            }
          }
        }
      }

      log('❌ Could not extract MessageID from data');
      return null;
    } catch (e) {
      log('❌ Error extracting message ID: $e');
      return null;
    }
  }

  // 🎯 Update chat list seen status when a message is marked as seen
  void _updateChatListSeenStatus(
      int messageId, int? senderId, int? receiverId) {
    if (!mounted) return;

    try {
      final currentUserId = state.currentUserId;
      if (currentUserId == null || senderId == null || receiverId == null) {
        return;
      }

      // Find the chat with this user
      final otherUserId = senderId == currentUserId ? receiverId : senderId;
      final chatIndex =
          state.chats.indexWhere((chat) => chat.userID == otherUserId);

      if (chatIndex != -1) {
        final chat = state.chats[chatIndex];

        // Only update if this is the last message
        if (chat.messageID == messageId) {
          log('🔄 Updating chat list seen status for message: $messageId (WITHOUT reordering)');

          final updatedChat = chat.copyWith(
            isSeenByReceiver: true,
          );

          // 🎯 CRITICAL: Update in place WITHOUT sorting to prevent list reordering
          final updatedChats = List<ChatUser>.from(state.chats);
          updatedChats[chatIndex] = updatedChat;

          if (mounted) {
            state = state.copyWith(chats: updatedChats);
            log('✅ Chat list updated with seen status (order preserved)');
          }
        } else {
          log('ℹ️ Message $messageId is not the last message in chat, skipping chat list update');
        }
      } else {
        log('⚠️ Chat not found for otherUserId: $otherUserId');
      }
    } catch (e) {
      log('Error updating chat list seen status: $e');
    }
  }

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is String) return int.tryParse(value);
    return null;
  }

  void _updateMessageSeenStatus({
    required int messageId,
    bool isSeenBySender = false,
    bool isSeenByReceiver = false,
  }) {
    if (!mounted) return;

    try {
      log('🔄 Updating message status: $messageId');

      // Find index of message to update
      final index =
          state.messages.indexWhere((msg) => msg.messageID == messageId);

      print("index$index");
      if (index != -1) {
        log('📝 Found message at index $index');

        // Create updated message
        final originalMessage = state.messages[index];
        final updatedMessage = originalMessage.copyWith(
          isSeenBySender: isSeenBySender || originalMessage.isSeenBySender,
          isSeenByReceiver:
              isSeenByReceiver || originalMessage.isSeenByReceiver,
        );

        // Create new list with updated message at same position
        final updatedMessages = List<Message>.from(state.messages);
        updatedMessages[index] = updatedMessage;

        // Update state
        state = state.copyWith(messages: updatedMessages);
      } else {
        log('⚠️ Message $messageId not found in list of ${state.messages.length} messages');
      }
    } catch (e, stackTrace) {
      log('Stack trace: $stackTrace');
    }
  }

  void startTyping({
    required int senderId,
    required String senderName,
    required int receiverId,
    required int? groupId,
    required bool isGroupChat,
  }) {
    _typingTimer?.cancel();

    final typingData = {
      'senderID': senderId,
      'senderName': senderName,
      'receiverID': receiverId,
      'receiverName': "",
      'groupID': groupId,
      'isGroupChat': isGroupChat,
    };

    log('⌨️ Emitting start_typing: senderId=$senderId, receiverId=$receiverId, isGroup=$isGroupChat');
    socket.emit('typing_response', {
      "senderID": 6,
      "senderName": "Ponraj",
      "receiverID": 61,
      "receiverName": "Ponraj",
      "groupID": null,
      "isGroupChat": false
    });

    // Auto-stop typing after 3 seconds (same as React)
    _typingTimer = Timer(Duration(seconds: 3), () {
      stopTyping(
        senderId: senderId,
        senderName: senderName,
        receiverId: receiverId,
        groupId: groupId,
        isGroupChat: isGroupChat,
      );
    });
  }

  void stopTyping({
    required int senderId,
    required String senderName,
    required int receiverId,
    required int? groupId,
    required bool isGroupChat,
  }) {
    _typingTimer?.cancel();
    _typingTimer = null;
    final typingData = {
      'senderID': senderId,
      'senderName': senderName,
      'receiverID': receiverId,
      'receiverName': "",
      'groupID': groupId,
      'isGroupChat': isGroupChat,
    };

    log('⌨️ Emitting stop_typing: senderId=$senderId, receiverId=$receiverId, isGroup=$isGroupChat');
    socket.emit('stop_typing', typingData);
  }

  void _handleTypingEvent(dynamic data) {
    // Check if the notifier is still mounted before updating state
    if (!mounted) return;

    try {
      Map<String, dynamic> typingData;

      if (data is String) {
        typingData = Map<String, dynamic>.from(jsonDecode(data));
      } else if (data is Map<String, dynamic>) {
        typingData = data;
      } else if (data is Map) {
        typingData = Map<String, dynamic>.from(data);
      } else {
        log('⌨️ Invalid typing data format: ${data.runtimeType}');
        return;
      }

      final bool isGroupChat = typingData['isGroupChat'] ?? false;
      final int senderId =
          typingData['senderID'] ?? typingData['senderId'] ?? 0;
      final String senderName = typingData['senderName'] ?? '';

      log('⌨️ Received typing_response: senderId=$senderId, senderName=$senderName, isGroup=$isGroupChat');

      if (isGroupChat) {
        final int? groupId = typingData['groupID'] ?? typingData['groupId'];
        log('⌨️ Group typing: groupId=$groupId, currentGroupId=${state.currentGroupId}');
        if (groupId == state.currentGroupId && mounted) {
          state = state.copyWith(
            typingStatus: '$senderName is typing...',
            typingUserId: senderId,
          );
          log('✅ Updated typing status: $senderName is typing...');
        }
      } else {
        final int? receiverId = typingData['receiverID'];
        log('⌨️ Single chat typing: receiverId=$receiverId, currentUserId=${state.currentUserId}');
        if (receiverId == state.currentUserId && mounted) {
          state = state.copyWith(
            typingStatus: '$senderName is typing...',
            typingUserId: senderId,
          );
          log('✅ Updated typing status: $senderName is typing...');
        } else {
          log('⌨️ Typing not for current chat (receiverId=$receiverId, currentUserId=${state.currentUserId})');
        }
      }
    } catch (e) {
      log('❌ Error handling typing event: $e');
    }
  }

  void _handleStopTypingEvent(dynamic data) {
    // Check if the notifier is still mounted before updating state
    if (!mounted) return;

    try {
      Map<String, dynamic> typingData;

      if (data is String) {
        typingData = Map<String, dynamic>.from(jsonDecode(data));
      } else if (data is Map<String, dynamic>) {
        typingData = data;
      } else if (data is Map) {
        typingData = Map<String, dynamic>.from(data);
      } else {
        log('⌨️ Invalid stop typing data format: ${data.runtimeType}');
        return;
      }

      final bool isGroupChat = typingData['isGroupChat'] ?? false;
      final int senderId =
          typingData['senderID'] ?? typingData['senderId'] ?? 0;

      log('⌨️ Received stop_typing_response: senderId=$senderId, isGroup=$isGroupChat');

      if (isGroupChat) {
        final int? groupId = typingData['groupID'] ?? typingData['groupId'];
        log('⌨️ Group stop typing: groupId=$groupId, currentGroupId=${state.currentGroupId}');
        if (groupId == state.currentGroupId && mounted) {
          state = state.copyWith(
            typingStatus: "",
            typingUserId: null,
          );
          log('✅ Cleared typing status');
        }
      } else {
        final int? receiverId = typingData['receiverID'];
        log('⌨️ Single chat stop typing: receiverId=$receiverId, currentUserId=${state.currentUserId}');
        if (receiverId == state.currentUserId && mounted) {
          state = state.copyWith(
            typingStatus: "",
            typingUserId: null,
          );
          log('✅ Cleared typing status');
        } else {
          log('⌨️ Stop typing not for current chat (receiverId=$receiverId, currentUserId=${state.currentUserId})');
        }
      }
    } catch (e) {
      log('❌ Error handling stop typing event: $e');
    }
  }

  Future<void> loadMessages(String chatId, int userId, {int? offset}) async {
    // FIX 1: Check if already loading THIS specific offset
    if (state.chatMsgLoading && state.currentChatId == chatId) {
      print("⏸️ Already loading messages for this chat");
      return;
    }
    // FIX 2: Default offset should be 0 for first load
    final currentOffset = offset ?? 0;
    final bool isLoadingOlderMessages = offset != null && offset != 0;

    // FIX 3: Don't clear messages when loading older ones
    state = state.copyWith(
      chatMsgLoading: true,
      currentChatId: chatId,
      error: null,
      messages: [],
    );

    try {
      _joinChatInBackground(chatId);
      final response = await ApiService().post('/chat/messages/single/list', {
        "SelectedUserId": userId,
        "offset": currentOffset
      }).timeout(const Duration(seconds: 30));

      if (response.data == null) throw Exception('No response data received');
      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData == null || iv == null) {
        throw Exception('Missing encrypted data or IV');
      }

      final result = await ApiService().decryptData(encryptedData, iv);
      List<dynamic> rawMessages = [];
      int? nextOffset;

      if (result is Map) {
        if (result['message'] == 'No chat found between users') {
          state = state.copyWith(
            messages: [],
            chatMsgLoading: false,
            nextOffset: null,
            hasMoreMessages: false,
            error: null,
          );
          return;
        }

        // FIX 4: Extract messages - check your actual API response
        if (result['messages'] is List) {
          rawMessages = result['messages'] as List<dynamic>;
        } else if (result['data'] is List) {
          rawMessages = result['data'] as List<dynamic>;
        } else if (result['Messages'] is List) {
          rawMessages = result['Messages'] as List<dynamic>;
        } else {
          for (var key in result.keys) {
            if (result[key] is List) {
              rawMessages = result[key] as List<dynamic>;
              break;
            }
          }
        }

        // FIX 5: Extract nextOffset - check different possible key names
        nextOffset = result['nextOffset'] as int?;
        nextOffset ??= result['NextOffset'] as int?;
        nextOffset ??= result['next_offset'] as int?;
      } else if (result is List) {
        rawMessages = result;
      }

      // Parse messages
      List<Message> messagesList = [];
      for (final m in rawMessages) {
        try {
          if (m is Map<String, dynamic> || m is Map) {
            final typedMap = Map<String, dynamic>.from(m as Map);
            final message = Message.fromJson(typedMap);
            log('📨 Parsed message ${message.messageID}: replyTo=${message.replyTo?.messageID}');
            messagesList.add(message);
          }
        } catch (e) {
          log('Error parsing message: $e');
        }
      }

      if (messagesList.isEmpty) {
        state = state.copyWith(
          chatMsgLoading: false,
          nextOffset: null,
          hasMoreMessages: false,
          error: null,
        );
        return;
      }

      // Process decryption
      final chatKeysState = ref.read(chatKeysProvider);
      List<Message> decryptedMessages = await _processMessagesInBatches(
        messagesList,
        chatKeysState.senderKeys?.privateKey,
      );

      log("decryptedMessagesreply${decryptedMessages.last.replyTo?.content}");

      // FIX 6: Sort correctly for reverse scroll
      // Newest messages should be at the END of the list
      decryptedMessages.sort((a, b) => a.sentAt.compareTo(b.sentAt));

      // FIX 7: Combine messages correctly
      List<Message> combinedMessages;
      if (isLoadingOlderMessages && state.messages.isNotEmpty) {
        // For reverse scroll: older messages go at the BEGINNING
        // Since ListView is reversed, beginning = top of screen
        combinedMessages = [...decryptedMessages, ...state.messages];
      } else {
        combinedMessages = decryptedMessages;
      }

      // FIX 8: Update pagination state correctly
      final hasMore = nextOffset != null && messagesList.isNotEmpty;

      state = state.copyWith(
        messages: combinedMessages,
        chatMsgLoading: false,
        nextOffset: nextOffset,
        hasMoreMessages: hasMore,
        error: null,
      );

      // 🎯 Mark messages as seen when chat screen opens
      if (!isLoadingOlderMessages && state.isLiveScreen) {
        // Only mark as seen on initial load when user is viewing the chat
        await _markMessagesAsSeenOnOpen(userId, combinedMessages);
      }
    } catch (error) {
      log('Error loading messages: $error');
      state = state.copyWith(
        chatMsgLoading: false,
        error: 'Failed to load messages: ${error.toString()}',
      );
    }
  }

  Future<void> loadOlderMessages(String chatId, int userId) async {
    if (state.chatMsgLoading ||
        !state.hasMoreMessages ||
        state.nextOffset == null ||
        state.nextOffset == 0) {
      return;
    }
    await loadMessages(chatId, userId, offset: state.nextOffset);
  }

  Future<void> loadGroupMessages(int groupId) async {
    state = state.copyWith(
      grpMsgLoading: true,
      currentGroupId: groupId,
      error: null,
    );

    try {
      final response = await ApiService().post('/chat/groups/messagelist', {
        "groupId": groupId,
        "userId": _currentUserId,
      }).timeout(const Duration(seconds: 30));

      if (response.data == null) {
        throw Exception('No response data received');
      }

      if (response.statusCode == 404) {
        state = state.copyWith(
          groupMessages: [],
          grpMsgLoading: false,
          error: null,
        );
        return;
      }

      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];
      dynamic decryptedData;
      if (encryptedData != null && iv != null) {
        decryptedData = await ApiService().decryptData(encryptedData, iv);
      } else {
        decryptedData = response.data;
      }
      List<dynamic> messagesData = [];
      // Extract the messages list from different possible response structures
      if (decryptedData is Map) {
        if (decryptedData.containsKey('messageList')) {
          messagesData = decryptedData['messageList'] as List;
        } else if (decryptedData.containsKey('messages')) {
          messagesData = decryptedData['messages'] as List;
        } else if (decryptedData.containsKey('data')) {
          messagesData = decryptedData['data'] as List;
        }
      } else if (decryptedData is List) {
        messagesData = decryptedData;
      }

      List<GroupMessage> messagesList = [];
      for (var m in messagesData) {
        try {
          Map<String, dynamic> messageJson;

          if (m is Map<String, dynamic>) {
            messageJson = m;
          } else if (m is Map) {
            messageJson = Map<String, dynamic>.from(m);
          } else if (m is String) {
            try {
              messageJson = Map<String, dynamic>.from(jsonDecode(m));
            } catch (e) {
              continue;
            }
          } else {
            continue;
          }

          // Convert to GroupMessage
          final groupMessage = GroupMessage.fromJson(messageJson);
          messagesList.add(groupMessage);
        } catch (e, stackTrace) {
          continue;
        }
      }

      // Get encryption keys
      final chatKeysState = ref.read(chatKeysProvider);
      final senderPrivateKey = chatKeysState.senderKeys?.privateKey;
      final currentUserId = state.currentUserId;

      // Decrypt messages
      List<GroupMessage> decryptedMessages = [];
      for (var groupMessage in messagesList) {
        try {
          // Check if message is encrypted
          final isEncrypted = groupMessage.iv != null &&
              groupMessage.iv!.isNotEmpty &&
              (groupMessage.encryptedAesKeyForSender != null ||
                  (groupMessage.groupReceivers != null &&
                      groupMessage.groupReceivers!.isNotEmpty));

          if (!isEncrypted) {
            decryptedMessages.add(groupMessage);
            continue;
          }

          if (senderPrivateKey == null || senderPrivateKey.isEmpty) {
            decryptedMessages.add(groupMessage.copyWith(
              content: '[Encrypted - Waiting for keys]',
            ));
            continue;
          }

          if (currentUserId == null) {
            decryptedMessages.add(groupMessage.copyWith(
              content: '[Encrypted - User not identified]',
            ));
            continue;
          }

          // Create proper structure for decryption
          final Map<String, dynamic> messageForDecryption = {
            'messageID': groupMessage.messageID,
            'senderID': groupMessage.senderID,
            'content': groupMessage.content,
            'iv': groupMessage.iv,
            'encryptedAesKeyForSender': groupMessage.encryptedAesKeyForSender,
            'groupReceivers': groupMessage.groupReceivers
                ?.map((receiver) => {
                      'receiverId': receiver['receiverId']?.toString(),
                      'encryptedAesKey':
                          receiver['encryptedAesKey']?.toString(),
                    })
                .toList(),
          };

          log("_decryptGroupMessageSafe${messageForDecryption['groupReceivers']}");

          // Decrypt the message
          final decryptedContent = await _decryptGroupMessageSafe(
            messageData: messageForDecryption,
            privateKey: senderPrivateKey,
            currentUserId: currentUserId,
          );

          if (decryptedContent.isNotEmpty) {
            // 🎯 Parse reply data from decrypted content
            String displayContent = decryptedContent;
            ReplyToMessage? replyTo;

            try {
              final decoded = jsonDecode(decryptedContent);
              if (decoded is Map && decoded.containsKey('text')) {
                displayContent = decoded['text'] ?? '';
                // Parse replyTo if present in the decrypted content
                if (decoded.containsKey('replyTo') &&
                    decoded['replyTo'] != null) {
                  try {
                    replyTo = ReplyToMessage.fromJson(
                        Map<String, dynamic>.from(decoded['replyTo']));
                  } catch (e) {
                    log('Error parsing replyTo in loadGroupMessages: $e');
                  }
                }
              }
            } catch (e) {
              // Not JSON, use as-is
              displayContent = decryptedContent;
            }

            decryptedMessages.add(groupMessage.copyWith(
              content: displayContent,
              replyTo: replyTo,
            ));
          } else {
            decryptedMessages.add(groupMessage.copyWith(
              content: '',
            ));
          }
        } catch (e, stackTrace) {
          // Add the original message with error indicator
          decryptedMessages.add(groupMessage.copyWith(
            content: '',
          ));
        }
      }

      // Sort messages chronologically (oldest first)
      decryptedMessages.sort((a, b) => a.sentAt.compareTo(b.sentAt));

      state = state.copyWith(
        groupMessages: decryptedMessages,
        grpMsgLoading: false,
        error: null,
      );
    } catch (error, stackTrace) {
      state = state.copyWith(
        grpMsgLoading: false,
        error: 'Failed to load group messages: ${error.toString()}',
      );
    }
  }

  Future<String> _decryptGroupMessageSafe({
    required Map<String, dynamic> messageData,
    required String privateKey,
    required int currentUserId,
  }) async {
    try {
      // Extract data
      final content = messageData['content']?.toString() ?? '';
      final iv = messageData['iv']?.toString();
      final encryptedAesKeyForSender =
          messageData['encryptedAesKeyForSender']?.toString();
      final groupReceivers = messageData['groupReceivers'] as List<dynamic>?;
      if (content.isEmpty) {
        return '[Empty message]';
      }

      if (iv == null || iv.isEmpty) {
        return content; // Return original content if not encrypted
      }

      // Find the correct encrypted AES key
      String? encKeyB64;
      final currentUserIdStr = currentUserId.toString();

      // Check group receivers first
      if (groupReceivers != null && groupReceivers.isNotEmpty) {
        for (var receiver in groupReceivers) {
          try {
            final receiverId = receiver['receiverId']?.toString();
            final encryptedKey = receiver['encryptedAesKey']?.toString();

            if (receiverId == currentUserIdStr &&
                encryptedKey != null &&
                encryptedKey.isNotEmpty) {
              encKeyB64 = encryptedKey;
              break;
            }
          } catch (e) {
            continue;
          }
        }
      }

      // Check if current user is the sender
      if ((encKeyB64 == null || encKeyB64.isEmpty) &&
          messageData['senderID']?.toString() == currentUserIdStr) {
        encKeyB64 = encryptedAesKeyForSender;
        if (encKeyB64 != null && encKeyB64.isNotEmpty) {}
      }

      if (encKeyB64 == null || encKeyB64.isEmpty) {
        return '[decryption key]';
      }

      // Decrypt using your existing EncryptServices
      final decryptedResult = await EncryptServices.decryptMessageGroup(
        messageData: Message(
          messageID: messageData['messageID'] ?? 0,
          senderID: messageData['senderID'] ?? 0,
          receiverID: 0,
          content: content,
          iv: iv,
          encryptedAesKeyForSender: encryptedAesKeyForSender,
          groupReceivers: groupReceivers
              ?.map((e) => Map<String, String>.from({
                    'receiverId': e['receiverId']?.toString(),
                    'encryptedAesKey': e['encryptedAesKey']?.toString(),
                  }))
              .toList(),
          attachment: '',
          uploadedUrls: [],
          sentAt: DateTime.now(),
        ),
        privateKeyRef: privateKey,
        currentUserId: currentUserId,
      );

      log("decryptedResultforgrp$decryptedResult");

      return decryptedResult['text'] ?? '';
    } catch (e, stackTrace) {
      return '[Decryption error]';
    }
  }

  Future<void> createGroup({
    required String groupName,
    required List<String> memberIds,
  }) async {
    state = state.copyWith(isCreatingGroup: true, error: null);
    try {
      final payload = {
        "GroupName": groupName,
        "Username": memberIds,
        "CreatedAt": DateTime.now().toIso8601String(),
        "CreatedBy": state.currentUserId,
      };
      final response = await ApiService().post('/chat/groups/create', payload);

      if (response.data == null) {
        throw Exception('No response data received');
      }

      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      dynamic decrypted;
      if (encryptedData != null && iv != null) {
        decrypted =
            ApiService().decryptData(encryptedData as String, iv as String);
      } else {
        decrypted = response.data;
      }

      if (decrypted is Map<String, dynamic> && decrypted.containsKey('group')) {
        final newGroup = GroupChat.fromJson(decrypted['group']);
        final updatedGroups = List<GroupChat>.from(state.groups)
          ..insert(0, newGroup);
        state = state.copyWith(groups: updatedGroups, isCreatingGroup: true);
      } else {
        await loadGroups();
        state = state.copyWith(isCreatingGroup: false);
      }
    } catch (error) {
      log('Error creating group: $error');
      state = state.copyWith(
        isCreatingGroup: false,
        error: 'Failed to create group: ${error.toString()}',
      );
      rethrow;
    }
  }

  Message _mapToMessage(dynamic data) {
    if (data is! Map<String, dynamic>) {
      throw ArgumentError('Invalid message payload');
    }

    return Message(
      messageID: data['MessageID'] ??
          data['messageID'] ??
          DateTime.now().millisecondsSinceEpoch,
      senderID: data['SenderID'] ?? data['senderID'] ?? 0,
      receiverID: data['ReceiverID'] ?? data['receiverID'] ?? 0,
      content: data['Content'] ?? data['content'] ?? '',
      attachment: data['attachment'] ?? '',
      uploadedUrls: data['uploadedUrls'] ?? [],
      sentAt: data['SentAt'] != null
          ? DateTime.parse(data['SentAt'])
          : data['sentAt'] != null
              ? DateTime.parse(data['sentAt'])
              : DateTime.now(),
      isDeleted: data['IsDeleted'] ?? data['isDeleted'] ?? false,
      isPinned: data['IsPinned'] ?? data['isPinned'] ?? false,
      isSeenBySender: data['IsSeenBySender'] ?? data['isSeenBySender'] ?? true,
      isSeenByReceiver:
          data['IsSeenByReceiver'] ?? data['isSeenByReceiver'] ?? false,
      chatID: data['ChatID'] ?? data['chatID'],
      type: _stringToMessageType(data['type'] ?? 'text'),
      isGroup: data['isGroupChat'] ?? data['isGroup'] ?? false,
      iv: data['iv'],
      encryptedAesKeyForSender: data['encryptedAesKeyForSender'],
      encryptedAesKeyForReceiver: data['encryptedAesKeyForReceiver'],
      groupReceivers: data['groupReceiversKeys'] != null
          ? (data['groupReceiversKeys'] as List)
              .map((e) => Map<String, String>.from(e))
              .toList()
          : null,
      isSending: data['isSending'] ?? false,
      error: data['error'],
    );
  }

  GroupMessage _mapToGroupMessage(dynamic data) {
    if (data is! Map<String, dynamic>) {
      throw ArgumentError('Invalid group message payload');
    }

    return GroupMessage(
      messageID: data['MessageID'] ?? data['messageID'] ?? 0,
      chatID: data['ChatID'] ??
          data['chatID'] ??
          data['groupID'] ??
          data['GroupID'] ??
          0,
      senderID: data['SenderID'] ?? data['senderID'] ?? 0,
      receiverID: data['ReceiverID'] ?? data['receiverID'],
      attachment: data['attachment'] ?? '',
      uploadedUrls: data['uploadedUrls'] ?? [],
      content: data['Content'] ?? data['content'] ?? '',
      sentAt: data['SentAt'] != null
          ? DateTime.parse(data['SentAt'])
          : data['sentAt'] != null
              ? DateTime.parse(data['sentAt'])
              : DateTime.now(),
      isDeleted: data['IsDeleted'] ?? data['isDeleted'] ?? false,
      isPinned: data['IsPinned'] ?? data['isPinned'] ?? false,
      isSeenBySender: data['IsSeenBySender'] ?? data['isSeenBySender'] ?? true,
      isSeenByReceiver:
          data['IsSeenByReceiver'] ?? data['isSeenByReceiver'] ?? false,
      groupID: data['groupID'] ?? data['GroupID'] ?? 0,
      isSeenAll: data['isSeenAll'] ?? data['IsSeenAll'] ?? 0,
      author: data['author'] ?? data['Author'] ?? 'Unknown',
      iv: data['iv'],
      encryptedAesKeyForSender: data['encryptedAesKeyForSender'],
      groupReceivers: data['groupReceiversKeys'] != null
          ? (data['groupReceiversKeys'] as List)
              .map((e) => (e as Map).map(
                  (key, value) => MapEntry(key.toString(), value.toString())))
              .toList()
          : null,
    );
  }

  void _handleIncomingMessage(dynamic data) async {
    if (!mounted) return;

    try {
      log("📩 ========== RECEIVING MESSAGE ==========");
      if (data == null) {
        return;
      }

      final chatKeysState = ref.read(chatKeysProvider);
      final senderPrivateKey = await chatKeysState.senderKeys?.privateKey;
      final currentUserId = state.currentUserId;
      if (senderPrivateKey == null) {
        return;
      }

      if (currentUserId == null) {
        return;
      }

      // Convert data to Map
      Map<String, dynamic> messageMap;
      if (data is String) {
        try {
          messageMap = Map<String, dynamic>.from(jsonDecode(data));
          log('✅ Successfully parsed JSON');
        } catch (e) {
          return;
        }
      } else if (data is Map<String, dynamic>) {
        messageMap = data;
      } else if (data is Map) {
        messageMap = Map<String, dynamic>.from(data);
      } else {
        return;
      }

      // Log message ID for tracking
      final messageId =
          messageMap['MessageID'] ?? messageMap['messageID'] ?? 'unknown';
      log('📨 Processing message ID: $messageId currentUserId: $currentUserId');

      // Check if this is a group message or individual message
      final isGroupChat =
          messageMap['isGroupChat'] ?? messageMap['isGroup'] ?? false;
      if (isGroupChat) {
        await _handleGroupMessageData(
            messageMap, senderPrivateKey, currentUserId);
      } else {
        await _handleIndividualMessageData(
            messageMap, senderPrivateKey, currentUserId);
        // loadSingleChatUsers();
      }
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          error: 'Failed to process incoming message: ${e.toString()}',
        );
      }
    }
  }

  Future<void> _handleIndividualMessageData(Map<String, dynamic> messageMap,
      String senderPrivateKey, int currentUserId) async {
    try {
      Message message = Message.fromJson(messageMap);
      if (message.receiverID == null) {
        return;
      }
      final receiverIdInt =
          int.tryParse(message.receiverID.toString()) ?? message.receiverID;
      final currentUserIdInt =
          int.tryParse(currentUserId.toString()) ?? currentUserId;

      log('🔍 Type-safe comparison: receiverIdInt=$receiverIdInt vs currentUserIdInt=$currentUserIdInt');

      // if (receiverIdInt != currentUserIdInt) {
      //   log('⛔ MESSAGE WILL BE IGNORED AND NOT DISPLAYED');
      //   return;
      // }

      Map<String, dynamic> decryptedContent;
      ReplyToMessage? replyTo;

      final isEncrypted = message.iv != null &&
          (message.encryptedAesKeyForSender != null ||
              message.encryptedAesKeyForReceiver != null);

      if (!isEncrypted) {
        decryptedContent = {'text': message.content};
      } else {
        decryptedContent = await EncryptServices.decryptMessage(
          message,
          senderPrivateKey,
          currentUserId,
        );
      }

      if ((decryptedContent['text'] == null)) {
        decryptedContent = {'text': '[Decryption Failed]'};
      }

      // 🎯 Parse the decrypted content - it may be a JSON object with text + replyTo
      String actualContent = decryptedContent['text'] ?? '';
      try {
        final parsedContent = jsonDecode(actualContent);
        if (parsedContent is Map && parsedContent.containsKey('text')) {
          // Content is an object with text + replyTo
          actualContent = parsedContent['text'] ?? '';
          if (parsedContent['replyTo'] != null) {
            replyTo = ReplyToMessage.fromJson(
                Map<String, dynamic>.from(parsedContent['replyTo']));
          }
        }
      } catch (e) {
        // Content is just a plain string, not JSON
        log('Content is plain text, not JSON object');
      }

      // Determine the other user ID (for chat identification)
      final otherUserId = message.senderID == currentUserId
          ? message.receiverID
          : message.senderID;

      // Check if user is currently viewing this specific chat
      final isCurrentlyViewingThisChat =
          state.currentSingleChatUserId == otherUserId;
      final isMessageFromCurrentUser = message.senderID == currentUserId;

      // Calculate seen status
      bool isSeenBySender = message.isSeenBySender;
      bool isSeenByReceiver = message.isSeenByReceiver;

      if (isMessageFromCurrentUser) {
        // If current user sent the message
        isSeenBySender = true; // Sender always sees their own messages
        isSeenByReceiver = false; // Receiver hasn't seen it yet
      } else {
        // If current user received the message
        if (isCurrentlyViewingThisChat && state.isLiveScreen) {
          // Auto-mark as seen if viewing chat
          isSeenByReceiver = true;

          // Notify sender that message has been seen
          Future.microtask(() {
            try {
              socket.emit('messageSeen', {
                'message': message,
                'SenderId': message.senderID,
                'ReceiverId': message.receiverID,
                'MessageID': message.messageID,
              });
              log('✅ Auto-marked received message as seen and notified sender');
            } catch (e) {
              log('Error emitting auto-seen socket event: $e');
            }
          });
        }
      }

      // Update message with decrypted content and parsed replyTo
      final decryptedMessage = Message(
        messageID: message.messageID,
        senderID: message.senderID,
        receiverID: message.receiverID,
        content: actualContent, // Use parsed text content
        attachment: message.attachment,
        uploadedUrls: message.uploadedUrls,
        sentAt: message.sentAt,
        isDeleted: message.isDeleted,
        isPinned: message.isPinned,
        isSeenBySender: isSeenBySender,
        isSeenByReceiver: isSeenByReceiver,
        chatID: message.chatID,
        type: message.type,
        isGroup: false,
        iv: message.iv,
        encryptedAesKeyForSender: message.encryptedAesKeyForSender,
        encryptedAesKeyForReceiver: message.encryptedAesKeyForReceiver,
        groupReceivers: message.groupReceivers,
        isSending: false,
        replyTo: replyTo, // 🎯 Use parsed replyTo from Content
      );

      // 🎯 Handle optimistic message replacement
      if (isMessageFromCurrentUser) {
        final now = DateTime.now();
        final sendingMessageIndex = state.messages.indexWhere((msg) =>
            msg.isSending == true &&
            msg.senderID == currentUserId &&
            msg.receiverID == message.receiverID &&
            msg.content == decryptedMessage.content &&
            now.difference(msg.sentAt).inSeconds.abs() <= 5);

        if (sendingMessageIndex != -1) {
          final updatedMessages = List<Message>.from(state.messages);
          updatedMessages.removeAt(sendingMessageIndex);
          if (mounted) {
            state = state.copyWith(messages: updatedMessages);
          }
          log('🔄 Replaced optimistic message with server response');
        }
      }

      _addMessageToState(decryptedMessage, prepend: false);
      _updateChatListWithNewMessage(
        decryptedMessage,
        originalMessage: message,
        isUnread: state.isLiveScreen ? false : true,
      );

      log('✅ Processed message: viewing chat: $isCurrentlyViewingThisChat');
    } catch (e, stackTrace) {
      log('❌ Error in _handleIndividualMessageData: $e');
      log('Stack trace: $stackTrace');
      rethrow;
    }
  }

  void _updateChatListWithNewMessage(Message message,
      {Message? originalMessage, bool isUnread = false}) {
    if (!mounted) return;

    try {
      final currentUserId = state.currentUserId;
      if (currentUserId == null) {
        return;
      }

      final otherUserId = message.senderID == currentUserId
          ? message.receiverID
          : message.senderID;

      // Find the existing chat user in the list
      final existingUserIndex =
          state.chats.indexWhere((chatUser) => chatUser.userID == otherUserId);

      if (existingUserIndex != -1) {
        final existingUser = state.chats[existingUserIndex];

        // 🔒 DUPLICATE CHECK: If this message is already the last message, don't process again
        if (existingUser.messageID == message.messageID) {
          return;
        }

        // 🎯 Determine display message for chat list
        String displayMessage;

        // Check if this is a reply message
        if (message.replyTo != null) {
          // For reply messages, show "Replying to [content]"
          final repliedContent = message.replyTo!.content ?? 'Message';
          displayMessage =
              '↩️ Replying to: ${repliedContent.length > 30 ? repliedContent.substring(0, 30) + '...' : repliedContent}';
        } else if (message.content.isNotEmpty) {
          displayMessage = message.content;
        } else if (message.uploadedUrls.isNotEmpty) {
          displayMessage = '📎 Attachment';
        } else {
          displayMessage = 'Message';
        }

        // 🎯 Use decrypted content for lastMessage display
        // This ensures users see the actual message content in the chat list
        final lastMessageContent = displayMessage;
        final isNewForCurrentUser = message.senderID != currentUserId;

        // If isUnread is true, it means user is NOT viewing the chat, so highlight and increment
        final shouldHighlight = isNewForCurrentUser && isUnread;

        // Create updated chat user
        final currentUnreadCount = existingUser.unreadMessageCount ?? 0;

        // 🎯 Unread count logic:
        // - If message from other user AND user NOT viewing chat: increment
        // - If message from other user AND user IS viewing chat: reset to 0
        // - If message from current user: keep existing count (don't change)
        int newUnreadCount;
        if (message.senderID == currentUserId) {
          newUnreadCount = currentUnreadCount;
        } else if (isUnread) {
          // Message from other user AND user NOT viewing chat - increment
          newUnreadCount = currentUnreadCount + 1;
          log('📥 Received message while NOT viewing - incrementing: $currentUnreadCount → $newUnreadCount');
        } else {
          // Message from other user AND user IS viewing chat - reset to 0
          newUnreadCount = 0;
          log('👁️ Received message while viewing - resetting to 0');
        }

        final updatedUser = existingUser.copyWith(
          lastMessage:
              lastMessageContent, // Use original encrypted content if available
          lastMessageTime: message.sentAt,
          isSeenByReceiver: message.senderID == currentUserId
              ? message.isSeenByReceiver
              : !isUnread, // If I received it: true if NOT unread (i.e. seen), false if unread
          isSeenBySender: message.senderID == currentUserId
              ? message.isSeenBySender
              : true, // If I received it, mark as seen by sender (they sent it)
          chatID: message.chatID ?? existingUser.chatID,
          messageID: message.messageID,
          receiverID:
              message.receiverID, // 🎯 Set receiverID for highlighting logic
          senderID: message.senderID,
          isLastMessageNew: shouldHighlight,
          unreadMessageCount: newUnreadCount,
          iv: originalMessage?.iv ?? message.iv,
          encryptedAesKeyForSender: originalMessage?.encryptedAesKeyForSender ??
              message.encryptedAesKeyForSender,
          encryptedAesKeyForReceiver:
              originalMessage?.encryptedAesKeyForReceiver ??
                  message.encryptedAesKeyForReceiver,
          decryptedLastMessage: displayMessage,
        );

        // 🎯 FIX: Update in place and resort by lastMessageTime instead of moving to top
        final List<ChatUser> updatedChats = List<ChatUser>.from(state.chats);
        updatedChats[existingUserIndex] = updatedUser;

        // Sort by lastMessageTime (most recent first) to maintain consistent order
        updatedChats.sort((a, b) {
          final aTime = a.lastMessageTime;
          final bTime = b.lastMessageTime;

          if (aTime != null && bTime != null) {
            return bTime.compareTo(aTime);
          } else if (aTime != null) {
            return -1; // a comes first
          } else if (bTime != null) {
            return 1; // b comes first
          } else {
            return 0; // maintain order
          }
        });

        // Ensure robust state update with new list reference
        if (mounted) {
          // Force a new list reference to ensure Riverpod detects the change
          final newChatsList = List<ChatUser>.from(updatedChats);
          state = state.copyWith(chats: newChatsList);
          final verifyChat = state.chats.firstWhere(
              (c) => c.userID == otherUserId,
              orElse: () => updatedUser);
        }
      } else {
        loadSingleChatUsers();
      }
    } catch (e) {}
  }

// Helper method to move chat to top of list
  List<ChatUser> _moveChatToTopList(List<ChatUser> chats, int userId) {
    try {
      final userIndex = chats.indexWhere((chat) => chat.userID == userId);
      if (userIndex != -1) {
        final user = chats.removeAt(userIndex);
        chats.insert(0, user);
      }

      return chats;
    } catch (e) {
      return chats;
    }
  }

  void forceRefreshChatList() {
    if (!mounted) return;
    // Force a complete state update to trigger UI rebuild
    state = state.copyWith(
      chats: [...state.chats], // Create new list reference
      error: null, // Clear any error to force rebuild
    );
  }

  Future<void> markSingleChatAsRead(int otherUserId) async {
    if (!mounted) return;

    try {
      final currentUserId = state.currentUserId;
      if (currentUserId == null) {
        return;
      }
      log('📝 Marking single chat as read for user $otherUserId');
      // Update local state immediately for instant UI feedback
      final updatedChats = state.chats.map((chat) {
        if (chat.userID == otherUserId) {
          return chat.copyWith(
            isSeenByReceiver: true, // Mark as seen by current user (receiver)
            isSeenBySender: true, // Also mark as seen by sender to unhighlight
            isLastMessageNew: false, // Remove highlighting
            unreadMessageCount: 0, // Clear unread count
          );
        }
        return chat;
      }).toList();

      if (mounted) {
        state = state.copyWith(chats: [...updatedChats]);
      }
      log('✅ Single chat marked as read for user $otherUserId');
    } catch (e) {
      log('Error marking single chat as read: $e');
    }
  }

  /// Set current single chat context for live updates
  void setCurrentChatContext(
      {required String chatId, required int otherUserId}) {
    if (!mounted) return;
    log('📱 Setting current chat context: chatId=$chatId, otherUserId=$otherUserId');
    state = state.copyWith(
        currentSingleChatId: chatId,
        currentSingleChatUserId: otherUserId,
        isLiveScreen: true);
  }

  /// Mark messages as seen when chat screen opens
  Future<void> _markMessagesAsSeenOnOpen(
      int otherUserId, List<Message> messages) async {
    if (!mounted) return;

    try {
      final currentUserId = state.currentUserId;
      if (currentUserId == null) return;

      // 🎯 STEP 1: Analyze the list and find ALL messages where isSeenByReceiver is false
      final unreadMessages = messages.where((msg) {
        return msg.senderID == otherUserId ||
            msg.receiverID == currentUserId ||
            !msg.isSeenByReceiver;
      }).toList();

      if (unreadMessages.isEmpty) {
        log('ℹ️ No unread messages to mark as seen');
        return;
      }

      log('📝 Found ${unreadMessages.length} unread messages to mark as seen');
      log('📋 Message IDs: ${unreadMessages.map((m) => m.messageID).toList()}');

      // 🎯 STEP 2: Update local state FIRST to mark all messages as seen
      final updatedMessages = messages.map((msg) {
        if (msg.senderID == otherUserId &&
            msg.receiverID == currentUserId &&
            !msg.isSeenByReceiver) {
          return msg.copyWith(isSeenByReceiver: true);
        }
        return msg;
      }).toList();

      if (mounted) {
        state = state.copyWith(messages: updatedMessages);
        log('✅ Updated local state: marked ${unreadMessages.length} messages as seen');
      }

      // 🎯 STEP 3: Update sender status one by one using the existing messageSeen event
      log('📤 Sending messageSeen events to update sender...');
      for (int i = 0; i < unreadMessages.length; i++) {
        final message = unreadMessages[i];

        try {
          // Use the exact format that's already working in your codebase
          socket.emit('messageSeen', {
            'message': message,
            'SenderId': message.senderID,
            'ReceiverId': message.receiverID,
          });

          log('📤 Emitted messageSeen for message ${message.messageID} (${i + 1}/${unreadMessages.length})');

          // Small delay between emissions to avoid overwhelming the socket
          if (i < unreadMessages.length - 1) {
            await Future.delayed(const Duration(milliseconds: 50));
          }
        } catch (e) {
          log('❌ Error emitting messageSeen for message ${message.messageID}: $e');
        }
      }

      log('🎉 Successfully marked ${unreadMessages.length} messages as seen and notified sender');
    } catch (e) {
      log('❌ Error marking messages as seen on open: $e');
    }
  }

  void setGrpCurrentChatContext() {
    state = state.copyWith(isGrpLiveScreen: true);
  }

  clearGrpCurrentChatContext() {
    state = state.copyWith(isGrpLiveScreen: false);
  }

  void clearCurrentChatContext() {
    // Store the current chat ID BEFORE clearing it
    final currentChatId = state.currentSingleChatId;
    final currentChatUserId = state.currentSingleChatUserId;

    log("📱 Clearing current chat context - Current ID: $currentChatId, User ID: $currentChatUserId");

    // Clear the state first
    state = state.copyWith(
      currentSingleChatId: "",
      currentSingleChatUserId: 0,
      isLiveScreen: false,
    );

    log("✅ State cleared - New ID: ${state.currentSingleChatId}, New User ID: ${state.currentSingleChatUserId}");

    // Now use the stored values to leave the chat
    if (currentChatId != null) {
      try {
        _leaveChatInBackground(int.parse(currentChatId));
        log("📤 Left chat in background: $currentChatId");
      } catch (e) {
        log("❌ Error leaving chat: $e");
      }
    }

    if (!mounted) return;
  }

  void _addMessageToState(Message message, {bool prepend = true}) {
    if (!mounted) return;

    // For individual messages, generate a chatID if it doesn't exist
    Message messageToAdd = message;
    if (message.chatID == null && !message.isGroup) {
      // Generate chatID from sender and receiver IDs for individual messages
      final senderID = message.senderID.toString();
      final receiverID = message.receiverID.toString();
      
      // Create a consistent chatID (sort IDs to ensure same chat has same ID)
      final ids = [senderID, receiverID];
      ids.sort();
      final generatedChatID = '${ids[0]}_${ids[1]}';
      
      log('🆔 Generated chatID for message: $generatedChatID');
      
      // Create new message with chatID
      messageToAdd = Message(
        messageID: message.messageID,
        senderID: message.senderID,
        receiverID: message.receiverID,
        content: message.content,
        attachment: message.attachment,
        uploadedUrls: message.uploadedUrls,
        sentAt: message.sentAt,
        isDeleted: message.isDeleted,
        isPinned: message.isPinned,
        isSeenBySender: message.isSeenBySender,
        isSeenByReceiver: message.isSeenByReceiver,
        chatID: generatedChatID as dynamic,
        type: message.type,
        isGroup: false,
        iv: message.iv,
        encryptedAesKeyForSender: message.encryptedAesKeyForSender,
        encryptedAesKeyForReceiver: message.encryptedAesKeyForReceiver,
        groupReceivers: message.groupReceivers,
        isSending: message.isSending,
        replyTo: message.replyTo,
      );
    }

    // Check if message already exists
    final existingMessageIndex =
        state.messages.indexWhere((m) => m.messageID == messageToAdd.messageID);

    if (existingMessageIndex != -1) {
      // Message already exists - update it
      log('🔄 Updating existing message: ${messageToAdd.messageID}');
      final updatedMessages = List<Message>.from(state.messages);
      updatedMessages[existingMessageIndex] = messageToAdd;

      if (mounted) {
        state = state.copyWith(messages: updatedMessages);
      }
    } else {
      // New message - add it in chronological order (oldest first, newest last)
      log('➕ Adding new message: ${messageToAdd.messageID}, timestamp: ${messageToAdd.sentAt}');
      final updatedMessages = List<Message>.from(state.messages);

      if (updatedMessages.isEmpty) {
        // First message
        updatedMessages.add(messageToAdd);
        log('📍 Added first message');
      } else {
        // Find correct position using binary search for efficiency
        int insertIndex = updatedMessages.length;

        // Iterate from start to find where to insert (chronological order)
        for (int i = 0; i < updatedMessages.length; i++) {
          if (message.sentAt.isBefore(updatedMessages[i].sentAt)) {
            insertIndex = i;
            break;
          }
        }

        updatedMessages.insert(insertIndex, message);
        log('📍 Inserted message at index: $insertIndex of ${updatedMessages.length}');
        log('   Message timestamp: ${message.sentAt}');
        if (insertIndex > 0) {
          log('   Previous message timestamp: ${updatedMessages[insertIndex - 1].sentAt}');
        }
        if (insertIndex < updatedMessages.length - 1) {
          log('   Next message timestamp: ${updatedMessages[insertIndex + 1].sentAt}');
        }
      }

      if (mounted) {
        state = state.copyWith(messages: updatedMessages);
      }
    }
  }

  void _addGroupMessageToState(GroupMessage message) {
    if (!mounted) return;

    final existingIndex =
        state.groupMessages.indexWhere((m) => m.messageID == message.messageID);

    if (existingIndex != -1) {
      final updatedMessages = List<GroupMessage>.from(state.groupMessages);
      updatedMessages[existingIndex] = message;
      updatedMessages.sort((a, b) => a.sentAt.compareTo(b.sentAt));
      if (mounted) {
        state = state.copyWith(groupMessages: updatedMessages);
      }
    } else {
      final updatedMessages = List<GroupMessage>.from(state.groupMessages);
      _insertMessageChronological(updatedMessages, message);
      if (mounted) {
        state = state.copyWith(groupMessages: updatedMessages);
      }
    }
  }

  void _insertMessageChronological(
      List<GroupMessage> messages, GroupMessage newMessage) {
    int low = 0;
    int high = messages.length;

    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (newMessage.sentAt.compareTo(messages[mid].sentAt) < 0) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }

    messages.insert(low, newMessage);
  }

  Future<void> _handleGroupMessageData(Map<String, dynamic> messageMap,
      String senderPrivateKey, int currentUserId) async {
    if (!mounted) return;

    try {
      GroupMessage groupMessage = _mapToGroupMessage(messageMap);

      var decryptedContent;
      bool isAttachment = false;
      String attachmentType = '';
      List<String> uploadedUrls = [];
      // Check if message has attachments - FIXED VERSION
      if (groupMessage.uploadedUrls != null) {
        try {
          // Convert dynamic to List and check if it's not empty
          List<dynamic> urlsList = [];

          if (groupMessage.uploadedUrls is String) {
            // If it's a string, try to parse it as JSON
            try {
              final parsed = jsonDecode(groupMessage.uploadedUrls as String);
              if (parsed is List) {
                urlsList = parsed;
              } else {
                urlsList = [groupMessage.uploadedUrls];
              }
            } catch (e) {
              urlsList = [groupMessage.uploadedUrls];
            }
          } else if (groupMessage.uploadedUrls is List) {
            urlsList = groupMessage.uploadedUrls as List<dynamic>;
          }

          // Convert to List<String>
          final List<String> stringUrls = urlsList
              .where((item) => item != null)
              .map((item) => item.toString())
              .toList();

          if (stringUrls.isNotEmpty) {
            isAttachment = true;
            uploadedUrls = stringUrls;

            // Determine attachment type
            bool hasPdf =
                stringUrls.any((url) => url.toLowerCase().endsWith('.pdf'));
            bool hasImage = stringUrls.any((url) {
              final lowerUrl = url.toLowerCase();
              return lowerUrl.endsWith('.jpg') ||
                  lowerUrl.endsWith('.jpeg') ||
                  lowerUrl.endsWith('.png') ||
                  lowerUrl.endsWith('.gif') ||
                  lowerUrl.endsWith('.webp');
            });

            if (hasPdf) {
              attachmentType = 'PDF';
            } else if (hasImage) {
              attachmentType = 'Image';
            } else {
              attachmentType = 'File';
            }
            log('📎 Attachment detected: $attachmentType, URLs: $uploadedUrls');
          }
        } catch (e) {
          log('⚠️ Error processing uploadedUrls: $e');
        }
      }

      // Check if message is encrypted
      final isEncrypted = groupMessage.iv != null &&
          (groupMessage.encryptedAesKeyForSender != null ||
              groupMessage.groupReceivers != null);

      if (!isEncrypted) {
        log('🔓 Group message is not encrypted, using original content');
        if (isAttachment) {
          decryptedContent = {
            'text': 'Attachment',
            'attachmentType': attachmentType
          };
        } else {
          decryptedContent = {'text': groupMessage.content};
        }
      } else {
        log('🔐 Group message is encrypted, decrypting...');

        // Create a Message object for decryption
        final messageForDecryption = Message(
          messageID: groupMessage.messageID,
          senderID: groupMessage.senderID,
          receiverID: 0,
          content: groupMessage.content,
          attachment: groupMessage.attachment ?? '',
          uploadedUrls: uploadedUrls, // Use the processed list
          sentAt: groupMessage.sentAt,
          isDeleted: groupMessage.isDeleted,
          isPinned: groupMessage.isPinned,
          isSeenBySender: groupMessage.isSeenBySender,
          isSeenByReceiver: groupMessage.isSeenByReceiver,
          chatID: groupMessage.chatID,
          type: MessageType.text,
          isGroup: true,
          iv: groupMessage.iv,
          encryptedAesKeyForSender: groupMessage.encryptedAesKeyForSender,
          groupReceivers: groupMessage.groupReceivers
              ?.map((e) => Map<String, String>.from(e))
              .toList(),
        );

        decryptedContent = await EncryptServices.decryptMessageGroup(
          messageData: messageForDecryption,
          privateKeyRef: senderPrivateKey,
          currentUserId: currentUserId,
        );
      }

      // Ensure decryptedContent has the expected format
      if (decryptedContent == null ||
          (decryptedContent is Map && decryptedContent['text'] == null)) {
        decryptedContent = {'text': '[Decryption Failed]'};
      }

      // 🎯 Parse reply data from decrypted content
      ReplyToMessage? replyToMessage;
      String displayContent;

      try {
        if (decryptedContent['text'] != null &&
            decryptedContent['text'].isNotEmpty) {
          final textContent = decryptedContent['text'];

          // Try to parse as JSON to check for reply structure
          try {
            final decoded = jsonDecode(textContent);
            if (decoded is Map && decoded.containsKey('text')) {
              displayContent = decoded['text'] ?? '';

              // Parse replyTo if present
              if (decoded.containsKey('replyTo') &&
                  decoded['replyTo'] != null) {
                replyToMessage = ReplyToMessage.fromJson(decoded['replyTo']);
                log('🔄 Group reply message parsed: replyTo MessageID=${replyToMessage.messageID}');
              }
            } else {
              displayContent = textContent;
            }
          } catch (e) {
            // Not JSON, use as plain text
            displayContent = textContent;
          }
        } else if (isAttachment) {
          displayContent = 'Attachment';
        } else {
          displayContent = groupMessage.content;
        }
      } catch (e) {
        log('⚠️ Error parsing reply data: $e');
        displayContent = decryptedContent['text'] ?? groupMessage.content;
      }

      log("📝 Group message display content: $displayContent");

      // Update group message with decrypted content and attachment info
      final decryptedGroupMessage = GroupMessage(
        messageID: groupMessage.messageID,
        chatID: groupMessage.chatID,
        senderID: groupMessage.senderID,
        receiverID: groupMessage.receiverID,
        attachment: groupMessage.attachment,
        uploadedUrls: uploadedUrls,
        content: displayContent, // Use display content here
        sentAt: groupMessage.sentAt,
        isDeleted: groupMessage.isDeleted,
        isPinned: groupMessage.isPinned,
        isSeenBySender: groupMessage.isSeenBySender,
        isSeenByReceiver: groupMessage.isSeenByReceiver,
        groupID: groupMessage.groupID,
        isSeenAll: groupMessage.isSeenAll,
        senderName: groupMessage.senderName,
        seenBy: groupMessage.seenBy,
        iv: groupMessage.iv,
        encryptedAesKeyForSender: groupMessage.encryptedAesKeyForSender,
        groupReceivers: groupMessage.groupReceivers,
        author: groupMessage.author,
        // Add attachment metadata
        hasAttachment: isAttachment,
        attachmentType: attachmentType,
        replyTo: replyToMessage, // 🎯 Add replyTo message
      );

      log("decryptedGroupMessageGrpu${decryptedGroupMessage}");

      // Add to group messages state
      _addGroupMessageToState(decryptedGroupMessage);
      // Update group chat list

// When on live screen, message should be marked as read
      if (state.isGrpLiveScreen) {
        _updateGroupChatListWithNewMessage(decryptedGroupMessage, currentUserId,
            originalMessage: groupMessage, unread: false);
        markGroupAsRead(groupMessage.groupID);
      } else {
        // When not on live screen, mark as unread (will be filtered in the method)
        _updateGroupChatListWithNewMessage(decryptedGroupMessage, currentUserId,
            originalMessage: groupMessage, unread: true);
      }
    } catch (e, stackTrace) {
      log('Error processing group message data: $e');
      log('Stack trace: $stackTrace');
      rethrow;
    }
  }

  void _updateGroupChatListWithNewMessage(
      GroupMessage message, int currentUserId,
      {GroupMessage? originalMessage, required bool unread}) {
    if (!mounted) return;

    try {
      final existingGroupIndex =
          state.groups.indexWhere((group) => group.groupID == message.groupID);

      if (existingGroupIndex != -1) {
        // Update existing group chat
        final existingGroup = state.groups[existingGroupIndex];

        // 🔒 DUPLICATE CHECK: If this message is already the last message, don't process again
        if (existingGroup.messageID == message.messageID) {
          log('⚠️ Skipping duplicate group message update: messageID=${message.messageID}');
          return;
        }

        // Determine display message
        String displayMessage;
        bool hasReply = false;

        if (message.replyTo != null) {
          hasReply = true;
          final repliedContent = message.replyTo!.content ?? 'Message';
          displayMessage =
              '↩️ Replying to: ${repliedContent.length > 30 ? repliedContent.substring(0, 30) + '...' : repliedContent}';
        } else {
          try {
            final decoded = jsonDecode(message.content);
            if (decoded is Map && decoded.containsKey('text')) {
              displayMessage = decoded['text'] ?? '';
              if (decoded.containsKey('replyTo') &&
                  decoded['replyTo'] != null) {
                hasReply = true;
                final replyTo = decoded['replyTo'];
                final repliedContent = replyTo['Content'] ?? 'Message';
                displayMessage =
                    '↩️ Replying to: ${repliedContent.length > 30 ? repliedContent.substring(0, 30) + '...' : repliedContent}';
              }
            } else {
              displayMessage = message.content;
            }
          } catch (e) {
            // Not JSON, use content as-is
            if (message.content.isNotEmpty) {
              displayMessage = message.content;
            } else if (message.hasAttachment == true &&
                message.attachmentType != null) {
              displayMessage = '📎 ${message.attachmentType}';
            } else {
              displayMessage = 'Message';
            }
          }
        }

        // Truncate if too long (unless it's a reply message)
        if (!hasReply && displayMessage.length > 50) {
          displayMessage = displayMessage.substring(0, 50) + '...';
        }

        // Use original encrypted content for lastMessage if available, otherwise use decrypted content
        final lastMessageContent = originalMessage?.content ?? message.content;

        // Check if user is currently viewing this group (auto-seen logic)
        final isCurrentlyViewingThisGroup =
            state.currentGroupId == message.groupID;

        // Determine if this message should be marked as unread
        // Message should NOT be unread if:
        // 1. Current user sent this message
        // 2. User is currently viewing this group
        final currentUserIsSender = message.senderID == currentUserId;
        final shouldMarkAsUnread = unread;

        // Calculate new unread count
        int newUnreadCount;
        if (shouldMarkAsUnread) {
          newUnreadCount = existingGroup.unreadCount + 1;
        } else {
          // Keep existing unread count
          newUnreadCount = 0;
        }

        // Determine if we should highlight (show as new message)
        // Only highlight if message is unread AND user is not currently viewing
        final shouldHighlight =
            shouldMarkAsUnread && !isCurrentlyViewingThisGroup;

        log('💡 Group Chat Update: groupId=${message.groupID}, '
            'currentUserIsSender=$currentUserIsSender, '
            'isCurrentlyViewing=$isCurrentlyViewingThisGroup, '
            'shouldMarkAsUnread=$shouldMarkAsUnread, '
            'shouldHighlight=$shouldHighlight, '
            'newUnreadCount=$newUnreadCount');

        // Create updated group
        final updatedGroup = existingGroup.copyWith(
          lastMessage: lastMessageContent,
          lastMessageTime: message.sentAt,
          lastMessageSender: message.author ?? 'User',
          unreadCount: newUnreadCount,
          isLastMessageNew: shouldHighlight,
          messageID: message.messageID,
          decryptedLastMessage: displayMessage,
        );

        // 🎯 Update in place and resort by lastMessageTime
        final List<GroupChat> updatedChats = List<GroupChat>.from(state.groups);
        updatedChats[existingGroupIndex] = updatedGroup;

        // Sort by lastMessageTime (most recent first) to maintain consistent order
        updatedChats.sort((a, b) {
          final aTime = a.lastMessageTime;
          final bTime = b.lastMessageTime;

          if (aTime != null && bTime != null) {
            return bTime.compareTo(aTime);
          } else if (aTime != null) {
            return -1; // a comes first
          } else if (bTime != null) {
            return 1; // b comes first
          } else {
            return 0; // maintain order
          }
        });

        // Update state
        if (mounted) {
          state = state.copyWith(groups: updatedChats);
        }
      }
    } catch (e) {
      print('Error updating group chat list: $e');
    }
  }

// Helper to move group chat to top
  List<GroupChat> _moveGroupChatToTopList(List<GroupChat> chats, int groupID) {
    final index = chats.indexWhere((chat) => chat.groupID == groupID);
    if (index != -1 && index != 0) {
      final chat = chats.removeAt(index);
      chats.insert(0, chat);
    }
    return chats;
  }

  void _handleMessageEdited(dynamic data) {
    try {} catch (e) {}
  }

  void startActiveUsersPolling() {
    final userId = state.currentUserId;
    if (userId == null || !mounted) return;
    // Stop existing timer
    stopActiveUsersPolling();

    _activeUsersTimer = Timer.periodic(Duration(seconds: 5), (_) {
      if (mounted) {
        updateActiveUsersStatus();
      } else {
        // Stop polling if not mounted
        stopActiveUsersPolling();
      }
    });

    // Fetch immediately if still mounted
    if (mounted) {
      updateActiveUsersStatus();
    }
  }

  Future<void> sendMessage({
    required String? author,
    required List<dynamic> uploadUrl,
    required String content,
    required MessageType type,
    List<PlatformFile>? selectedFiles,
    int? receiverId,
    int? groupId,
    int? chatId,
    required int currentUserId,
    Map<String, dynamic>? replyTo, // 🎯 Add replyTo parameter
  }) async {
    try {
      final bool isGroupChat = groupId != null;
      final combinedContent = content;

      // Check if we have content to send
      if (combinedContent.trim().isEmpty && (uploadUrl.isEmpty)) {
        return;
      }

      // Get encryption keys from global state
      final chatKeysState = ref.read(chatKeysProvider);
      final senderPublicKey = await chatKeysState.senderKeys?.publicKey;
      final senderPrivateKey = await chatKeysState.senderKeys?.privateKey;

      if (senderPublicKey == null || senderPrivateKey == null) {
        throw Exception('Missing sender keys');
      }

      // 🎯 Create temporary message ID for optimistic update
      final tempMessageId = DateTime.now().millisecondsSinceEpoch;

      // 🎯 Add message optimistically to local state
      // if (!isGroupChat && receiverId != null) {
      //   final optimisticMessage = Message(
      //     messageID: tempMessageId,
      //     senderID: currentUserId,
      //     receiverID: receiverId,
      //     content: combinedContent,
      //     attachment: '',
      //     uploadedUrls: uploadUrl.map((e) => e.toString()).toList(),
      //     sentAt: DateTime.now(),
      //     isDeleted: false,
      //     isPinned: false,
      //     isSeenBySender: false,
      //     isSeenByReceiver: false,
      //     chatID: chatId,
      //     type: type,
      //     isGroup: false,
      //     isSending: true, // Mark as sending
      //     error: null,
      //   );
      //
      //   _addMessageToState(optimisticMessage, prepend: false);
      //   log('✅ Added optimistic message to state: $tempMessageId');
      // }

      // 🎯 Prepare content payload: either a string or an object containing text + replyTo
      dynamic contentPayload = combinedContent;
      if (replyTo != null) {
        contentPayload = {
          "text": combinedContent,
          "replyTo": replyTo,
        };
      }

      Map<String, dynamic> messageData = {
        "author": author,
        if (!isGroupChat) "receiverID": receiverId,
        "groupID": isGroupChat ? groupId : '',
        "SenderID": currentUserId,
        "Content":
            contentPayload, // Use contentPayload instead of combinedContent
        "SentAt": DateTime.now().toIso8601String(),
        "IsDeleted": false,
        "IsPinned": false,
        "isGroupChat": isGroupChat,
        "uploadedUrls": uploadUrl,
        "error": "",
        if (!isGroupChat && chatId != null) "chatID": chatId,
        "tempMessageId": tempMessageId, // Include temp ID for matching
      };

      // Handle encryption based on message type
      if (!isGroupChat) {
        var receiverKey =
            await chatKeysState.receiverKeys[receiverId.toString()]?.publicKey;
        if (receiverKey == null) {
          await ref
              .read(chatKeysProvider.notifier)
              .getReceiverChatKeys(receiverId);
          receiverKey = ref
              .read(chatKeysProvider)
              .receiverKeys[receiverId.toString()]
              ?.publicKey;
        }

        if (receiverKey == null) {
          throw Exception('Missing receiver public key');
        }

        // 🎯 Encrypt the entire contentPayload (which may contain text + replyTo)
        final contentToEncrypt = contentPayload is Map
            ? jsonEncode(contentPayload)
            : combinedContent;

        final encrypted = await EncryptServices.encryptMessage(
          content: contentToEncrypt,
          publicKeyRef: senderPublicKey,
          receiverPubKeyRef: receiverKey,
          senderId: currentUserId,
          receiverId: receiverId,
        );

        messageData['Content'] = encrypted.encryptedText;
        messageData['iv'] = encrypted.iv;
        messageData['encryptedAesKeyForSender'] =
            encrypted.encryptedAesKeyForSender;
        messageData['encryptedAesKeyForReceiver'] =
            encrypted.encryptedAesKeyForReceiver;
      } else {
        // Group Chat
        final groupKeys = await _getGroupPublicKeys(groupId);
        if (groupKeys.isEmpty) {}

        // 🎯 Encrypt the entire contentPayload for group
        final contentToEncrypt = contentPayload is Map
            ? jsonEncode(contentPayload)
            : combinedContent;

        final encrypted = await EncryptServices.encryptMessageGroup(
          content: contentToEncrypt,
          publicKeyRef: senderPublicKey,
          groupReceivers: groupKeys,
          senderId: currentUserId,
          groupId: groupId.toString(),
        );

        messageData['Content'] = encrypted.encryptedText;
        messageData['iv'] = encrypted.iv;
        messageData['encryptedAesKeyForSender'] =
            await encrypted.encryptedAesKeyForSender;
        // messageData['groupReceiversKeys'] =await encrypted.groupReceivers;
        messageData['groupReceiversKeys'] =
            encrypted.groupReceivers.map((receiver) {
          // Extract receiverId and ensure it's int
          final dynamic receiverId =
              receiver['receiverId'] ?? receiver['userId'];
          final int receiverIdInt;

          if (receiverId is int) {
            receiverIdInt = receiverId;
          } else if (receiverId is String) {
            receiverIdInt = int.tryParse(receiverId) ?? 0;
          } else {
            receiverIdInt = 0;
          }

          return {
            'receiverId': receiverIdInt, // Keep as int
            'encryptedAesKey':
                receiver['encryptedAesKey'] ?? receiver['encryptedKey'] ?? '',
          };
        }).toList();
      }

      log("Full Message Data: $messageData");

      // 🎯 Check socket connection before emitting
      if (!_socketService.isConnected) {
        log('❌ Socket not connected, attempting to reconnect...');
        _socketService.connect();

        // Wait a bit for connection
        await Future.delayed(Duration(milliseconds: 500));

        if (!_socketService.isConnected) {
          throw Exception(
              'Socket not connected. Please check your internet connection.');
        }
      }

      // 🎯 Emit message with error handling
      try {
        log('📤 Emitting message to socket: isGroup=$isGroupChat, receiverId=$receiverId, groupId=$groupId');
        socket.emit('send_message', messageData);
        log('✅ Message emitted to socket successfully');

        // 🎯 Update chat list immediately with sent message
        if (!isGroupChat && receiverId != null) {
          final sentMessage = Message(
            messageID: tempMessageId,
            senderID: currentUserId,
            receiverID: receiverId,
            content: combinedContent,
            attachment: '',
            uploadedUrls: uploadUrl.map((e) => e.toString()).toList(),
            sentAt: DateTime.now(),
            isDeleted: false,
            isPinned: false,
            isSeenBySender: true,
            isSeenByReceiver: false,
            chatID: chatId,
            type: type,
            isGroup: false,
            isSending: false,
            error: null,
            replyTo: replyTo != null
                ? ReplyToMessage.fromJson(Map<String, dynamic>.from(replyTo))
                : null,
          );

          // 🎯 Add message to messages list so it shows in chat screen
          // _addMessageToState(sentMessage, prepend: false);
          log('✅ Message added to messages list');

          // Update chat list instantly
          _updateChatListWithNewMessage(sentMessage, isUnread: false);
          log('✅ Chat list updated instantly with sent message');
        }
      } catch (e) {
        log('❌ Failed to emit message: $e');

        // 🎯 Mark the optimistic message as failed
        if (!isGroupChat && receiverId != null) {
          final failedMessage = state.messages.firstWhere(
            (msg) => msg.messageID == tempMessageId,
            orElse: () => Message(
              messageID: tempMessageId,
              senderID: currentUserId,
              receiverID: receiverId,
              content: combinedContent,
              attachment: '',
              uploadedUrls: [],
              sentAt: DateTime.now(),
              isDeleted: false,
              isPinned: false,
              isSeenBySender: false,
              isSeenByReceiver: false,
              chatID: chatId,
              type: type,
              isGroup: false,
              isSending: false,
              error: 'Failed to send',
            ),
          );

          final updatedMessage = failedMessage.copyWith(
            isSending: false,
            error: 'Failed to send',
          );

          // Update the message in state
          final updatedMessages = state.messages.map((msg) {
            if (msg.messageID == tempMessageId) {
              return updatedMessage;
            }
            return msg;
          }).toList();

          if (mounted) {
            state = state.copyWith(messages: updatedMessages);
          }
        }

        rethrow;
      }

      uploadUrl.clear();
    } catch (e) {
      log('❌ Error in sendMessage: $e');
      rethrow;
    }
  }

  Future<List<GroupPublicKey>> _getGroupPublicKeys(int groupId) async {
    try {
      // Ensure members are loaded
      if (state.groupMembers.isEmpty) {
        await loadGroupMembers(groupId);
      }

      final keys = <GroupPublicKey>[];
      final chatKeysNotifier = ref.read(chatKeysProvider.notifier);
      final chatKeysState = ref.read(chatKeysProvider);

      for (final member in state.groupMembers) {
        final memberId = member.userID;

        // Ensure memberId is int
        final memberIdInt = memberId;

        // Convert to string for map lookup (since map keys are strings)
        final memberIdStr = memberIdInt.toString();

        print(
            "Processing member ID: $memberIdInt (as int), $memberIdStr (as string)");
        String? key;

        // Try to get key using string ID (most common case)
        key = chatKeysState.receiverKeys[memberIdStr]?.publicKey;
        print("Key from receiverKeys[$memberIdStr]: $key");

        // If not found, fetch it
        if (key == null) {
          try {
            print("Fetching key for member $memberIdInt");
            await chatKeysNotifier.getReceiverChatKeys(memberIdInt);

            // Re-read state after update
            final updatedState = ref.read(chatKeysProvider);

            // Try to get the key again
            key = updatedState.receiverKeys[memberIdStr]?.publicKey;
            print("Key after fetching: $key");
          } catch (e) {
            log('Failed to fetch key for member $memberIdInt: $e');
          }
        }

        if (key != null && key.isNotEmpty) {
          keys.add(GroupPublicKey(
            userId: memberIdInt, // Store as int
            publicKey: key,
          ));
          print("✅ Added key for member $memberIdInt");
        } else {
          print("⚠️ No key found for member $memberIdInt");
        }
      }

      print("Total keys collected: ${keys}");
      return keys;
    } catch (e) {
      log('Error getting group public keys: $e');
      return [];
    }
  }

  Future<void> loadGroupMembers(int groupId) async {
    state = state.copyWith(groupMembers: [], isLoading: true, error: null);

    try {
      final response = await ApiService().post('/chat/groups/groupmembers', {
        'groupId': groupId,
      });

      if (response.statusCode == 404) {
        state = state.copyWith(
          groupMembers: [],
          isLoading: false,
          error: null,
        );
        return;
      }

      if (response.data == null) {
        throw Exception('No response data received');
      }

      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData == null || iv == null) {
        throw Exception('Missing encrypted data or IV');
      }
      final decrypted =
          ApiService().decryptData(encryptedData as String, iv as String);
      if (decrypted is List) {
        final membersList =
            decrypted.map((m) => GroupMember.fromJson(m)).toList();
        state = state.copyWith(
          groupMembers: membersList,
          isLoading: false,
          error: null,
        );
      } else if (decrypted is Map<String, dynamic> &&
          decrypted.containsKey('members')) {
        final members = decrypted['members'] as List<dynamic>;
        final membersList =
            members.map((m) => GroupMember.fromJson(m)).toList();
        state = state.copyWith(
          groupMembers: membersList,
          isLoading: false,
          error: null,
        );
      } else {
        throw Exception(
            'Unexpected group members response format: ${decrypted.runtimeType}');
      }
    } catch (error) {
      log('Error loading group members: $error');
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to load group members: ${error.toString()}',
      );
    }
  }

  void clearGroupMessages() {
    if (!mounted) return;

    state = state.copyWith(groupMessages: []);
  }

  void clearGroupMembers() {
    if (!mounted) return;

    state = state.copyWith(groupMembers: []);
  }

  void clearGroupData() {
    if (!mounted) return;

    state = state.copyWith(
      groupMessages: [],
      groupMembers: [],
      currentGroupId: null,
    );
  }

  /// Set the current group ID when user opens a group chat
  void setCurrentGroupId(int? groupId) {
    if (!mounted) return;

    log('📱 Setting current group ID to: $groupId');
    state = state.copyWith(currentGroupId: groupId);
  }

  /// Debug method to check group highlighting state
  void debugGroupState(int groupId) {
    final group = state.groups.firstWhere(
      (g) => g.groupID == groupId,
      orElse: () => throw Exception('Group $groupId not found'),
    );

    print('🔍 DEBUG Group $groupId state:');
    print('  - isLastMessageNew: ${group.isLastMessageNew}');
    print('  - unreadCount: ${group.unreadCount}');
    print('  - lastMessage: ${group.lastMessage}');
    print('  - decryptedLastMessage: ${group.decryptedLastMessage}');
  }

  /// Mark group messages as seen when user opens the group chat
  void markGroupAsRead(int groupId) {
    try {
      final currentUserId = state.currentUserId;
      if (currentUserId == null) {
        print('⚠️ Cannot mark group as read - currentUserId is null');
        return;
      }

      final groupIndex = state.groups.indexWhere((g) => g.groupID == groupId);
      if (groupIndex == -1) {
        print('⚠️ Group $groupId not found in groups list');
        return;
      }

      final group = state.groups[groupIndex];
      print('📖 BEFORE marking group $groupId as read:');
      print('  - isLastMessageNew: ${group.isLastMessageNew}');
      print('  - unreadCount: ${group.unreadCount}');
      print('  - lastMessage: ${group.lastMessage}');

      // Always update the group to ensure unhighlighting
      final updatedGroup = group.copyWith(
        isLastMessageNew: false, // Force unhighlight
        unreadCount: 0, // Reset unread count
      );

      final updatedGroups = List<GroupChat>.from(state.groups);
      updatedGroups[groupIndex] = updatedGroup;

      // Force state update
      state = state.copyWith(groups: updatedGroups);

      print('📖 AFTER marking group $groupId as read:');
      print('  - isLastMessageNew: ${updatedGroup.isLastMessageNew}');
      print('  - unreadCount: ${updatedGroup.unreadCount}');
      print('  - State updated successfully');

      // Also mark all unread messages in this group as seen by current user
      _markAllGroupMessagesAsSeen(groupId, currentUserId);
    } catch (e, stackTrace) {
      print('Stack trace: $stackTrace');
    }
  }

  /// Mark all unread messages in a group as seen by the current user
  void _markAllGroupMessagesAsSeen(int groupId, int userId) {
    try {
      final updatedMessages = List<GroupMessage>.from(state.groupMessages);
      bool hasUpdates = false;

      for (int i = 0; i < updatedMessages.length; i++) {
        final message = updatedMessages[i];

        // Only process messages from this group that are not sent by current user
        if (message.groupID == groupId && message.senderID != userId) {
          // Check if current user has already seen this message
          final alreadySeen = message.seenBy?.any((seenUser) {
                if (seenUser is Map) {
                  final seenUserId = seenUser['userId'] ??
                      seenUser['userID'] ??
                      seenUser['id'];
                  return seenUserId?.toString() == userId.toString();
                } else if (seenUser is int) {
                  return seenUser == userId;
                } else if (seenUser is String) {
                  return seenUser == userId.toString();
                }
                return false;
              }) ??
              false;

          if (!alreadySeen) {
            // Add current user to seenBy list
            List<dynamic> updatedSeenBy = List.from(message.seenBy ?? []);
            updatedSeenBy.add({
              'userId': userId,
              'seenAt': DateTime.now().toIso8601String(),
            });

            // Check if all group members have now seen the message
            final totalMembers = state.groupMembers.length;
            final seenCount = updatedSeenBy.length;
            final isSeenByAll = seenCount >= totalMembers;

            updatedMessages[i] = message.copyWith(
              seenBy: updatedSeenBy,
              isSeenAll: isSeenByAll ? 1 : 0,
              isNewMessage: false, // Unhighlight when seen
            );

            hasUpdates = true;

            // Emit socket event for each message
            socket.emit('groupMessageSeen', {
              'groupId': groupId,
              'messageId': message.messageID,
              'userId': userId,
              'seenAt': DateTime.now().toIso8601String(),
            });
          }
        }
      }

      if (hasUpdates) {
        state = state.copyWith(groupMessages: updatedMessages);
        log('✅ Marked all unread messages in group $groupId as seen by user $userId');
      }
    } catch (e) {
      log('❌ Error marking all group messages as seen: $e');
    }
  }

  /// Safely update active users status - call this manually when needed
  Future<void> updateActiveUsersStatus() async {
    final userId = state.currentUserId;
    if (userId == null) return;

    try {
      final response = await ApiService().post(
        '/chat/users/active',
        {
          'userId': userId,
          'isActive': true,
        },
      );

      if (response.data == null) return;

      // Handle encrypted response
      dynamic result = response.data;
      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData != null && iv != null) {
        result = ApiService().decryptData(encryptedData, iv);
      }

      // Parse active users
      List<dynamic> usersData;
      if (result is List) {
        usersData = result;
      } else if (result is Map) {
        usersData =
            result['response'] ?? result['users'] ?? result['data'] ?? [];
      } else {
        usersData = [];
      }

      // Extract active user IDs
      final activeUserIds = Set.from(usersData.map((id) => id).toList());

      // Create updated chats list only if there are changes
      bool hasChanges = false;
      final updatedChats = state.chats.map((contact) {
        final isActive = activeUserIds.contains(contact.userID);
        if (contact.isActive != isActive) {
          hasChanges = true;
          return contact.copyWith(isActive: isActive);
        }
        return contact;
      }).toList();

      // Only update state if there are actual changes
      if (hasChanges) {
        state = state.copyWith(chats: updatedChats);
        log('✅ Active users status updated: ${activeUserIds.length} users online, ${updatedChats.where((c) => c.isActive).length} contacts active');
      } else {
        log('ℹ️ No active status changes detected');
      }
    } catch (e) {
      log('❌ Error updating active users status: $e');
      // Don't update state on error to avoid lifecycle issues
    }
  }

  void stopActiveUsersPolling() {
    _activeUsersTimer?.cancel();
    _activeUsersTimer = null;
  }

  Future<void> loadAllChatUsers() async {
    state = state.copyWith(chatListLoading: true, error: null);
    try {
      await _initializeChatKeysIfNeeded();
      final response = await ApiService().get('/chat/messages/all', {});

      if (response.data == null) {
        throw Exception('No response data received');
      }

      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData == null || iv == null) {
        throw Exception('Missing encrypted data or IV');
      }

      final res = ApiService().decryptData(encryptedData, iv);

      if (res != null) {
        List<dynamic> usersData;
        if (res is Map && res.containsKey('data')) {
          usersData = res['data'] as List;
        } else if (res is List) {
          usersData = res;
        } else {
          throw Exception('Unexpected response format: ${res.runtimeType}');
        }

        final users =
            usersData.map((userData) => ChatUser.fromJson(userData)).toList();

        // Log unread counts for debugging
        for (final user in users) {
          if (user.unreadMessageCount != null && user.unreadMessageCount! > 0) {
            log('📊 Loaded chat with unread count: ${user.firstName} - Count: ${user.unreadMessageCount}');
          }
        }

        // Decrypt last messages for all chats
        await _decryptChatLastMessages(users);

        // Sort users: Most recent message first
        users.sort((a, b) {
          final aTime = a.lastMessageTime;
          final bTime = b.lastMessageTime;

          if (aTime != null && bTime != null) {
            return bTime.compareTo(aTime);
          } else if (aTime != null) {
            return -1; // a comes first
          } else if (bTime != null) {
            return 1; // b comes first
          } else {
            return 0; // maintain order
          }
        });

        state =
            state.copyWith(chats: users, chatListLoading: false, error: null);

        // Temporarily disable active users polling to prevent lifecycle issues
        startActiveUsersPolling();
      } else {
        throw Exception('Failed to decrypt response data');
      }
    } catch (error) {
      log('Error loading chats: $error');
      state = state.copyWith(
          chatListLoading: false,
          error: 'Failed to load chats: ${error.toString()}');
    }
  }

  // MARK: - Helper Methods

  Future<void> loadSingleChatUsers() async {
    state = state.copyWith(chatListLoading: true, error: null);
    try {
      await _initializeChatKeysIfNeeded();
      final response = await ApiService().get('/chat/users/list', {});

      if (response.data == null) {
        throw Exception('No response data received');
      }

      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData == null || iv == null) {
        throw Exception('Missing encrypted data or IV');
      }

      final res = ApiService().decryptData(encryptedData, iv);

      if (res != null) {
        List<dynamic> usersData;
        if (res is Map && res.containsKey('userList')) {
          usersData = res['userList'] as List;
        } else if (res is List) {
          usersData = res;
        } else {
          throw Exception('Unexpected response format: ${res.runtimeType}');
        }

        final users =
            usersData.map((userData) => ChatUser.fromJson(userData)).toList();

        // Log unread counts for debugging
        for (final user in users) {
          if (user.unreadMessageCount != null && user.unreadMessageCount! > 0) {
            log('📊 Loaded chat with unread count: ${user.firstName} - Count: ${user.unreadMessageCount}');
          }
        }

        // Decrypt last messages for all chats
        await _decryptChatLastMessages(users);

        // Sort users: Most recent message first
        users.sort((a, b) {
          final aTime = a.lastMessageTime;
          final bTime = b.lastMessageTime;

          if (aTime != null && bTime != null) {
            return bTime.compareTo(aTime);
          } else if (aTime != null) {
            return -1; // a comes first
          } else if (bTime != null) {
            return 1; // b comes first
          } else {
            return 0; // maintain order
          }
        });

        state =
            state.copyWith(chats: users, chatListLoading: false, error: null);

        // Temporarily disable active users polling to prevent lifecycle issues
        startActiveUsersPolling();
      } else {
        throw Exception('Failed to decrypt response data');
      }
    } catch (error) {
      log('Error loading chats: $error');
      state = state.copyWith(
          chatListLoading: false,
          error: 'Failed to load chats: ${error.toString()}');
    }
  }

  Future<void> _decryptChatLastMessages(List<ChatUser> chats) async {
    try {
      final chatKeysState = ref.read(chatKeysProvider);
      final senderPrivateKey = chatKeysState.senderKeys?.privateKey;
      final currentUserId = state.currentUserId;

      if (senderPrivateKey == null || currentUserId == null) {
        return;
      }
      // Process each chat in parallel for better performance
      await Future.wait(chats.map((chat) async {
        if (chat.lastMessage == null || chat.lastMessage!.isEmpty) {
          return;
        }

        try {
          final String lastMessage = chat.lastMessage!;
          // Determine which encrypted key to use based on sender ID
          final isCurrentUserSender = chat.senderID == currentUserId;
          final encryptedAesKey = isCurrentUserSender
              ? chat.encryptedAesKeyForSender
              : chat.encryptedAesKeyForReceiver;

          if (encryptedAesKey == null || encryptedAesKey.isEmpty) {
            return;
          }

          if (chat.iv == null || chat.iv!.isEmpty) {
            chat.decryptedLastMessage = lastMessage;
            return;
          }
          // Safe substring for logging
          final String messagePreview = lastMessage.length > 20
              ? '${lastMessage.substring(0, 20)}...'
              : lastMessage;

          final decryptedMessage = await EncryptServices.decryptLastMessage(
            encryptedMessageBase64: lastMessage,
            encryptedAesKeyBase64: encryptedAesKey,
            ivBase64: chat.iv!,
            privateKeyPem: senderPrivateKey,
          );
          if (decryptedMessage != null && decryptedMessage.isNotEmpty) {
            // 🎯 Parse reply structure from decrypted message
            String displayMessage = decryptedMessage;
            try {
              final decoded = jsonDecode(decryptedMessage);
              if (decoded is Map && decoded.containsKey('text')) {
                displayMessage = decoded['text'] ?? '';
                // Check if it's a reply message
                if (decoded.containsKey('replyTo') &&
                    decoded['replyTo'] != null) {
                  final replyTo = decoded['replyTo'];
                  final repliedContent = replyTo['Content'] ?? 'Message';
                  displayMessage =
                      '↩️ Replying to: ${repliedContent.length > 30 ? repliedContent.substring(0, 30) + '...' : repliedContent}';
                }
              }
            } catch (e) {
              // Not JSON, use decrypted message as-is
              displayMessage = decryptedMessage;
            }

            chat.decryptedLastMessage = displayMessage;
          } else {
            chat.decryptedLastMessage = 'Attachment';
          }
        } catch (e) {
          print('Error decrypting message for chat ${chat.chatID}: $e');
        }
      }));
    } catch (e) {
      print('Stack trace: ${e.toString()}');
    }
  }

  Future<void> _initializeChatKeysIfNeeded() async {
    try {
      // 1. Get current user
      final userInfo = await StorageServices.read('userInfo');
      if (userInfo == null) return;

      final currentUser = UserModel.fromJson(userInfo);
      final currentUserId = currentUser.userID.toString();

      // 2. Get stored user ID for keys
      final storedUserId = await StorageServices.read('chat_keys_user_id');

      if (storedUserId != currentUserId) {
        await _reinitializeKeysForUser(currentUserId);
      } else {
        // 4. Check if keys exist and are valid
        final chatKeysState = ref.read(chatKeysProvider);

        if (chatKeysState.senderKeys == null || !chatKeysState.isInitialized) {
          await _reinitializeKeysForUser(currentUserId);
        } else {
          print('✅ Using valid keys for user: $currentUserId');
        }
      }
    } catch (e) {
      print('⚠️ Chat keys check failed: $e');
      // Continue without throwing
    }
  }

  Future<void> _reinitializeKeysForUser(String userId) async {
    try {
      final chatKeysNotifier = ref.read(chatKeysProvider.notifier);
      try {
        await chatKeysNotifier.clearAllKeys();
      } catch (e) {
        print('Note: Could not clear keys: $e');
      }

      await chatKeysNotifier.ensureInitialized();

      // Verify
      final updatedState = ref.read(chatKeysProvider);
      if (updatedState.senderKeys != null) {
        await StorageServices.write('chat_keys_user_id', userId);
      } else {}
    } catch (e) {
      await StorageServices.delete('chat_keys_user_id');
    }
  }

  Future<void> loadGroups() async {
    state = state.copyWith(grpListLoading: true, error: null);
    try {
      await _initializeChatKeysIfNeeded();
      final response = await ApiService().get('/chat/groups/list', {});

      if (response.statusCode == 404) {
        state = state.copyWith(
          groups: [],
          grpListLoading: false,
          error: null,
        );
        return;
      }

      if (response.data == null) {
        throw Exception('No response data received');
      }

      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      List<dynamic> groupListRaw;

      if (encryptedData == null || iv == null) {
        if (response.data.containsKey('groupList')) {
          groupListRaw = response.data['groupList'] as List;
        } else {
          throw Exception('Missing encrypted data or IV');
        }
      } else {
        final decrypted =
            ApiService().decryptData(encryptedData as String, iv as String);

        if (decrypted is Map<String, dynamic>) {
          if (decrypted.containsKey('groupList')) {
            groupListRaw = decrypted['groupList'] as List;
          } else {
            throw Exception(
                'Unexpected group response format: Map without groupList');
          }
        } else if (decrypted is List) {
          groupListRaw = decrypted;
        } else {
          throw Exception(
              'Unexpected group response format: ${decrypted.runtimeType}');
        }
      }

      final chatKeysState = ref.read(chatKeysProvider);
      final senderPrivateKey = chatKeysState.senderKeys?.privateKey;
      final currentUserId = state.currentUserId;

      final groups = await Future.wait(
        groupListRaw.map((g) async {
          final processedData = await _processGroupData(
            g as Map<String, dynamic>,
            currentUserId: currentUserId!,
            privateKeyRef: senderPrivateKey,
          );
          return GroupChat.fromJson(processedData);
        }).toList(),
      );

      groups.sort((a, b) {
        // Determine effective time for Group A
        DateTime aTime = a.createdAt;
        if (a.lastMessage != null && a.lastMessage!.isNotEmpty) {
          // Only use lastMessageTime if there is actually a last message
          // otherwise fall back to createdAt (because model defaults lastMessageTime to now())
          if (a.lastMessageTime.isAfter(a.createdAt)) {
            aTime = a.lastMessageTime;
          }
        }

        // Determine effective time for Group B
        DateTime bTime = b.createdAt;
        if (b.lastMessage != null && b.lastMessage!.isNotEmpty) {
          if (b.lastMessageTime.isAfter(b.createdAt)) {
            bTime = b.lastMessageTime;
          }
        }

        return bTime.compareTo(aTime);
      });

      state = state.copyWith(
        groups: groups,
        grpListLoading: false,
        error: null,
      );
    } catch (error) {
      log('Error loading groups: $error');
      state = state.copyWith(
        grpListLoading: false,
        error: 'Failed to load groups: ${error.toString()}',
      );
    }
  }

  Future<Map<String, dynamic>> _processGroupData(
    Map<String, dynamic> groupData, {
    required int currentUserId,
    required dynamic privateKeyRef,
  }) async {
    try {
      print(
          '🔍 Processing group ${groupData['GroupID']} for user $currentUserId');

      // Extract necessary fields for decryption - use safe casting and check alternate keys
      final dynamic lastMessageRaw = groupData['lastMessage'];
      final String? lastMessage = lastMessageRaw?.toString();

      final dynamic ivRaw =
          groupData['iv'] ?? groupData['IV'] ?? groupData['ivBase64'];
      final String? iv = ivRaw?.toString();

      final dynamic encryptedAesKeyForSenderRaw =
          groupData['encryptedAesKeyForSender'] ??
              groupData['encryptedAesKey'] ??
              groupData['aesKey'] ??
              groupData['EncryptedAesKey'];
      final String? encryptedAesKeyForSender =
          encryptedAesKeyForSenderRaw?.toString();

      final dynamic groupReceiversKeysRaw = groupData['groupReceiversKeys'] ??
          groupData['groupReceivers'] ??
          groupData['GroupReceiversKeys'] ??
          groupData['group_receivers'];

      print(
          '🔍 Group data: lastMessage=${lastMessage?.substring(0, 20)}..., iv=$iv');
      print(
          '🔍 Has encryptedAesKeyForSender: ${encryptedAesKeyForSender != null}');
      print('🔍 Has groupReceiversKeys: ${groupReceiversKeysRaw != null}');

      // Decrypt lastMessage if it exists and is encrypted
      String? decryptedLastMessage = lastMessage;

      // Only attempt decryption if we have all required encryption fields
      final bool hasEncryptionData = iv != null &&
          iv.isNotEmpty &&
          (encryptedAesKeyForSender != null || (groupReceiversKeysRaw != null));

      // Additional sanity check: ensure the lastMessage looks like Base64 when we expect encryption
      final bool looksLikeBase64 = lastMessage != null &&
          RegExp(r'^[A-Za-z0-9+/]+=*$').hasMatch(lastMessage);

      if (lastMessage != null &&
          lastMessage.isNotEmpty &&
          hasEncryptionData &&
          looksLikeBase64) {
        try {
          // Get sender ID safely to check if current user is the sender
          final dynamic lastMessageSenderRaw =
              groupData['lastMessageSenderID'] ??
                  groupData['senderID'] ??
                  groupData['CreatedBy'];
          final int lastMessageSenderId = lastMessageSenderRaw != null
              ? int.tryParse(lastMessageSenderRaw.toString()) ?? 0
              : 0;

          String? encryptedAesKeyToUse;

          print(
              '🔍 Looking for AES key for user $currentUserId, lastMessageSenderId: $lastMessageSenderId');

          // if (lastMessageSenderId == currentUserId) {
          //   encryptedAesKeyToUse = encryptedAesKeyForSender;
          //   print('✅ Using sender key (current user is sender)');
          // }
          if (groupReceiversKeysRaw != null) {
            try {
              dynamic decoded;
              if (groupReceiversKeysRaw is String) {
                decoded = json.decode(groupReceiversKeysRaw);
              } else {
                decoded = groupReceiversKeysRaw;
              }

              if (decoded is List) {
                final List<dynamic> receiversKeys = List<dynamic>.from(decoded);
                print('🔍 Searching in ${receiversKeys.length} receiver keys');

                // Find the encrypted key for the current user
                for (final keyObj in receiversKeys) {
                  if (keyObj is Map<String, dynamic> || keyObj is Map) {
                    final dynamic receiverIdRaw = keyObj['receiverId'];
                    final int receiverId = receiverIdRaw != null
                        ? int.tryParse(receiverIdRaw.toString()) ?? 0
                        : 0;

                    print('🔍 Checking receiver ID: $receiverId');

                    if (receiverId == currentUserId) {
                      final dynamic encryptedKeyRaw = keyObj['encryptedAesKey'];
                      encryptedAesKeyToUse = encryptedKeyRaw?.toString();

                      print("encryptedAesKeyToUse$encryptedAesKeyToUse");

                      if (encryptedAesKeyToUse != null) {
                        print(
                            '✅ Found encrypted AES key for receiver $currentUserId in group receivers list');
                        break;
                      }
                    }
                  }
                }

                if (encryptedAesKeyToUse == null) {
                  print(
                      '⚠️ No AES key found for current user $currentUserId in group receivers');
                  print(
                      'Available receiver IDs: ${receiversKeys.map((k) => k['receiverId']).toList()}');
                }
              }
            } catch (e) {
              print('❌ Error parsing group receivers: $e');
            }
          }

          if (encryptedAesKeyToUse == null &&
              lastMessageSenderId != currentUserId) {
            // Check if there's a specific key for receiver in the root (sometimes happens in some APIs)
            encryptedAesKeyToUse =
                groupData['encryptedAesKeyForReceiver']?.toString() ??
                    groupData['encryptedAesKey']?.toString();
            if (encryptedAesKeyToUse != null) {
              print('✅ Using fallback receiver key from root');
            }
          }

          // If we still don't have a key, skip decryption
          if (encryptedAesKeyToUse == null) {
            print(
                '⚠️ No suitable AES key found for user $currentUserId, skipping decryption');
            // Don't attempt decryption, just return the original message or 'Attachment' if it looks like encrypted data
            if (_isAttachmentPath(lastMessage ?? '') ||
                _looksLikeEncryptedData(lastMessage ?? '')) {
              decryptedLastMessage = 'Attachment';
            } else {
              decryptedLastMessage =
                  lastMessage; // Keep original if it doesn't look encrypted
            }
          } else {
            // Clean Base64 strings before decryption
            final cleanIv = EncryptServices.cleanBase64String(iv!);
            final cleanMessage =
                EncryptServices.cleanBase64String(lastMessage!);
            final cleanKey =
                EncryptServices.cleanBase64String(encryptedAesKeyToUse);

            // If we have an encrypted AES key, try to decrypt the message
            if (cleanKey.isNotEmpty && cleanIv.isNotEmpty) {
              final result = await EncryptServices.decryptLastMessage(
                encryptedMessageBase64: cleanMessage,
                encryptedAesKeyBase64: cleanKey,
                ivBase64: cleanIv,
                privateKeyPem: privateKeyRef?.toString() ?? '',
              );

              if (result != null && result.isNotEmpty) {
                decryptedLastMessage = result;

                // 🎯 Parse reply data from decrypted content
                try {
                  final decoded = jsonDecode(decryptedLastMessage!);
                  if (decoded is Map && decoded.containsKey('text')) {
                    String text = decoded['text'] ?? '';
                    if (decoded.containsKey('replyTo') &&
                        decoded['replyTo'] != null) {
                      final replyTo = decoded['replyTo'];
                      final content = replyTo['Content'] ?? 'Message';
                      decryptedLastMessage =
                          '↩️ Replying to: ${content.length > 30 ? content.substring(0, 30) + '...' : content}';
                    } else {
                      decryptedLastMessage = text;
                    }
                  }
                } catch (parseError) {
                  // Not JSON, keep as is
                }

                print(
                    '✅ Successfully decrypted last message for group ${groupData['GroupID']}: $decryptedLastMessage');
              } else {
                print(
                    '❌ Failed to decrypt last message for group ${groupData['GroupID']}');
                // Fallback: if it looks like encrypted data, show 'Attachment', otherwise keep original
                if (_looksLikeEncryptedData(lastMessage ?? '')) {
                  decryptedLastMessage = 'Attachment';
                } else {
                  decryptedLastMessage =
                      lastMessage; // Keep original if it doesn't look encrypted
                }
              }
            } else {
              print('⚠️ Invalid encryption data, skipping decryption');
              if (_looksLikeEncryptedData(lastMessage ?? '')) {
                decryptedLastMessage = 'Attachment';
              } else {
                decryptedLastMessage = lastMessage;
              }
            }
          }
        } catch (e) {
          print(
              'Error decrypting last message for group ${groupData['GroupID']}: $e');
        }
      }

      // Update the group data with decrypted message
      return {
        ...groupData,
        'lastMessage': decryptedLastMessage, // Update the original field
        'decryptedLastMessage': decryptedLastMessage, // Add to separate field
      };
    } catch (e) {
      print(
          'Error processing group data for group ${groupData['GroupID']}: $e');
      return groupData; // Return original data on error
    }
  }

  bool _isAttachmentPath(String message) {
    // Check for common attachment patterns:

    // 1. Messages starting with '/' followed by random characters (encrypted file paths)
    if (message.startsWith('/') &&
        message.length > 10 &&
        message.contains('=')) {
      return true;
    }

    // 2. Messages containing file extensions (in case they're not encrypted)
    final fileExtensionPattern = RegExp(
        r'\.(pdf|jpg|jpeg|png|gif|bmp|webp|mp4|mov|avi|mkv|mp3|wav|doc|docx|xls|xlsx|ppt|pptx|zip|rar|txt)$',
        caseSensitive: false);

    if (fileExtensionPattern.hasMatch(message)) {
      return true;
    }

    // 3. Messages containing attachment keywords (for plaintext attachment indicators)
    if (message.toLowerCase().contains('attachment:') ||
        message.toLowerCase().contains('file:') ||
        message.toLowerCase().contains('encrypted_attachment:')) {
      return true;
    }

    // 4. Encrypted base64 strings that are likely attachments (long strings with /)
    if (message.contains('/') && message.contains('=') && message.length > 30) {
      return true;
    }

    return false;
  }

  bool _looksLikeEncryptedData(String message) {
    // Check if the message looks like Base64 encoded data (typical for encrypted content)
    if (message.isEmpty) return false;

    // Base64 pattern: contains only A-Z, a-z, 0-9, +, /, = and has reasonable length
    final base64Pattern = RegExp(r'^[A-Za-z0-9+/]+=*$');

    // Must be at least 8 characters and match Base64 pattern
    return message.length >= 8 && base64Pattern.hasMatch(message);
  }

  /// Safe substring helper to prevent RangeError
  String _safeSubstring(String text, int maxLength) {
    if (text.isEmpty) return '';
    if (text.length <= maxLength) return text;
    return text.substring(0, maxLength);
  }

  /// Determines if a new group message should be highlighted
  bool _shouldHighlightMessage(GroupMessage message, int currentUserId) {
    // Don't highlight messages sent by the current user
    if (message.senderID == currentUserId) {
      log("📝 Not highlighting - message sent by current user");
      return false;
    }

    // Check if current user has already seen this message
    if (message.seenBy != null && message.seenBy!.isNotEmpty) {
      final hasCurrentUserSeen = message.seenBy!.any((seenUser) {
        // Handle different formats of seenBy data
        if (seenUser is Map) {
          final userId =
              seenUser['userId'] ?? seenUser['userID'] ?? seenUser['id'];
          return userId?.toString() == currentUserId.toString();
        } else if (seenUser is int) {
          return seenUser == currentUserId;
        } else if (seenUser is String) {
          return seenUser == currentUserId.toString();
        }
        return false;
      });

      if (hasCurrentUserSeen) {
        log("📝 Not highlighting - current user has already seen this message");
        return false;
      }
    }

    // Highlight if it's a new message for the current user
    log("📝 Highlighting new message from user ${message.senderID}");
    return true;
  }

  MessageType _stringToMessageType(String type) {
    switch (type.toLowerCase()) {
      case 'image':
        return MessageType.image;
      case 'video':
        return MessageType.video;
      case 'document':
        return MessageType.document;
      case 'audio':
        return MessageType.audio;
      default:
        return MessageType.text;
    }
  }

  void _joinChatInBackground(String chatId) {
    Future.microtask(() {
      try {
        socket.emit('join_room', chatId);
      } catch (e) {
        log('Socket join error: $e');
      }
    });
  }

  void leaveCurrentChat() {
    if (_currentChatId != null) {
      _leaveChatInBackground(int.parse(_currentChatId!));
    }
  }

  void _leaveChatInBackground(int? chatId) {
    print("call_leaveChatInBackground");
    Future.microtask(() {
      try {
        if (socket?.connected == true) {
          socket?.emit('leave_room', chatId);
          print('🚪 Left chat room: $chatId');
        } else {
          print('⚠️ Socket not connected, cannot leave room');
        }
      } catch (e) {
        print('Socket leave error: $e');
      } finally {
        // Clean up tracking
        // _activeRooms.remove(chatId);
        if (_currentChatId == chatId) {
          _currentChatId = null;
        }
      }
    });
  }

  Future<List<Message>> _processMessagesInBatches(
    List<Message> messages,
    String? privateKey,
  ) async {
    final List<Message> decryptedMessages = [];
    const int batchSize = 5;

    for (int i = 0; i < messages.length; i += batchSize) {
      final end =
          i + batchSize > messages.length ? messages.length : i + batchSize;
      final batch = messages.sublist(i, end);

      final batchResults = await Future.wait(
        batch
            .map((message) => _decryptMessageWithFallback(message, privateKey)),
      );

      decryptedMessages.addAll(batchResults);

      if (end < messages.length) {
        await Future.delayed(const Duration(milliseconds: 1));
      }
    }

    return decryptedMessages;
  }

  Future<Message> _decryptMessageWithFallback(
      Message message, String? privateKey) async {
    try {
      final decryptedContent = await EncryptServices.decryptMessage(
        message,
        privateKey,
        state.currentUserId,
      );

      log("decryptedContentforreply$decryptedContent");

      // 🎯 Parse the decrypted content - it may be a JSON object with text + replyTo
      String actualContent = decryptedContent['text'] ?? '';
      ReplyToMessage? replyTo;

      try {
        final parsedContent = jsonDecode(actualContent);
        if (parsedContent is Map && parsedContent.containsKey('text')) {
          // Content is an object with text + replyTo
          actualContent = parsedContent['text'] ?? '';
          if (parsedContent['replyTo'] != null) {
            replyTo = ReplyToMessage.fromJson(
                Map<String, dynamic>.from(parsedContent['replyTo']));
            log('✅ Parsed replyTo from decrypted content: MessageID=${replyTo.content}');
          }
        }
      } catch (e) {
        // Content is just a plain string, not JSON
        log('Content is plain text, not JSON object: $e');
      }

      return Message(
        messageID: message.messageID,
        senderID: message.senderID,
        receiverID: message.receiverID,
        content: actualContent, // Use parsed text content
        attachment: message.attachment,
        uploadedUrls: message.uploadedUrls,
        sentAt: message.sentAt,
        isDeleted: message.isDeleted,
        isPinned: message.isPinned,
        isSeenBySender: message.isSeenBySender,
        isSeenByReceiver: message.isSeenByReceiver,
        chatID: message.chatID,
        type: message.type,
        isGroup: message.isGroup,
        iv: message.iv,
        encryptedAesKeyForSender: message.encryptedAesKeyForSender,
        encryptedAesKeyForReceiver: message.encryptedAesKeyForReceiver,
        groupReceivers: message.groupReceivers,
        isSending: false,
        error: null,
        replyTo: replyTo, // 🎯 Include parsed replyTo
      );
    } catch (e) {
      log('Decryption failed for message ${message.messageID}, using original: $e');
      return message.copyWith(isSending: false);
    }
  }

  Future<dio.MultipartFile> _platformFileToMultipartFile(
      PlatformFile platformFile) async {
    if (platformFile.bytes != null) {
      return dio.MultipartFile.fromBytes(
        platformFile.bytes!,
        filename: platformFile.name,
      );
    }
    if (platformFile.path != null) {
      return await dio.MultipartFile.fromFile(
        platformFile.path!,
        filename: platformFile.name,
      );
    }

    throw Exception('PlatformFile has no bytes or path');
  }
  // dev
  // static const String _baseUrl = "https://dev-ebv-backend-ffafgsdhg8chbvcy.southindia-01.azurewebsites.net";

  //prod
  static const String baseUrl =
      "https://ebv-backend-prod-djd7ehhue7fbc7ff.centralus-01.azurewebsites.net";

  Future<dynamic> uploadImage(files) async {
    final accessToken = await StorageServices.read('accessToken');
    try {
      state = state.copyWith(isUpload: true);
      final formData = dio.FormData();
      for (final file in files) {
        final multipartFile = await _platformFileToMultipartFile(file);
        formData.files.add(MapEntry('file', multipartFile));
      }

      dio.Dio dioInstance = dio.Dio();
      final response = await dioInstance.post(
        '$baseUrl/chat/users/upload',
        data: formData,
        options: dio.Options(
          headers: {
            'Content-Type': 'multipart/form-data',
            "Authorization": 'Bearer $accessToken',
          },
        ),
      );

      if (response.statusCode == 200) {
        final encryptedData = response.data['encryptedData'];
        final iv = response.data['iv'];
        if (encryptedData == null || iv == null) {
          throw Exception('Missing encrypted data or IV');
        }
        final decryptedResult = ApiService().decryptData(encryptedData, iv);

        final Map<String, dynamic> resultData;
        if (decryptedResult is String) {
          resultData = jsonDecode(decryptedResult);
        } else if (decryptedResult is Map<String, dynamic>) {
          resultData = decryptedResult;
        } else {
          throw Exception('Invalid decrypted data format');
        }

        if (resultData['Data'] != null &&
            resultData['Data'] is List &&
            resultData['Data'].isNotEmpty) {
          final imageUrls = resultData['Data'];
          state = state.copyWith(isUpload: false);
          return imageUrls;
        } else {
          Fluttertoast.showToast(
            msg: "Upload failed: No data in response",
            toastLength: Toast.LENGTH_SHORT,
            gravity: ToastGravity.BOTTOM,
            backgroundColor: Colors.red,
            textColor: Colors.white,
            fontSize: 16.0,
          );
          return null;
        }
      } else {
        Fluttertoast.showToast(
          msg: "Upload failed: Server error ${response.statusCode}",
          toastLength: Toast.LENGTH_SHORT,
          gravity: ToastGravity.BOTTOM,
          backgroundColor: Colors.red,
          textColor: Colors.white,
          fontSize: 16.0,
        );
        return null;
      }
    } catch (e) {
      state = state.copyWith(isUpload: false);
      Fluttertoast.showToast(
        msg: "Upload failed: ${e.toString()}",
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.BOTTOM,
        backgroundColor: Colors.red,
        textColor: Colors.white,
        fontSize: 16.0,
      );
      return null;
    }
  }

  Future<void> addGrpMember({
    required int GroupID,
    required List<String> Usernames,
  }) async {
    state = state.copyWith(isLoadingMember: true, error: null);
    try {
      final payload = {
        "GroupID": GroupID,
        "Usernames": Usernames,
      };

      final response =
          await ApiService().post('/chat/groups/addusers', payload);
      if (response.data == null) {
        throw Exception('No response data received');
      }
    } catch (error) {
      state = state.copyWith(
        isLoadingMember: false,
      );
      rethrow;
    }
  }

  Future<void> editMessage({
    required int messageId,
    required String newContent,
    required int receiverId,
    required bool isGroup,
  }) async {
    try {
      log('📝 Editing message: $messageId');

      // Update locally immediately for instant feedback
      final updatedMessages = state.messages.map((message) {
        if (message.messageID == messageId) {
          return message.copyWith(
            messageID: messageId,
            content: newContent.trim(),
            isEdited: true,
            editedAt: DateTime.now(),
          );
        }
        return message;
      }).toList();

      state = state.copyWith(messages: updatedMessages);

      // Prepare payload
      final payload = {
        'Content': newContent.trim(),
        'MessageID': messageId,
        'receiverID': receiverId,
        'isGroupChat': isGroup,
      };

      // Call API to update on server
      final response = await ApiService().post(
        '/chat/messages/edit',
        payload,
      );

      if (response.data == null) {
        throw Exception('No response data received');
      }

      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      dynamic decryptedData;
      if (encryptedData != null && iv != null) {
        decryptedData = ApiService().decryptData(encryptedData, iv);
      } else {
        decryptedData = response.data;
      }

      final updatedMessage = Message.fromJson(decryptedData);

      log("EditupdatedMessage${updatedMessage}");
      // Update with server response
      final finalMessages = state.messages.map((message) {
        if (message.messageID == messageId) {
          return updatedMessage;
        }
        return message;
      }).toList();

      state = state.copyWith(messages: finalMessages);

      // Emit socket event for real-time update
      socket.emit('editMessage', {
        'MessageID': messageId,
        'Content': updatedMessage.content.trim(),
        'receiverID': receiverId,
      });

      log('✅ Message edited successfully');
    } catch (e, stackTrace) {
      log('❌ Error editing message: $e');
      log('Stack trace: $stackTrace');

      // Revert local changes on error
      final revertedMessages = state.messages.map((message) {
        if (message.messageID == messageId) {
          return message.copyWith(
            // isEdited: false,
            editedAt: null,
          );
        }
        return message;
      }).toList();

      state = state.copyWith(
        messages: revertedMessages,
        error: 'Failed to edit message: ${e.toString()}',
      );
      rethrow;
    }
  }

  Future<void> deleteMessage({
    required int messageId,
  }) async {
    // Store original state for potential rollback
    final List<Message> originalMessages = List<Message>.from(state.messages);
    final List<ChatUser> originalChats = List<ChatUser>.from(state.chats);
    bool serverDeleteSuccessful = false;

    try {
      log('🗑️ Starting deletion of message ID: $messageId');

      // 1. Find the message
      final messageIndex =
          state.messages.indexWhere((msg) => msg.messageID == messageId);
      if (messageIndex == -1) {
        log('⚠️ Message $messageId not found in local list');
        return;
      }
      final messageToDelete = state.messages[messageIndex];

      // 2. Immediately remove from local state for instant UI update
      final updatedMessages = List<Message>.from(state.messages)
        ..removeAt(messageIndex);

      state = state.copyWith(messages: updatedMessages);
      log('✅ Message removed from local list');

      // 3. Update chat list if this was the last message
      if (state.chats.isNotEmpty) {
        final updatedChats = List<ChatUser>.from(state.chats);
        bool chatUpdated = false;

        for (int i = 0; i < updatedChats.length; i++) {
          if (updatedChats[i].messageID == messageId) {
            // Find new last message for this chat
            final chatId = updatedChats[i].chatID;
            final chatMessages = updatedMessages.where((msg) {
              return (msg.senderID == chatId &&
                      msg.receiverID == state.currentUserId) ||
                  (msg.receiverID == chatId &&
                      msg.senderID == state.currentUserId);
            }).toList();

            if (chatMessages.isNotEmpty) {
              chatMessages.sort((a, b) => b.sentAt.compareTo(a.sentAt));
              final newLastMessage = chatMessages.first;
              updatedChats[i] = updatedChats[i].copyWith(
                lastMessage: newLastMessage.content,
                decryptedLastMessage: null, // Will be decrypted later
                senderID: newLastMessage.senderID,
                lastMessageTime: newLastMessage.sentAt,
                iv: newLastMessage.iv,
                encryptedAesKeyForSender:
                    newLastMessage.encryptedAesKeyForSender,
                encryptedAesKeyForReceiver:
                    newLastMessage.encryptedAesKeyForReceiver,
              );
            } else {
              updatedChats[i] = updatedChats[i].copyWith(
                lastMessage: null,
                decryptedLastMessage: null,
                senderID: null,
                lastMessageTime: null,
                iv: null,
                encryptedAesKeyForSender: null,
                encryptedAesKeyForReceiver: null,
              );
            }
            chatUpdated = true;
          }
        }

        if (chatUpdated) {
          state = state.copyWith(chats: updatedChats);
          log('✅ Chat list updated');
        }
      }

      // 4. Call API to delete on server
      log('📡 Calling delete API...');
      final response = await ApiService().post(
        '/chat/messages/delete',
        {'MessageID': messageId},
      );

      if (response.statusCode != 200) {
        throw Exception('Server returned ${response.statusCode}');
      }

      serverDeleteSuccessful = true;
      log('✅ Message deleted on server');

      // 5. Emit socket event
      try {
        socket.emit('deleteMessage', {'MessageID': messageId});
        log('📢 Socket event emitted');
      } catch (e) {
        log('⚠️ Socket emit failed: $e');
      }

      log('🎉 Message deletion completed successfully');
    } catch (e, stackTrace) {
      log('❌ Error deleting message: $e');
      log('Stack trace: $stackTrace');

      // Rollback only if server deletion failed
      if (!serverDeleteSuccessful) {
        log('↩️ Rolling back changes...');
        state = state.copyWith(
          messages: originalMessages,
          chats: originalChats,
          error: 'Failed to delete message. Please try again.',
        );
      }

      rethrow;
    }
  }

  void clearError() {
    if (!mounted) return;

    state = state.copyWith(error: null);
  }

  void clearMessages() {
    state = state.copyWith(messages: []);
  }
}

final chatProvider = StateNotifierProvider<ChatNotifier, ChatState>((ref) {
  return ChatNotifier(ref);
});
