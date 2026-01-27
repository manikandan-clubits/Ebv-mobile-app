import 'dart:developer';
import 'package:ebv/screens/chats/single_chat_list.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:shimmer/shimmer.dart';
import '../../models/chat_model.dart';
import '../../provider/chat_provider.dart';
import '../../provider/voice_call_provider.dart';
import '../../services/storage_services.dart';

class SingleChat extends ConsumerStatefulWidget {
  const SingleChat({super.key});

  @override
  ConsumerState<SingleChat> createState() => _ChatSelectionScreenState();
}

class _ChatSelectionScreenState extends ConsumerState<SingleChat> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _isMounted = false;

  @override
  void initState() {
    super.initState();
    _isMounted = true;
    _initializeInSequence();
    ref.read(voiceCallProvider.notifier).initialize();

  }

  Future<void> _initializeInSequence() async {
    try {
      final token = await StorageServices.read('accessToken');
      if (token == null || token.toString().isEmpty) {
        log('No authentication token found');
        return;
      }

      await ref.read(chatProvider.notifier).initializeSocket();
      await ref.read(voiceCallProvider.notifier).initialize();
      await Future.delayed(const Duration(milliseconds: 300));
      await ref.read(chatProvider.notifier).loadSingleChatUsers();

      log('Initialization complete');
    } catch (e, stackTrace) {
      log('Initialization error: $e', stackTrace: stackTrace);

      if (_isMounted) {
        Future.delayed(const Duration(seconds: 2), () {
          if (_isMounted) {
            _initializeInSequence();
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _isMounted = false;
    _searchController.dispose();
    super.dispose();
  }

  List<ChatUser> _filterChats(List<ChatUser> chats) {
    List<ChatUser> filtered;

    if (_searchQuery.isEmpty) {
      filtered = chats;
    } else {
      filtered = chats.where((chat) {
        final searchTerm = _searchQuery.toLowerCase();
        return chat.firstName.toLowerCase().contains(searchTerm) ||
            chat.lastName.toLowerCase().contains(searchTerm) ||
            chat.username.toLowerCase().contains(searchTerm) ||
            chat.email.toLowerCase().contains(searchTerm);
      }).toList();
    }

    // Sort chats: those with messages first (by lastMessageTime), then those without messages (alphabetically)
    final chatsWithMessages = <ChatUser>[];
    final chatsWithoutMessages = <ChatUser>[];

    for (final chat in filtered) {
      final hasMessage = chat.lastMessage != null &&
          chat.lastMessage!.isNotEmpty &&
          chat.lastMessageTime != null;

      if (hasMessage) {
        chatsWithMessages.add(chat);
      } else {
        chatsWithoutMessages.add(chat);
      }
    }

    // Sort chats with messages by last message time (most recent first)
    chatsWithMessages.sort((a, b) => (b.lastMessageTime ?? DateTime(1970))
        .compareTo(a.lastMessageTime ?? DateTime(1970)));

    // Sort chats without messages alphabetically by name
    chatsWithoutMessages.sort((a, b) => a.firstName.compareTo(b.firstName));

    // Combine: chats with messages first, then chats without messages
    return [...chatsWithMessages, ...chatsWithoutMessages];
  }

  Widget _buildLoadingState() {
    return Shimmer.fromColors(
      baseColor: Colors.grey.shade200,
      highlightColor: Colors.white,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: 8,
        physics: const NeverScrollableScrollPhysics(),
        itemBuilder: (context, index) {
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 100,
                            height: 16,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const Spacer(),
                          Container(
                            width: 40,
                            height: 12,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        height: 14,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmptyState(bool isSearching) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              shape: BoxShape.circle,
            ),
            child: Icon(
              isSearching ? Iconsax.search_normal_1 : Iconsax.messages_3,
              size: 50,
              color: Colors.grey.shade400,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            isSearching ? 'No users found' : 'No conversations yet',
            style: TextStyle(
              fontSize: 18,
              color: Colors.grey.shade700,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              isSearching
                  ? 'Try searching with a different name or email address'
                  : 'Start a new conversation to begin your messaging journey',
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey.shade500,
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);
    final filteredChats = _filterChats(chatState.chats);

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      body: Column(
        children: [
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (value) {
                  setState(() {
                    _searchQuery = value.toLowerCase();
                  });
                },
                decoration: InputDecoration(
                  hintText: 'Search users...',
                  hintStyle: TextStyle(
                    color: Colors.grey.shade500,
                    fontSize: 16,
                  ),
                  border: InputBorder.none,
                  prefixIcon: Container(
                    padding: const EdgeInsets.all(16),
                    child: Icon(
                      Iconsax.search_normal,
                      color: Colors.grey.shade500,
                      size: 20,
                    ),
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Iconsax.close_circle,
                            color: Colors.grey.shade500,
                            size: 20,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {
                              _searchQuery = '';
                            });
                          },
                        )
                      : null,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 0,
                    vertical: 16,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: chatState.chatListLoading && chatState.chats.isEmpty
                ? _buildLoadingState()
                : filteredChats.isEmpty
                    ? _buildEmptyState(_searchQuery.isNotEmpty)
                    : RefreshIndicator(
                        onRefresh: _initializeInSequence,
                        backgroundColor: Colors.white,
                        color: Colors.deepPurple,
                        displacement: 40,
                        child: ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: filteredChats.length,
                          itemBuilder: (context, index) {
                            final chat = filteredChats[index];
                            return TweenAnimationBuilder<double>(
                              duration: Duration(
                                  milliseconds:
                                      400 + (index * 100).clamp(0, 600)),
                              tween: Tween(begin: 0.0, end: 1.0),
                              curve: Curves.easeOut,
                              builder: (context, value, child) {
                                return Opacity(
                                  opacity: value,
                                  child: Transform.translate(
                                    offset: Offset(0, 20 * (1 - value)),
                                    child: child,
                                  ),
                                );
                              },
                              child: ChatListItem(
                                key: ValueKey('chat_${chat.userID}_${chat.unreadMessageCount}_${chat.lastMessageTime?.millisecondsSinceEpoch ?? 0}'),
                                chat: chat,
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
