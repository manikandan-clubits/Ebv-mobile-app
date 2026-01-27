import 'package:ebv/screens/chats/single_chat_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/chat_model.dart';
import '../../provider/chat_provider.dart';
import '../../services/datetime_services.dart';

class ChatListItem extends ConsumerWidget {
  final ChatUser chat;

  const ChatListItem({Key? key, required this.chat}) : super(key: key);

  @override
  Widget build(BuildContext context, WidgetRef ref) {

    final chatState = ref.watch(chatProvider);
    final currentUserId = chatState.currentUserId;

    // Find the current chat state - ALWAYS use the state version
    final currentChatIndex = chatState.chats.indexWhere((c) => c.userID == chat.userID);
    final currentChat = currentChatIndex != -1 
        ? chatState.chats[currentChatIndex]
        : chat;
    
    // 🎯 **SIMPLIFIED HIGHLIGHT LOGIC**:
    // Highlight ONLY if there are unread messages for the current user
    bool shouldHighlight = false;

    if (currentUserId != null && currentChat.lastMessage != null && currentChat.lastMessage!.isNotEmpty) {
      // Check unread count first
      final unreadCount = _getUnreadCount(currentChat);
      if (unreadCount > 0) {
        shouldHighlight = true;
      } else {
        // Fallback: Check seen status
        final isReceiver = currentChat.receiverID == currentUserId;
        if (isReceiver && !currentChat.isSeenByReceiver) {
          shouldHighlight = true;
        }
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color:  Colors.white,
        borderRadius: BorderRadius.circular(16),
        // border: shouldHighlight
        //     ? Border.all(color: Colors.blue.shade300, width: 1.5)
        //     : Border.all(color: Colors.grey.shade200, width: 1),
        boxShadow: [
          BoxShadow(
            color: shouldHighlight
                ? Colors.blue.withOpacity(0.15)
                : Colors.black.withOpacity(0.04),
            blurRadius: shouldHighlight ? 12 : 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            // Navigate to chat screen
            ref.read(chatProvider.notifier).markSingleChatAsRead(currentChat.userID);

            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => ChatScreen(
                  chatId: currentChat.chatID?.toString() ?? '0',
                  chatName: currentChat.firstName.isNotEmpty ? currentChat.firstName : 'Unknown',
                  chat: currentChat,
                  // onChatOpened: () {
                  //   // Mark as read when chat screen is opened
                  //   ref.read(chatProvider.notifier).markSingleChatAsRead(currentChat.userID);
                  // },
                ),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // Avatar with online status
                _buildAvatar(currentChat, shouldHighlight),
                const SizedBox(width: 16),

                // Chat info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              currentChat.firstName.isNotEmpty
                                  ? currentChat.firstName
                                  : 'User',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 16,
                                color: Colors.black
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            _formatLastMessageTime(currentChat.lastMessageTime),
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.black,
                              fontWeight
                                  : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _buildSubtitle(ref, shouldHighlight, currentChat),
                    ],
                  ),
                ),

                // 🎯 **Unread count badge**
                if (_getUnreadCount(currentChat) > 0)
                  Container(
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.red.shade600,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _getUnreadCount(currentChat).toString(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAvatar(ChatUser chat, bool shouldHighlight) {
    return Stack(
      children: [
        Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: shouldHighlight
                    ? Colors.blue.withOpacity(0.3)
                    : Colors.grey.withOpacity(0.2),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: CircleAvatar(
              radius: 28,
              backgroundColor: Colors.white,
              child: CircleAvatar(
                radius: 26,
                backgroundImage: chat.profilePicture.toString().isNotEmpty
                    ? NetworkImage(chat.profilePicture.toString())
                    : const AssetImage('assets/images/profile.png')
                as ImageProvider,
              ),
            ),
          ),
        ),
        // Online status
        Positioned(
          bottom: 2,
          right: 2,
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: chat.isActive ? Colors.green.shade500 : Colors.orange.shade400,
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white,
                width: 3,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSubtitle(WidgetRef ref, bool shouldHighlight, ChatUser currentChat) {
    final chatState = ref.watch(chatProvider);

    // Check typing status
    if (chatState.typingUserId == currentChat.userID && chatState.typingStatus != null &&
        chatState.typingStatus!.isNotEmpty) {
      return Text(
        'Typing...',
        style: TextStyle(
          color: Colors.grey.shade600,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          fontStyle: FontStyle.italic,
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: Text(
            _getMessagePreview(currentChat),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.grey.shade600,
              fontSize: 14,
              fontWeight: shouldHighlight ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ),
      ],
    );
  }

  String _getMessagePreview(ChatUser currentChat) {
    if (currentChat.decryptedLastMessage != null &&
        currentChat.decryptedLastMessage!.isNotEmpty) {
      return currentChat.decryptedLastMessage!;
    } else if (currentChat.lastMessage != null &&
        currentChat.lastMessage!.isNotEmpty) {
      return currentChat.lastMessage!;
    }
    return 'Start a conversation';
  }

  String _formatLastMessageTime(DateTime? time) {
    if (time == null) return '';
    return formatTimeWithAll(time.toLocal());
  }

  int _getUnreadCount(ChatUser chat) {
    if (chat.unreadMessageCount is int) {
      return chat.unreadMessageCount as int;
    }
    return 0;
  }
}