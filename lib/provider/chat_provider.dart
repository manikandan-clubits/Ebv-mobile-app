import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:dio/dio.dart' as dio;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:socket_io_client/socket_io_client.dart';
import '../models/chat_model.dart';
import '../models/group_model.dart';
import '../services/api_service.dart';
import '../services/socket_service.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import '../services/storage_services.dart';
import 'package:flutter/material.dart';
import 'chat_encrpt_provider.dart';
import '../services/encryptions.dart';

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

  ChatState({
    this.messageSeenStatus = const {},
    this.totalUnreadCount = 0,
    this.groupUnreadCount = 0,
    this.typingStatus,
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
    this.isConnected = false,
    this.error,
    this.isCreatingGroup = false,
    this.isLoadingMember = false,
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
    bool? grpMsgLoading,
    bool? chatMsgLoading,
    bool? grpListLoading,
    String? currentChatId,
    String? currentUserName,
    int? currentUserId,
    int? currentGroupId,
    bool? isConnected,
    String? error,
    bool? isCreatingGroup,
    bool? isLoadingMember,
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
      grpMsgLoading: grpMsgLoading ?? this.grpMsgLoading,
      chatListLoading: chatListLoading ?? this.chatListLoading,
      chatMsgLoading: chatMsgLoading ?? this.chatMsgLoading,
      grpListLoading: grpListLoading ?? this.grpListLoading,
      currentChatId: currentChatId ?? this.currentChatId,
      currentUserId: currentUserId ?? this.currentUserId,
      currentUserName: currentUserName ?? this.currentUserName,
      currentGroupId: currentGroupId ?? this.currentGroupId,
      isConnected: isConnected ?? this.isConnected,
      error: error ?? this.error,
      isCreatingGroup: isCreatingGroup ?? this.isCreatingGroup,
      isLoadingMember: isLoadingMember ?? this.isLoadingMember,
      typingStatus: typingStatus ?? this.typingStatus,
      typingUserId: typingUserId ?? this.typingUserId,
      typingStartedAt: typingStartedAt ?? this.typingStartedAt,
    );
  }
}

class ChatNotifier extends StateNotifier<ChatState> {
  final Ref ref;
  final SocketService socketService;
  late IO.Socket socket;
  int? _currentUserId;
  String? _currentChatId;
  String? _currentUserName;
  Timer? _activeUsersTimer;
  Timer? _typingTimer;

  ChatNotifier(this.ref, this.socketService) : super(ChatState()) {
    initializeSocket();
    loadSingleChatUsers();
    loadGroups();
  }

  Future<void> initializeSocket() async {
    await _getCurrentUserId();
    connectToSocket();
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
    log("🔌 Initializing socket connection...");

    socket = IO.io(
      'https://dev-ebv-backend-ffafgsdhg8chbvcy.southindia-01.azurewebsites.net',
      <String, dynamic>{
        'transports': ['websocket'],
        'autoConnect': true,
        'reconnection': true,
        'reconnectionAttempts': 5,
        'forceNew': true,
      },
    );

    socket.onConnect((_) {
      log('✅ Connected to socket server successfully!');
      log('Socket ID: ${socket.id}');
      state = state.copyWith(isConnected: true);

      if (_currentUserId != null) {
        log('👤 Registering user with userId: $_currentUserId');
        socket.emit('register', _currentUserId);
        log('✅ register event emitted');
      } else {
        log('⚠️ Warning: _currentUserId is null, cannot join user room');
      }
    });

    socket.onDisconnect((reason) {
      log('❌ Disconnected from socket server');
      log('Reason: $reason');
      state = state.copyWith(isConnected: false);
    });

    // MARK: - Socket Listeners for Message Seen
    socket.on('messageseenbyreceiver', (data) {
      log('📩 Message seen by receiver event received: $data');
      _handleMessageSeenByReceiver(data);
    });

    socket.on('updateGroupMessageSeen', (data) {
      log('👥 Group message seen event received: $data');
      _handleGroupMessageSeen(data);
    });

    socket.on('editMessageUpdated', (data) {
      log('📝 Message edited event received: $data');
      _handleMessageEdited(data);
    });

    socket.on('deleteMessageUpdated', (data) {
      log('🗑️ Message deleted event received: $data');
      _handleMessageDeleted(data);
    });

    socket.onConnectError((error) {
      log('❌ Socket connection error: $error');
      state = state.copyWith(isConnected: false);
    });

    // MARK: - Typing Indicators
    socket.on('typing', (data) {
      _handleTypingEvent(data);
    });

    socket.on('typing_response', (data) {
      _handleTypingEvent(data);
    });

    socket.on('stop_typing_response', (data) {
      _handleStopTypingEvent(data);
    });

    // MARK: - Message Receiving
    socket.on('receive_message', (data) {
      log("📩 receive_message event received");
      _handleIncomingMessage(data);
    });

    socket.on('message_response', (data) {
      log("📩 message_response event received");
      _handleIncomingMessage(data);
    });

    // // MARK: - Message Seen Confirmation
    // socket.on('messageSeen', (data) {
    //   log('✅ Message seen confirmation received: $data');
    //   _handleMessageSeenConfirmation(data);
    // });

    socket.on('groupMessageSeen', (data) {
      log('👥 Group message seen confirmation received: $data');
      // _handleGroupMessageSeenConfirmation(data);
    });
  }

  // MARK: - Message Seen Methods (Simplified and Fixed)

  Future<void> markMessagesAsSeen({
    required int otherUserId,
    required bool isGroupChat,
    int? groupId,
  }) async {
    try {
      final currentUserId = state.currentUserId;
      if (currentUserId == null) return;

      if (isGroupChat && groupId != null) {
        // Handle group chat
        await markGroupMessagesAsSeen(groupId: groupId);

        // Update local group messages as seen
        final updatedGroupMessages =
            List<GroupMessage>.from(state.groupMessages);
        bool updated = false;

        for (int i = 0; i < updatedGroupMessages.length; i++) {
          final message = updatedGroupMessages[i];
          if (message.groupID == groupId &&
              message.senderID != currentUserId &&
              !message.isSeenByReceiver) {
            updatedGroupMessages[i] = message.copyWith(
              isSeenByReceiver: true,
            );
            updated = true;
          }
        }

        if (updated) {
          state = state.copyWith(groupMessages: updatedGroupMessages);
        }
      } else {
        // Handle individual chat
        await markAllMessagesFromSenderAsSeen(
          senderId: otherUserId,
          receiverId: currentUserId,
        );
      }

      log('✅ Messages marked as seen for ${isGroupChat ? 'group $groupId' : 'user $otherUserId'}');
    } catch (e) {
      log('❌ Failed to mark messages as seen: $e');
    }
  }

// Method 2: Mark all messages from a specific sender as seen
  Future<void> markAllMessagesFromSenderAsSeen({
    required int senderId,
    required int receiverId,
  }) async {
    try {
      log('📝 Marking all messages from sender $senderId as seen');

      final currentUserId = state.currentUserId;
      if (currentUserId == null) return;

      // Update local state first (optimistic update)
      bool updated = false;
      final updatedMessages = List<Message>.from(state.messages);

      for (int i = 0; i < updatedMessages.length; i++) {
        final message = updatedMessages[i];
        if (message.senderID == senderId &&
            message.receiverID == receiverId &&
            !message.isSeenByReceiver) {
          updatedMessages[i] = message.copyWith(
            isSeenByReceiver: true,
          );
          updated = true;
        }
      }

      if (updated) {
        state = state.copyWith(messages: updatedMessages);
      }

      // Update contact status
      _updateContactSeenStatus(
        senderId: senderId,
        receiverId: receiverId,
      );

      // Call API to notify server
      final response = await ApiService().post(
        '/chat/messages/seenbyreceiver',
        {
          'senderid': senderId,
          'receiverid': receiverId,
        },
      );

      if (response.data == null) {
        log('⚠️ No response data received for batch seen');
        return;
      }

      // Handle encrypted response
      dynamic result = response.data;
      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData != null && iv != null) {
        result = ApiService().decryptData(encryptedData, iv);
      }

      // Extract the message data from response
      final messageData = result['message'] ?? result;

      // Emit socket event to notify Web/React
      socket.emit('messageSeen', {
        'message': messageData,
        'ReceiverId': receiverId,
        'SenderId': senderId,
      });

      log('✅ All messages from sender $senderId marked as seen');
    } catch (e, stackTrace) {
      log('❌ Failed to mark messages as seen: $e');
      log('Stack trace: $stackTrace');
    }
  }

// Method 3: Mark group messages as seen
  Future<void> markGroupMessagesAsSeen({
    required int groupId,
  }) async {
    try {
      log('📝 Marking group $groupId messages as seen');

      final currentUserId = state.currentUserId;
      if (currentUserId == null) return;

      // Update local state first (optimistic update)
      bool updated = false;
      final updatedGroupMessages = List<GroupMessage>.from(state.groupMessages);

      for (int i = 0; i < updatedGroupMessages.length; i++) {
        final message = updatedGroupMessages[i];
        if (message.groupID == groupId &&
            message.senderID != currentUserId &&
            !message.isSeenByReceiver) {
          updatedGroupMessages[i] = GroupMessage(
            messageID: message.messageID,
            chatID: message.chatID,
            senderID: message.senderID,
            receiverID: message.receiverID,
            attachment: message.attachment,
            uploadedUrls: message.uploadedUrls,
            content: message.content,
            sentAt: message.sentAt,
            isDeleted: message.isDeleted,
            isPinned: message.isPinned,
            isSeenBySender: message.isSeenBySender,
            isSeenByReceiver: true,
            groupID: message.groupID,
            isSeenAll: 1,
            author: message.author,
            iv: message.iv,
            encryptedAesKeyForSender: message.encryptedAesKeyForSender,
            groupReceivers: message.groupReceivers,
          );
          updated = true;
        }
      }

      if (updated) {
        state = state.copyWith(groupMessages: updatedGroupMessages);
      }

      // Call API to mark group messages as seen
      final response = await ApiService().post(
        '/chat/groups/messageseen',
        {'groupId': groupId},
      );

      if (response.data == null) {
        log('⚠️ No response data received for group seen');
        return;
      }

      // Handle encrypted response
      dynamic result = response.data;
      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData != null && iv != null) {
        result = ApiService().decryptData(encryptedData, iv);
      }

      // Extract fully seen messages
      final fullySeenMessages =
          result['response']?['fullySeenMessages'] as List<dynamic>? ?? [];

      // Emit socket event to notify Web/React
      socket.emit('groupMessageSeen', {
        'fullyseenmessages': fullySeenMessages,
        'GroupID': groupId,
        'UserID': currentUserId,
      });

      log('✅ Group messages marked as seen for group $groupId');
    } catch (e, stackTrace) {
      log('❌ Failed to mark group messages as seen: $e');
      log('Stack trace: $stackTrace');
    }
  }

// MARK: - Fixed Socket Event Handlers

  void _handleMessageSeenByReceiver(dynamic data) {
    try {
      log('📩 Web notified: Message seen by receiver - $data');

      if (data is! Map<String, dynamic>) {
        log('⚠️ Invalid data format for messageseenbyreceiver');
        return;
      }

      // React sends different structures
      // Try to extract message data
      dynamic messageData = data;

      // Structure 1: { message: { message: {...} } }
      if (data.containsKey('message')) {
        final nested = data['message'];
        if (nested is Map<String, dynamic> && nested.containsKey('message')) {
          messageData = nested['message'];
        } else {
          messageData = nested;
        }
      }

      if (messageData is! Map<String, dynamic>) {
        log('⚠️ Could not extract message data: $data');
        return;
      }

      // Extract IDs
      final messageId = messageData['MessageID'] ?? messageData['messageID'];
      final senderId = messageData['SenderId'] ??
          messageData['senderID'] ??
          messageData['SenderID'];
      final receiverId = messageData['receiverId'] ??
          messageData['receiverID'] ??
          messageData['ReceiverID'];

      if (messageId == null || senderId == null || receiverId == null) {
        log('⚠️ Missing IDs in message seen event');
        return;
      }

      log('🔍 Web read message: messageId=$messageId, senderId=$senderId, receiverId=$receiverId');

      // Convert IDs to int
      final messageIdInt =
          messageId is int ? messageId : int.tryParse(messageId.toString());
      final senderIdInt =
          senderId is int ? senderId : int.tryParse(senderId.toString());
      final receiverIdInt =
          receiverId is int ? receiverId : int.tryParse(receiverId.toString());

      if (messageIdInt == null ||
          senderIdInt == null ||
          receiverIdInt == null) {
        log('⚠️ Invalid ID format');
        return;
      }

      // Check if current user sent this message (someone else read it)
      if (receiverIdInt == state.currentUserId) {
        // Someone else read MY message (I'm the sender)
        _updateMessageDeliveryStatus(messageIdInt, isSeenBySender: true);
        log('✅ Updated my sent message $messageIdInt as seen by receiver');
      } else if (senderIdInt == state.currentUserId) {
        // I read someone else's message (I'm the receiver)
        _updateMessageDeliveryStatus(messageIdInt, isSeenByReceiver: true);
        log('✅ Updated received message $messageIdInt as seen by me');
      }

      // Update contact status
      _updateContactSeenStatus(
        senderId: senderIdInt,
        receiverId: receiverIdInt,
      );
    } catch (e, stackTrace) {
      log('❌ Error handling messageseenbyreceiver: $e');
      log('Stack trace: $stackTrace');
      log('Problematic data: $data');
    }
  }

  void _handleGroupMessageSeen(dynamic data) {
    try {
      log('👥 Web notified: Group message seen - $data');

      if (data is! Map<String, dynamic>) {
        log('⚠️ Invalid data format for updateGroupMessageSeen');
        return;
      }

      final groupId = data['GroupID'] ?? data['groupId'];
      final fullySeenMessages =
          data['fullyseenmessages'] as List<dynamic>? ?? [];
      final userId = data['UserID'] ?? data['userId'];

      if (groupId == null) {
        log('⚠️ No groupId in group message seen event');
        return;
      }

      // Convert IDs
      final groupIdInt =
          groupId is int ? groupId : int.tryParse(groupId.toString());
      final userIdInt =
          userId is int ? userId : int.tryParse(userId?.toString() ?? '');

      if (groupIdInt == null) {
        log('⚠️ Invalid groupId format');
        return;
      }

      // Convert seen message IDs to integers
      final seenMessageIds = fullySeenMessages
          .map((id) {
            if (id is int) return id;
            if (id is String) return int.tryParse(id);
            return null;
          })
          .whereType<int>()
          .toList();

      log('🔍 Group seen: groupId=$groupIdInt, userId=$userIdInt, messages=${seenMessageIds.length}');

      // Update group messages as seen
      _updateGroupMessagesSeenStatus(groupIdInt, seenMessageIds);

      log('✅ Updated group $groupIdInt messages as seen (Web → Flutter)');
    } catch (e, stackTrace) {
      log('❌ Error handling updateGroupMessageSeen: $e');
      log('Stack trace: $stackTrace');
    }
  }

// MARK: - Fixed State Update Methods

  void _updateMessageDeliveryStatus(
    dynamic messageId, {
    bool isSeenBySender = false,
    bool isSeenByReceiver = false,
    bool isRead = false,
  }) {
    try {
      final messageIdInt =
          messageId is int ? messageId : int.tryParse(messageId.toString());
      if (messageIdInt == null) return;

      log('🔄 Updating message status: $messageIdInt, isSeenBySender=$isSeenBySender, isSeenByReceiver=$isSeenByReceiver');

      bool updated = false;

      // Update individual messages
      if (state.messages.isNotEmpty) {
        final updatedMessages = List<Message>.from(state.messages);
        for (int i = 0; i < updatedMessages.length; i++) {
          final message = updatedMessages[i];
          if (message.messageID == messageIdInt) {
            updatedMessages[i] = message.copyWith(
              isSeenBySender: isSeenBySender || message.isSeenBySender,
              isSeenByReceiver: isSeenByReceiver || message.isSeenByReceiver,
            );
            updated = true;
            break;
          }
        }
        if (updated) {
          state = state.copyWith(messages: updatedMessages);
        }
      }

      // Update group messages
      if (state.groupMessages.isNotEmpty) {
        final updatedGroupMessages =
            List<GroupMessage>.from(state.groupMessages);
        for (int i = 0; i < updatedGroupMessages.length; i++) {
          final message = updatedGroupMessages[i];
          if (message.messageID == messageIdInt) {
            updatedGroupMessages[i] = GroupMessage(
              messageID: message.messageID,
              chatID: message.chatID,
              senderID: message.senderID,
              receiverID: message.receiverID,
              attachment: message.attachment,
              uploadedUrls: message.uploadedUrls,
              content: message.content,
              sentAt: message.sentAt,
              isDeleted: message.isDeleted,
              isPinned: message.isPinned,
              isSeenBySender: isSeenBySender || message.isSeenBySender,
              isSeenByReceiver: isSeenByReceiver || message.isSeenByReceiver,
              groupID: message.groupID,
              isSeenAll: isRead ? 1 : message.isSeenAll,
              author: message.author,
              iv: message.iv,
              encryptedAesKeyForSender: message.encryptedAesKeyForSender,
              groupReceivers: message.groupReceivers,
            );
            updated = true;
            break;
          }
        }
        if (updated) {
          state = state.copyWith(groupMessages: updatedGroupMessages);
        }
      }
    } catch (e, stackTrace) {
      log('❌ Error in _updateMessageDeliveryStatus: $e');
      log('Stack trace: $stackTrace');
    }
  }

  void _updateGroupMessagesSeenStatus(int groupId, List<int> seenMessageIds) {
    if (seenMessageIds.isEmpty) return;

    try {
      bool changesMade = false;
      final updatedGroupMessages = List<GroupMessage>.from(state.groupMessages);

      for (int i = 0; i < updatedGroupMessages.length; i++) {
        final message = updatedGroupMessages[i];

        if (message.groupID == groupId &&
            seenMessageIds.contains(message.messageID) &&
            !message.isSeenByReceiver) {
          updatedGroupMessages[i] = GroupMessage(
            messageID: message.messageID,
            chatID: message.chatID,
            senderID: message.senderID,
            receiverID: message.receiverID,
            attachment: message.attachment,
            uploadedUrls: message.uploadedUrls,
            content: message.content,
            sentAt: message.sentAt,
            isDeleted: message.isDeleted,
            isPinned: message.isPinned,
            isSeenBySender: true,
            isSeenByReceiver: true,
            groupID: message.groupID,
            isSeenAll: 1,
            author: message.author,
            iv: message.iv,
            encryptedAesKeyForSender: message.encryptedAesKeyForSender,
            groupReceivers: message.groupReceivers,
          );
          changesMade = true;
        }
      }

      if (changesMade) {
        state = state.copyWith(groupMessages: updatedGroupMessages);
        log('✅ Updated ${seenMessageIds.length} group messages as seen');
      }
    } catch (e, stackTrace) {
      log('❌ Error updating group messages seen status: $e');
      log('Stack trace: $stackTrace');
    }
  }

  void _updateContactSeenStatus(
      {required dynamic senderId, required dynamic receiverId}) {
    try {
      final currentUserId = state.currentUserId;
      if (currentUserId == null) return;

      // Convert IDs to int for comparison
      final senderIdInt =
          senderId is int ? senderId : int.tryParse(senderId.toString());
      final receiverIdInt =
          receiverId is int ? receiverId : int.tryParse(receiverId.toString());

      if (senderIdInt == null || receiverIdInt == null) return;

      final updatedChats = List<ChatUser>.from(state.chats);
      bool updated = false;

      for (int i = 0; i < updatedChats.length; i++) {
        final contact = updatedChats[i];

        // If I received messages from this contact and now I've read them
        if (contact.userID == senderIdInt && receiverIdInt == currentUserId) {
          updatedChats[i] = contact.copyWith(
            isSeenByReceiver: true,
            unreadCount: 0,
          );
          updated = true;
          log('✅ Updated contact $senderIdInt: I read their messages');
        }
        // If I sent messages to this contact and they've read them
        else if (contact.userID == receiverIdInt &&
            senderIdInt == currentUserId) {
          updatedChats[i] = contact.copyWith(
            isSeenBySender: true,
          );
          updated = true;
          log('✅ Updated contact $receiverIdInt: They read my messages');
        }
      }

      if (updated) {
        state = state.copyWith(chats: updatedChats);
      }
    } catch (e, stackTrace) {
      log('❌ Error updating contact seen status: $e');
      log('Stack trace: $stackTrace');
    }
  }

  Future<void> _autoMarkMessagesAsSeen(int otherUserId) async {
    try {
      final currentUserId = state.currentUserId;
      if (currentUserId == null) return;

      // Check if there are unread messages from this user
      final hasUnreadMessages = state.messages.any((msg) {
        return msg.senderID == otherUserId &&
            msg.receiverID == currentUserId &&
            !msg.isSeenByReceiver;
      });

      if (hasUnreadMessages) {
        log('📱 Auto-marking messages as seen from user $otherUserId');

        await markAllMessagesFromSenderAsSeen(
          senderId: otherUserId,
          receiverId: currentUserId,
        );
      }
    } catch (e) {
      log('❌ Error auto-marking messages as seen: $e');
    }
  }

  void updateMessageSeenStatus({
    required int messageId,
    bool isSeenBySender = false,
    bool isSeenByReceiver = false,
  }) {
    try {
      log('🔄 Updating message $messageId seen status locally');

      // Update individual messages
      bool updated = false;
      final updatedMessages = List<Message>.from(state.messages);

      for (int i = 0; i < updatedMessages.length; i++) {
        if (updatedMessages[i].messageID == messageId) {
          updatedMessages[i] = updatedMessages[i].copyWith(
            isSeenBySender: isSeenBySender || updatedMessages[i].isSeenBySender,
            isSeenByReceiver:
                isSeenByReceiver || updatedMessages[i].isSeenByReceiver,
          );
          updated = true;
          break;
        }
      }

      if (updated) {
        state = state.copyWith(messages: updatedMessages);
        log('✅ Message $messageId updated locally');
      }
    } catch (e) {
      log('❌ Error updating message seen status locally: $e');
    }
  }

  void _updateUnreadCounts() {
    try {
      // Calculate total unread messages (same as React's totalChatMessage)
      final totalUnread = state.messages.where((msg) {
        return msg.senderID != state.currentUserId && !msg.isSeenByReceiver;
      }).length;

      // Calculate chat count (same as React's chatCount)
      final chatCount = state.chats.where((chat) {
        return chat.unreadCount != null &&
            (chat.unreadCount is List
                ? (chat.unreadCount as List).isNotEmpty
                : chat.unreadCount > 0);
      }).length;

      state = state.copyWith(
        totalUnreadCount: totalUnread,
      );

      log('📊 Unread counts updated: Total=$totalUnread, Chats=$chatCount');
    } catch (e) {
      log('❌ Error updating unread counts: $e');
    }
  }

  void _updateGroupUnreadCounts() {
    try {
      // Calculate total unread group messages
      final totalGroupUnread = state.groupMessages.where((msg) {
        return msg.senderID != state.currentUserId && !msg.isSeenByReceiver;
      }).length;

      // Calculate group count
      final groupCount = state.groups.where((group) {
        return group.unreadCount > 0;
      }).length;

      state = state.copyWith(
        groupUnreadCount: totalGroupUnread,
      );

      log('📊 Group unread counts updated: Total=$totalGroupUnread, Groups=$groupCount');
    } catch (e) {
      log('❌ Error updating group unread counts: $e');
    }
  }

  // MARK: - Typing Indicators

  void startTyping({
    required int senderId,
    required String senderName,
    required int receiverId,
    required int? groupId,
    required bool isGroupChat,
  }) {
    // Cancel existing timer
    _typingTimer?.cancel();

    final typingData = {
      'senderID': senderId,
      'senderName': senderName,
      'receiverID': receiverId,
      'groupID': groupId,
      'isGroupChat': isGroupChat,
    };

    log('✍️ Sending start_typing event: $typingData');
    socket.emit('start_typing', typingData);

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
      'groupID': groupId,
      'isGroupChat': isGroupChat,
    };

    log('🛑 Sending stop_typing event: $typingData');
    socket.emit('stop_typing', typingData);
  }

  void _handleTypingEvent(dynamic data) {
    try {
      Map<String, dynamic> typingData;

      if (data is String) {
        typingData = Map<String, dynamic>.from(jsonDecode(data));
      } else if (data is Map<String, dynamic>) {
        typingData = data;
      } else if (data is Map) {
        typingData = Map<String, dynamic>.from(data);
      } else {
        return;
      }

      final bool isGroupChat = typingData['isGroupChat'] ?? false;
      final int senderId =
          typingData['senderID'] ?? typingData['senderId'] ?? 0;
      final String senderName = typingData['senderName'] ?? '';

      if (isGroupChat) {
        final int? groupId = typingData['groupID'] ?? typingData['groupId'];
        if (groupId == state.currentGroupId) {
          state = state.copyWith(
            typingStatus: '$senderName is typing...',
            typingUserId: senderId,
          );
        }
      } else {
        final int? receiverId = typingData['receiverID'];
        if (receiverId == state.currentUserId) {
          state = state.copyWith(
            typingStatus: '$senderName is typing...',
            typingUserId: senderId,
          );
        }
      }
    } catch (e) {
      log('❌ Error handling typing event: $e');
    }
  }

  void _handleStopTypingEvent(dynamic data) {
    try {
      Map<String, dynamic> typingData;

      if (data is String) {
        typingData = Map<String, dynamic>.from(jsonDecode(data));
      } else if (data is Map<String, dynamic>) {
        typingData = data;
      } else if (data is Map) {
        typingData = Map<String, dynamic>.from(data);
      } else {
        return;
      }

      final bool isGroupChat = typingData['isGroupChat'] ?? false;
      final int? senderId = typingData['senderID'] ?? typingData['senderId'];

      if (isGroupChat) {
        final int? groupId = typingData['groupID'] ?? typingData['groupId'];
        if (groupId == state.currentGroupId) {
          state = state.copyWith(
            typingStatus: "",
            typingUserId: null,
          );
        }
      } else {
        final int? receiverId = typingData['receiverID'];
        if (receiverId == state.currentUserId) {
          state = state.copyWith(
            typingStatus: "",
            typingUserId: null,
          );
        }
      }
    } catch (e) {
      log('❌ Error handling stop typing event: $e');
    }
  }

  // MARK: - Load Messages (with seen logic)

  Future<void> loadMessages(String chatId, int userId) async {
    if (state.chatMsgLoading && state.currentChatId == chatId) {
      log('Already loading messages for chat $chatId, skipping...');
      return;
    }

    _currentChatId = chatId;
    state = state.copyWith(
      chatMsgLoading: true,
      currentChatId: chatId,
      error: null,
    );

    try {
      // Join chat room
      _joinChatInBackground(chatId);

      final response = await ApiService().post('/chat/messages/singlelist', {
        "SelectedUserId": userId,
      }).timeout(const Duration(seconds: 30));

      if (response.data == null) {
        throw Exception('No response data received');
      }

      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData == null || iv == null) {
        throw Exception('Missing encrypted data or IV');
      }

      // Decrypt the main response
      final result =await ApiService().decryptData(encryptedData, iv);

      if (result != null && result is List) {
        List<dynamic> rawMessages = result;

        List<Message> messagesList = rawMessages.map((m) {
          if (m is Message) {
            return m;
          } else if (m is Map<String, dynamic>) {
            return Message.fromJson(m);
          } else {
            throw FormatException('Invalid message format: $m');
          }
        }).toList();

        // Process messages with decryption
        final chatKeysState = ref.read(chatKeysProvider);
        List<Message> decryptedMessages = await _processMessagesInBatches(
          messagesList,
          chatKeysState.senderKeys?.privateKey,
        );

        // Sort by latest first
        decryptedMessages.sort((a, b) => b.sentAt.compareTo(a.sentAt));

        // Update state
        state = state.copyWith(
          messages: decryptedMessages,
          chatMsgLoading: false,
          error: null,
        );
        // Auto-mark messages as seen when user opens chat
        await _autoMarkMessagesAsSeen(userId);
        // Mark messages as seen if they're from the other user
        _markMessagesAsSeenInBackground(chatId, userId);
      } else {
        throw Exception('Failed to decrypt response data');
      }
    } catch (error) {
      log('Error loading messages: $error');
      state = state.copyWith(
        chatMsgLoading: false,
        error: 'Failed to load messages: ${error.toString()}',
      );
    }
  }

  Future<void> loadGroupMessages(int groupId) async {
    state = state.copyWith(
      grpMsgLoading: true,
      currentGroupId: groupId,
      error: null,
      groupMessages: [],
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

      // Handle both encrypted and unencrypted responses
      dynamic decryptedData;
      if (encryptedData != null && iv != null) {
        decryptedData = ApiService().decryptData(encryptedData, iv);
      } else {
        // If no encryption, use the raw data
        decryptedData = response.data;
      }

      if (decryptedData != null) {
        List<dynamic> messagesData;

        // Extract the messages list from different possible response structures
        if (decryptedData is Map && decryptedData.containsKey('messageList')) {
          messagesData = decryptedData['messageList'] as List;
        } else if (decryptedData is Map &&
            decryptedData.containsKey('messages')) {
          messagesData = decryptedData['messages'] as List;
        } else if (decryptedData is List) {
          messagesData = decryptedData;
        } else {
          throw Exception(
              'Unexpected response format: ${decryptedData.runtimeType}');
        }

        // Safe conversion of messages data to GroupMessage objects
        List<GroupMessage> messagesList = messagesData.map((m) {
          try {
            Map<String, dynamic> messageJson;

            if (m is Map<String, dynamic>) {
              // If it's already Map<String, dynamic>, use it directly
              messageJson = m;
            } else if (m is Map) {
              // If it's a Map but not specifically Map<String, dynamic>, convert it
              messageJson = Map<String, dynamic>.from(m);
            } else if (m is String) {
              // If it's a string, try to parse it as JSON
              try {
                messageJson = Map<String, dynamic>.from(jsonDecode(m));
              } catch (e) {
                throw Exception('Failed to parse message string as JSON: $e');
              }
            } else {
              throw Exception('Unexpected message data type: ${m.runtimeType}');
            }

            return GroupMessage.fromJson(messageJson);
          } catch (e, stackTrace) {
            log('Error converting message data to GroupMessage: $e');
            log('Problematic data: $m');
            log('Stack trace: $stackTrace');

            // Return a default error message instead of crashing
            return GroupMessage(
              messageID: DateTime.now().millisecondsSinceEpoch,
              senderID: 0,
              content: 'Error loading message: ${e.toString()}',
              sentAt: DateTime.now(),
              isDeleted: false,
              isPinned: false,
              isSeenBySender: true,
              isSeenByReceiver: false,
              groupID: groupId,
              isSeenAll: 0,
              author: 'System',
            );
          }
        }).toList();

        final chatKeysState = ref.read(chatKeysProvider);
        final senderPrivateKey = await chatKeysState.senderKeys?.privateKey;
        final currentUserId = state.currentUserId;

        print("grpMembersenderPrivateKey$senderPrivateKey");

        // Decrypt each group message
        List<GroupMessage> decryptedMessages = await Future.wait(
          messagesList.map((groupMessage) async {
            try {
              // Check if message needs decryption
              final isEncrypted = groupMessage.iv != null &&
                  (groupMessage.encryptedAesKeyForSender != null ||
                      groupMessage.groupReceivers != null);

              if (!isEncrypted) {
                print(
                    'Group message ${groupMessage.messageID} is not encrypted');
                return groupMessage;
              }

              if (senderPrivateKey == null) {
                print('Missing private key for decryption');
                return groupMessage.copyWith(
                  content: '[Encrypted - No Key]',
                );
              }

              if (currentUserId == null) {
                print('Missing current user ID');
                return groupMessage.copyWith(
                  content: '[Encrypted - No User ID]',
                );
              }

              print('Decrypting group message ${groupMessage.messageID}');
              print('IV: ${groupMessage.iv}');
              print(
                  'Encrypted AES Key: ${groupMessage.encryptedAesKeyForSender}');
              print('Group Receivers: ${groupMessage.groupReceivers}');

              // Create a proper Message object for decryption
              final messageForDecryption = Message(
                messageID: groupMessage.messageID,
                senderID: groupMessage.senderID,
                receiverID: 0,
                content: groupMessage.content,
                attachment: groupMessage.attachment ?? '',
                uploadedUrls:
                    _safeConvertUploadedUrls(groupMessage.uploadedUrls),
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

              final decryptedContent =
                  await EncryptServices.decryptMessageGroup(
                messageData: messageForDecryption,
                privateKeyRef: senderPrivateKey,
                currentUserId: currentUserId,
              );

              if (decryptedContent['text'] != null) {
                print(
                    'Successfully decrypted group message: ${decryptedContent['text']}');
                return groupMessage.copyWith(
                  content: decryptedContent['text'],
                );
              } else {
                print('Decryption returned null text');
                return groupMessage.copyWith(
                  content: '[Decryption Failed]',
                );
              }
            } catch (e, stackTrace) {
              log('Error decrypting group message ${groupMessage.messageID}: $e');
              log('Stack trace: $stackTrace');

              // Return the message with error indicator but keep original data
              return groupMessage.copyWith(
                content: '[Decryption Error: ${e.toString()}]',
              );
            }
          }),
        );

        // Sort messages chronologically (oldest first)
        decryptedMessages.sort((a, b) => a.sentAt.compareTo(b.sentAt));

        state = state.copyWith(
          groupMessages: decryptedMessages,
          grpMsgLoading: false,
          error: null,
        );

        print('Successfully loaded ${decryptedMessages.length} group messages');
      } else {
        throw Exception('Failed to process response data');
      }
    } catch (error, stackTrace) {
      log('Error loading group messages: $error');
      log('Stack trace: $stackTrace');

      state = state.copyWith(
        groupMessages: [],
        grpMsgLoading: false,
        error: 'Failed to load group messages: ${error.toString()}',
      );
    }
  }

  List<dynamic> _safeConvertUploadedUrls(dynamic uploadedUrls) {
    if (uploadedUrls == null) return [];
    if (uploadedUrls is List) return uploadedUrls;
    if (uploadedUrls is String) {
      try {
        final parsed = jsonDecode(uploadedUrls);
        if (parsed is List) return parsed;
        if (parsed is String) return [parsed];
      } catch (e) {
        return [uploadedUrls];
      }
    }
    return [];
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
        "CreatedBy": _currentUserId,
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
        state = state.copyWith(groups: updatedGroups, isCreatingGroup: false);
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

  void _markMessagesAsSeenInBackground(String chatId, int userId) {
    Future.microtask(() async {
      try {
        final currentUserId = state.currentUserId;
        if (currentUserId == null) return;

        // Get unread messages from this user
        final unreadMessages = state.messages.where((msg) {
          return msg.senderID == userId &&
              msg.receiverID == currentUserId &&
              !msg.isSeenByReceiver;
        }).toList();

        if (unreadMessages.isNotEmpty) {
          // Mark all messages from this sender as seen (same as React)
          await markAllMessagesFromSenderAsSeen(
            senderId: userId,
            receiverId: currentUserId,
          );

          log('✅ Marked ${unreadMessages.length} messages as seen from user $userId');
        }
      } catch (e) {
        log('❌ Error marking messages as seen: $e');
      }
    });
  }

  // MARK: - Message Sending/Receiving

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
    print("_handleIncomingMessage$data");
    try {
      log("📩 ========== RECEIVING MESSAGE ==========");
      log("Raw data type: ${data.runtimeType}");
      log("Raw data: $data");

      // Validate data
      if (data == null) {
        log('❌ Received null data, ignoring message');
        return;
      }

      final chatKeysState = ref.read(chatKeysProvider);
      final senderPrivateKey = await chatKeysState.senderKeys?.privateKey;
      final currentUserId = state.currentUserId;

      if (senderPrivateKey == null) {
        log('❌ Missing sender private key. Cannot decrypt message.');
        return;
      }

      if (currentUserId == null) {
        log('❌ Missing current user ID. Cannot decrypt message.');
        return;
      }

      // Convert data to Map
      Map<String, dynamic> messageMap;

      if (data is String) {
        log('📝 Data is String, parsing as JSON...');
        try {
          messageMap = Map<String, dynamic>.from(jsonDecode(data));
          log('✅ Successfully parsed JSON');
        } catch (e) {
          log('❌ Failed to parse message string as JSON: $e');
          return;
        }
      } else if (data is Map<String, dynamic>) {
        log('📝 Data is already Map<String, dynamic>');
        messageMap = data;
      } else if (data is Map) {
        log('📝 Data is Map, converting to Map<String, dynamic>');
        messageMap = Map<String, dynamic>.from(data);
      } else {
        log('❌ Unexpected message data type: ${data.runtimeType}');
        return;
      }

      log("📋 Message Map: $messageMap");

      // Check if this is a group message or individual message
      final isGroupChat =
          messageMap['isGroupChat'] ?? messageMap['isGroup'] ?? false;
      log("📋 Is Group Chat: $isGroupChat");

      if (isGroupChat) {
        log("👥 Handling as GROUP message");

        await _handleGroupMessageData(
            messageMap, senderPrivateKey, currentUserId);
      } else {
        log("👤 Handling as INDIVIDUAL message");
        await _handleIndividualMessageData(
            messageMap, senderPrivateKey, currentUserId);
      }

      log("✅ ========== MESSAGE PROCESSED SUCCESSFULLY ==========");
    } catch (e, stackTrace) {
      log('❌ ========== ERROR RECEIVING MESSAGE ==========');
      log('Error: $e');
      log('Stack trace: $stackTrace');
      log('Raw data: $data');
      log('============================================');
      state = state.copyWith(
        error: 'Failed to process incoming message: ${e.toString()}',
      );
    }
  }

  Future<void> _handleIndividualMessageData(Map<String, dynamic> messageMap,
      String senderPrivateKey, int currentUserId) async {
    try {
      Message message = Message.fromJson(messageMap);
      log("✅ Individual Message object created successfully");
      log("Message ID: ${message.messageID}");
      log("Sender ID: ${message.senderID}");
      log("Receiver ID: ${message.receiverID}");

      var decryptedContent;

      // Check if message is encrypted
      final isEncrypted = message.iv != null &&
          (message.encryptedAesKeyForSender != null ||
              message.encryptedAesKeyForReceiver != null);

      if (!isEncrypted) {
        log('🔓 Individual message is not encrypted, using original content');
        decryptedContent = {'text': message.content};
      } else {
        log('🔐 Individual message is encrypted, decrypting...');
        decryptedContent = await EncryptServices.decryptMessage(
          message,
          senderPrivateKey,
          currentUserId,
        );
        log('✅ Individual message decrypted');
      }

      // Ensure decryptedContent has the expected format
      if (decryptedContent == null ||
          (decryptedContent is Map && decryptedContent['text'] == null)) {
        log('⚠️ Individual message decryption failed or returned null content');
        decryptedContent = {'text': '[Decryption Failed]'};
      }

      log("📝 Individual message decrypted content: ${decryptedContent['text']}");

      // Update message with decrypted content
      final decryptedMessage = Message(
        messageID: message.messageID,
        senderID: message.senderID,
        receiverID: message.receiverID,
        content: decryptedContent['text'] ?? message.content,
        attachment: message.attachment,
        uploadedUrls: message.uploadedUrls,
        sentAt: message.sentAt,
        isDeleted: message.isDeleted,
        isPinned: message.isPinned,
        isSeenBySender: message.isSeenBySender,
        isSeenByReceiver: message.isSeenByReceiver,
        chatID: message.chatID,
        type: message.type,
        isGroup: false, // Explicitly set to false for individual messages
        iv: message.iv,
        encryptedAesKeyForSender: message.encryptedAesKeyForSender,
        encryptedAesKeyForReceiver: message.encryptedAesKeyForReceiver,
        groupReceivers: message.groupReceivers,
        isSending: false,
        error: null,
      );
      _updateMessageDeliveryStatus(message.messageID, isSeenBySender: true);

      // Add to individual messages state
      _addMessageToState(decryptedMessage, prepend: true);
    } catch (e, stackTrace) {
      log('Error processing individual message data: $e');
      log('Stack trace: $stackTrace');
      rethrow;
    }
  }

  void _addMessageToState(Message message, {bool prepend = true}) {
    if (message.chatID == null && !message.isGroup) {
      return;
    }

    final existingMessageIndex =
        state.messages.indexWhere((m) => m.messageID == message.messageID);

    if (existingMessageIndex != -1) {
      final updatedMessages = List<Message>.from(state.messages);
      updatedMessages[existingMessageIndex] = message;
      state = state.copyWith(messages: updatedMessages);
    } else {
      final updatedMessages = List<Message>.from(state.messages);
      if (prepend) {
        updatedMessages.insert(0, message);
      } else {
        updatedMessages.add(message);
      }
      updatedMessages.sort((a, b) => b.sentAt.compareTo(a.sentAt));
      state = state.copyWith(messages: updatedMessages);
    }
  }

  void _addGroupMessageToState(GroupMessage message) {
    final existingIndex =
        state.groupMessages.indexWhere((m) => m.messageID == message.messageID);

    if (existingIndex != -1) {
      final updatedMessages = List<GroupMessage>.from(state.groupMessages);
      updatedMessages[existingIndex] = message;
      updatedMessages.sort((a, b) => a.sentAt.compareTo(b.sentAt));
      state = state.copyWith(groupMessages: updatedMessages);
    } else {
      final updatedMessages = List<GroupMessage>.from(state.groupMessages);
      _insertMessageChronological(updatedMessages, message);
      state = state.copyWith(groupMessages: updatedMessages);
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
    print("senderPrivateKey$senderPrivateKey");
    try {
      // Convert to GroupMessage format
      GroupMessage groupMessage = _mapToGroupMessage(messageMap);
      log("✅ Group Message object created successfully");
      log("Group Message ID: ${groupMessage.messageID}");
      log("Group ID: ${groupMessage.groupID}");
      log("Sender ID: ${groupMessage.senderID}");

      var decryptedContent;

      // Check if message is encrypted
      final isEncrypted = groupMessage.iv != null &&
          (groupMessage.encryptedAesKeyForSender != null ||
              groupMessage.groupReceivers != null);

      if (!isEncrypted) {
        log('🔓 Group message is not encrypted, using original content');
        decryptedContent = {'text': groupMessage.content};
      } else {
        log('🔐 Group message is encrypted, decrypting...');

        // Create a Message object for decryption (since decryptMessageGroup expects Message type)
        final messageForDecryption = Message(
          messageID: groupMessage.messageID,
          senderID: groupMessage.senderID,
          receiverID: 0,
          content: groupMessage.content,
          attachment: groupMessage.attachment ?? '',
          uploadedUrls: _safeConvertUploadedUrls(groupMessage.uploadedUrls),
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
        log('✅ Group message decrypted');
      }

      // Ensure decryptedContent has the expected format
      if (decryptedContent == null ||
          (decryptedContent is Map && decryptedContent['text'] == null)) {
        log('⚠️ Group message decryption failed or returned null content');
        decryptedContent = {'text': '[Decryption Failed]'};
      }

      log("📝 Group message decrypted content: ${decryptedContent['text']}");

      // Update group message with decrypted content
      final decryptedGroupMessage = GroupMessage(
        messageID: groupMessage.messageID,
        chatID: groupMessage.chatID,
        senderID: groupMessage.senderID,
        receiverID: groupMessage.receiverID,
        attachment: groupMessage.attachment,
        uploadedUrls: groupMessage.uploadedUrls,
        content: decryptedContent['text'] ?? groupMessage.content,
        sentAt: groupMessage.sentAt,
        isDeleted: groupMessage.isDeleted,
        isPinned: groupMessage.isPinned,
        isSeenBySender: groupMessage.isSeenBySender,
        isSeenByReceiver: groupMessage.isSeenByReceiver,
        groupID: groupMessage.groupID,
        isSeenAll: groupMessage.isSeenAll,
        author: groupMessage.author,
        iv: groupMessage.iv,
        encryptedAesKeyForSender: groupMessage.encryptedAesKeyForSender,
        groupReceivers: groupMessage.groupReceivers,
      );

      // Add to group messages state
      _addGroupMessageToState(decryptedGroupMessage);
    } catch (e, stackTrace) {
      log('Error processing group message data: $e');
      log('Stack trace: $stackTrace');
      rethrow;
    }
  }

  void _handleMessageEdited(dynamic data) {
    try {
      // ... existing edit handling code ...
    } catch (e) {
      log('❌ Error handling message edit: $e');
    }
  }

  void _handleMessageDeleted(dynamic data) {
    try {
      // ... existing delete handling code ...
    } catch (e) {
      log('❌ Error handling message delete: $e');
    }
  }

  // MARK: - Active Users Polling (Based on React)

  void startActiveUsersPolling() {
    final userId = state.currentUserId;
    if (userId == null) return;

    // Stop existing timer
    stopActiveUsersPolling();

    // Start polling every 5 seconds (same as React's setInterval 5000ms)
    _activeUsersTimer = Timer.periodic(Duration(seconds: 5), (_) {
      _fetchActiveUsers(userId);
    });

    // Fetch immediately
    _fetchActiveUsers(userId);

    log('🔄 Started active users polling for user: $userId');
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
  }) async {
    print("author$author");
    try {
      final bool isGroupChat = groupId != null;
      final combinedContent = content;

      // Check if we have content to send
      if (combinedContent.trim().isEmpty && (uploadUrl.isEmpty)) {
        print('No content to send');
        return;
      }

      // Get encryption keys from global state
      final chatKeysState = ref.read(chatKeysProvider);
      final senderPublicKey = await chatKeysState.senderKeys?.publicKey;
      final senderPrivateKey = await chatKeysState.senderKeys?.privateKey;

      if (senderPublicKey == null || senderPrivateKey == null) {
        throw Exception('Missing sender keys');
      }

      Map<String, dynamic> messageData = {
        "author": author,
        if (!isGroupChat) "receiverID": receiverId,
        "groupID": isGroupChat ? groupId : '',
        "SenderID": currentUserId,
        "Content": combinedContent,
        "SentAt": DateTime.now().toIso8601String(),
        "IsDeleted": false,
        "IsPinned": false,
        "isGroupChat": isGroupChat,
        "uploadedUrls": uploadUrl,
        "error": "",
        if (!isGroupChat && chatId != null) "chatID": chatId,
      };

      print("Initial messageData: $messageData");

      // Handle encryption based on message type
      if (!isGroupChat) {
        var receiverKey =
            await chatKeysState.receiverKeys[receiverId.toString()]?.publicKey;
        print("receiverKey$receiverKey");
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

        final encrypted = await EncryptServices.encryptMessage(
          content: combinedContent,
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
        if (groupKeys.isEmpty) {
          print('Warning: No other group members found with keys');
        }

        print("XgroupKeys${groupKeys.first.userId}");

        final encrypted = await EncryptServices.encryptMessageGroup(
          content: combinedContent,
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

        print("encrypted.groupReceivers${encrypted.groupReceivers}");
      }

      log("Full Message Data: $messageData");
      // Emit with both event names for compatibility
      socket.emit('send_message', messageData);
      uploadUrl.clear();
    } catch (e) {}
  }

  Future<List<GroupPublicKey>> _getGroupPublicKeys(int groupId) async {
    print("groupId: $groupId");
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
        final memberIdInt =
            memberId is int ? memberId : int.tryParse(memberId.toString());
        if (memberIdInt == null) {
          print("⚠️ Invalid member ID: $memberId");
          continue;
        }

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
    state = state.copyWith(groupMessages: []);
  }

  void clearGroupMembers() {
    state = state.copyWith(groupMembers: []);
  }

  void clearGroupData() {
    state = state.copyWith(
      groupMessages: [],
      groupMembers: [],
      currentGroupId: null,
    );
  }

  Future<void> _fetchActiveUsers(int userId) async {
    try {
      log('Fetching active users...');

      final response = await ApiService().post(
        '/chat/users/active',
        {
          'userId': userId,
          'isActive': true,
        },
      );

      if (response.data == null) {
        throw Exception('No response data received');
      }

      // Handle encrypted response
      dynamic result = response.data;
      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData != null && iv != null) {
        result = ApiService().decryptData(encryptedData, iv);
      }

      // Parse active users and update contacts (similar to React)
      List<dynamic> usersData;
      if (result is List) {
        usersData = result;
      } else if (result is Map) {
        usersData = result['response'] ?? result['users'] ?? result['data'] ?? [];
      } else {
        usersData = [];
      }

      // Update contacts with active status
      final activeUserIds = usersData.map((id) => id.toString()).toList();
      print("activeUserIds$activeUserIds");
      final updatedChats = List<ChatUser>.from(state.chats);
      bool updated = false;

      for (int i = 0; i < updatedChats.length; i++) {
        final contact = updatedChats[i];
        final isActive = activeUserIds.contains(contact.userID.toString());

        if (contact.isActive != isActive) {
          updatedChats[i] = contact.copyWith(isActive: isActive);
          updated = true;
        }
      }

      if (updated) {
        state = state.copyWith(chats: updatedChats);
      }

      log('✅ Active users updated: ${usersData.length} users online');
    } catch (e) {
      log('❌ Error fetching active users: $e');
    }
  }

  void stopActiveUsersPolling() {
    _activeUsersTimer?.cancel();
    _activeUsersTimer = null;
    log('🛑 Stopped active users polling');
  }

  // MARK: - Helper Methods

  Future<void> loadSingleChatUsers() async {
    state = state.copyWith(chatListLoading: true, error: null);
    try {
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
        state =
            state.copyWith(chats: users, chatListLoading: false, error: null);

        // Start active users polling after loading chats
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

  Future<void> loadGroups() async {
    state = state.copyWith(grpListLoading: true, error: null);
    try {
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

      if (encryptedData == null || iv == null) {
        if (response.data.containsKey('groupList')) {
          final groupListRaw = response.data['groupList'] as List;
          final groups = await Future.wait(
              groupListRaw.map((g) => _processGroupData(g)).toList());
          state = state.copyWith(
            groups: groups,
            grpListLoading: false,
            error: null,
          );
          return;
        }
        throw Exception('Missing encrypted data or IV');
      }

      final decrypted =
          ApiService().decryptData(encryptedData as String, iv as String);

      if (decrypted is Map<String, dynamic>) {
        if (decrypted.containsKey('groupList')) {
          final groupListRaw = decrypted['groupList'] as List;
          final groups = await Future.wait(
              groupListRaw.map((g) => _processGroupData(g)).toList());
          state = state.copyWith(
            groups: groups,
            grpListLoading: false,
            error: null,
          );
        } else {
          throw Exception(
              'Unexpected group response format: Map without groupList');
        }
      } else if (decrypted is List) {
        final groups = await Future.wait(
            decrypted.map((g) => _processGroupData(g)).toList());
        state = state.copyWith(
          groups: groups,
          grpListLoading: false,
          error: null,
        );
      } else {
        throw Exception(
            'Unexpected group response format: ${decrypted.runtimeType}');
      }
    } catch (error) {
      log('Error loading groups: $error');
      state = state.copyWith(
        grpListLoading: false,
        error: 'Failed to load groups: ${error.toString()}',
      );
    }
  }

  Future<GroupChat> _processGroupData(Map<String, dynamic> groupData) async {
    // ... existing group data processing ...
    return GroupChat.fromJson(groupData);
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
        log('✅ Emitted join_room with chatId: $chatId');
      } catch (e) {
        log('❌ Socket join error: $e');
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

      return Message(
        messageID: message.messageID,
        senderID: message.senderID,
        receiverID: message.receiverID,
        content: decryptedContent['text'],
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
        'https://dev-ebv-backend-ffafgsdhg8chbvcy.southindia-01.azurewebsites.net/chat/users/upload',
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

          print("ImagesUrls${resultData['Data']}");

          Fluttertoast.showToast(
            msg: "Sent",
            toastLength: Toast.LENGTH_SHORT,
            gravity: ToastGravity.BOTTOM,
            backgroundColor: Colors.green,
            textColor: Colors.white,
            fontSize: 16.0,
          );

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
            content: newContent,
            isEdited: true,
            editedAt: DateTime.now(),
          );
        }
        return message;
      }).toList();

      state = state.copyWith(messages: updatedMessages);

      // Prepare payload
      final payload = {
        'Content': newContent,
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
        'MessageID': updatedMessage.messageID,
        'Content': updatedMessage.content,
        'receiverID': receiverId,
        'isGroupChat': isGroup,
        'editedAt': DateTime.now().toIso8601String(),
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
    required int receiverId,
    required bool isGroup,
  }) async {
    try {
      log('🗑️ Deleting message: $messageId');

      // Update locally immediately for instant feedback
      final updatedMessages = state.messages.map((message) {
        if (message.messageID == messageId) {
          return message.copyWith(
            isDeleted: true,
            deletedAt: DateTime.now(),
          );
        }
        return message;
      }).toList();

      state = state.copyWith(messages: updatedMessages);

      // Call API to delete on server
      final response = await ApiService().post(
        '/chat/messages/delete',
        {
          'messageId': messageId,
          'receiverId': receiverId,
          'isGroup': isGroup,
        },
      );

      print("deleteresponse$response");

      if (response.statusCode != 200) {
        throw Exception('Failed to delete message on server');
      }

      // Emit socket event for real-time update
      socket.emit('deleteMessage', {
        messageId,
      });

      log('✅ Message deleted successfully');
    } catch (e, stackTrace) {
      log('❌ Error deleting message: $e');
      log('Stack trace: $stackTrace');

      // Revert local changes on error
      final revertedMessages = state.messages.map((message) {
        if (message.messageID == messageId) {
          return message.copyWith(
            isDeleted: false,
            deletedAt: null,
            deleteForEveryone: false,
          );
        }
        return message;
      }).toList();

      state = state.copyWith(
        messages: revertedMessages,
        error: 'Failed to delete message: ${e.toString()}',
      );
      rethrow;
    }
  }

  void clearError() {
    state = state.copyWith(error: null);
  }

  void clearMessages() {
    state = state.copyWith(messages: []);
  }

  @override
  void dispose() {
    _activeUsersTimer?.cancel();
    _typingTimer?.cancel();
    stopActiveUsersPolling();
    socket.disconnect();
    super.dispose();
  }

// MARK: - Additional methods from your existing code
// (Keep all your existing methods like sendMessage, uploadImage, etc.)
}

final chatProvider = StateNotifierProvider<ChatNotifier, ChatState>((ref) {
  final socketService = ref.watch(socketServiceProvider);
  return ChatNotifier(ref, socketService);
});
