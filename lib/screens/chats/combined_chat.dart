import 'dart:developer';
import 'package:ebv/screens/chats/group_list.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:iconsax/iconsax.dart';
import '../../provider/chat_provider.dart';
import 'single_chat.dart';
import 'single_chat_list.dart';
import 'single_chat_screen.dart';
import 'group_chat.dart';
import '../../models/chat_model.dart';
import '../../models/group_model.dart';
import 'package:intl/intl.dart';
import '../../services/datetime_services.dart';

class CombinedChatScreen extends ConsumerStatefulWidget {
  const CombinedChatScreen({super.key});

  @override
  ConsumerState<CombinedChatScreen> createState() => _CombinedChatScreenState();
}

/* 🔥 FIX HERE */
class _CombinedChatScreenState extends ConsumerState<CombinedChatScreen>
    with TickerProviderStateMixin {
  late TabController _tabController;
  bool _isMounted = false;

  @override
  void initState() {
    super.initState();

    _tabController = TabController(length: 3, vsync: this);
    _isMounted = true;

    _tabController.addListener(_handleTabChange);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(chatProvider.notifier).initializeSocket();
      if (_isMounted) {
        // Check if navigating from notification first
        final args = ModalRoute.of(context)?.settings.arguments;
        // Check for both ChatId (capital C) and chatId (lowercase c)
        final isFromNotification = args != null && args is Map && 
            (args['ChatId'] != null || args['chatId'] != null);
        
        if (isFromNotification) {
          // If from notification, check if chats are already loaded
          final chatState = ref.read(chatProvider);
          if (chatState.chats.isEmpty) {
            // Chats not loaded yet, load them first
            log("🔔 Notification navigation: Loading chats first");
            _loadAllChats().then((_) {
              _checkNotificationNavigation();
            });
          } else {
            // Chats already loaded, use existing state
            log("🔔 Notification navigation: Using existing chat state");
            _checkNotificationNavigation();
          }
        } else {
          // Normal navigation - load chats
          _loadAllChats().then((_) {
            _checkNotificationNavigation();
          });
        }
      }
    });
  }

  void _checkNotificationNavigation() {
    try {
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args != null && args is Map) {
        // Check for both ChatId (capital C) and chatId (lowercase c)
        final chatId = args['ChatId']?.toString() ?? args['chatId']?.toString();

        if (chatId != null) {
          log("🔔 Notification navigation detected for ChatId: $chatId");

          final chatState = ref.read(chatProvider);
          final chatNotifier = ref.read(chatProvider.notifier);
          
          // Find the chat with this ID
          try {
            final targetChat = chatState.chats.firstWhere(
              (c) => c.chatID.toString() == chatId,
            );

            // 🎯 Mark chat as read before navigating
            chatNotifier.markSingleChatAsRead(targetChat.userID);
            
            // 🎯 Build chat name properly (avoid duplicates)
            String chatName;
            if (targetChat.firstName.isNotEmpty) {
              // If lastName exists and is different, append it
              if (targetChat.lastName.isNotEmpty && 
                  targetChat.lastName != targetChat.firstName) {
                chatName = "${targetChat.firstName} ${targetChat.lastName}";
              } else {
                // Just use firstName if lastName is empty or same
                chatName = targetChat.firstName;
              }
            } else if (targetChat.username.isNotEmpty) {
              chatName = targetChat.username;
            } else {
              chatName = 'User';
            }

            log("📱 Navigating to chat: $chatName (ChatID: $chatId)");

            // Navigate to chat screen
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ChatScreen(
                  chatId: chatId,
                  chatName: chatName,
                  chat: targetChat,
                ),
              ),
            );
          } catch (e) {
            log("❌ Could not find chat with ChatID: $chatId in loaded list");
            log("❌ Error details: $e");
            // Optional: Fetch specific chat if not in list
          }
        } else {
          log("⚠️ No ChatId found in notification arguments");
        }
      }
    } catch (e) {
      log("Error checking notification navigation: $e");
    }
  }

  void _handleTabChange() {
    if (!_tabController.indexIsChanging && _isMounted) {
      if (_tabController.index == 0) {
        _loadAllChats();
      } else if (_tabController.index == 1) {
        _loadChatsSafely();
      } else if (_tabController.index == 2) {
        _loadGroupsSafely();
      }
    }
  }

  Future<void> _loadAllChats() async {
    try {
      await Future.wait([
        ref.read(chatProvider.notifier).loadSingleChatUsers(),
        ref.read(chatProvider.notifier).loadGroups(),
      ]);
    } catch (e) {
      log('Error loading all chats: $e');
    }
  }

  Future<void> _loadChatsSafely() async {
    try {
      await ref.read(chatProvider.notifier).loadSingleChatUsers();
    } catch (e) {
      log('Error loading chats: $e');
    }
  }

  Future<void> _loadGroupsSafely() async {
    try {
      await ref.read(chatProvider.notifier).loadGroups();
    } catch (e) {
      log('Error loading groups: $e');
    }
  }

  @override
  void dispose() {
    _isMounted = false;
    _tabController.removeListener(_handleTabChange);
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: PreferredSize(
        preferredSize:
            const Size.fromHeight(kToolbarHeight + kTextTabBarHeight),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF6a11cb), Color(0xFF2575fc)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: const Text(
              'Chats',
              style: TextStyle(
                fontSize: 20,
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            iconTheme: const IconThemeData(color: Colors.white),
            bottom: TabBar(
              controller: _tabController,
              indicatorColor: Colors.white,
              indicatorWeight: 3,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              labelStyle: const TextStyle(fontWeight: FontWeight.w600),
              tabs: const [
                Tab(icon: Icon(Icons.chat), text: 'All'),
                Tab(icon: Icon(Icons.chat_bubble_outline), text: 'Chats'),
                Tab(icon: Icon(Icons.group_outlined), text: 'Groups'),
              ],
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          CombinedAllChatsTab(),
          SingleChat(),
          GroupListScreen(),
        ],
      ),
    );
  }
}

/* ========================= ALL TAB ========================= */

class CombinedAllChatsTab extends ConsumerStatefulWidget {
  const CombinedAllChatsTab({super.key});

  @override
  ConsumerState<CombinedAllChatsTab> createState() =>
      _CombinedAllChatsTabState();
}

class _CombinedAllChatsTabState extends ConsumerState<CombinedAllChatsTab> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);

    if (chatState.chatListLoading || chatState.grpListLoading) {
      return const Center(
        child: Text('Loading Chats...', style: TextStyle(fontSize: 18)),
      );
    }

    final combinedChats = _getCombinedChats(chatState.chats, chatState.groups);
    final filteredChats = _filterCombinedChats(combinedChats);

    return Column(
      children: [
        _buildSearchBar(),
        Expanded(
          child: _buildChatList(filteredChats),
        ),
      ],
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: TextField(
        controller: _searchController,
        onChanged: (v) => setState(() => _searchQuery = v.toLowerCase()),
        decoration: InputDecoration(
          hintText: 'Search conversations...',
          prefixIcon: const Icon(Iconsax.search_normal),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Iconsax.close_circle),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          filled: true,
          fillColor: Colors.grey.shade200,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget _buildChatList(List<CombinedChatItem> chats) {
    if (chats.isEmpty) {
      return const Center(child: Text('No conversations found'));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: chats.length,
      // Performance optimizations
      addAutomaticKeepAlives: true,
      addRepaintBoundaries: true,
      cacheExtent: 100, // Cache items slightly off-screen
      itemBuilder: (context, index) {
        final item = chats[index];
        return item.isGroup
            ? Container(
                key: ValueKey('group_${item.group!.groupID}_${item.group!.unreadCount}_${item.group!.lastMessageTime?.millisecondsSinceEpoch ?? 0}'),
                child: _buildGroupChatItem(context, item.group!),
              )
            : ChatListItem(
                key: ValueKey('chat_${item.chat!.userID}_${item.chat!.unreadMessageCount}_${item.chat!.lastMessageTime?.millisecondsSinceEpoch ?? 0}'),
                chat: item.chat!,
              );
      },
    );
  }

  List<CombinedChatItem> _filterCombinedChats(List<CombinedChatItem> chats) {
    if (_searchQuery.isEmpty) return chats;

    return chats.where((item) {
      final text = item.isGroup
          ? item.group!.groupName
          : '${item.chat!.firstName} ${item.chat!.lastName}';
      return text.toLowerCase().contains(_searchQuery);
    }).toList();
  }

  List<CombinedChatItem> _getCombinedChats(
      List<ChatUser> chats, List<GroupChat> groups) {
    final all = <CombinedChatItem>[];

    // Add single chats (removed debug logging for performance)
    for (final c in chats) {
      DateTime sortTime;
      
      // Prioritize lastMessageTime, fallback to createdAt
      if (c.lastMessageTime != null) {
        sortTime = c.lastMessageTime!;
      } else if (c.createdAt != null) {
        sortTime = c.createdAt!;
      } else {
        sortTime = DateTime(1970); // Very old date for chats with no time
      }

      all.add(CombinedChatItem(
        chat: c,
        isGroup: false,
        hasMessages: c.lastMessage != null && c.lastMessage!.isNotEmpty,
        lastMessageTime: sortTime,
      ));
    }

    // Add group chats (removed debug logging for performance)
    for (final g in groups) {
      DateTime sortTime;
      
      // Prioritize lastMessageTime, fallback to createdAt
      if (g.lastMessageTime != null) {
        sortTime = g.lastMessageTime!;
      } else if (g.createdAt != null) {
        sortTime = g.createdAt!;
      } else {
        sortTime = DateTime(1970); // Very old date for groups with no time
      }

      all.add(CombinedChatItem(
        group: g,
        isGroup: true,
        hasMessages: g.lastMessage != null && g.lastMessage!.isNotEmpty,
        lastMessageTime: sortTime,
      ));
    }

    // Sort by lastMessageTime in descending order (most recent first)
    all.sort((a, b) {
      // Compare times
      final timeComparison = b.lastMessageTime.compareTo(a.lastMessageTime);
      
      // If times are equal, prioritize items with messages
      if (timeComparison == 0) {
        if (a.hasMessages && !b.hasMessages) return -1;
        if (!a.hasMessages && b.hasMessages) return 1;
      }
      
      return timeComparison;
    });

    // Debug: Print sorted order
    print('📋 Sorted Combined Chats:');
    for (int i = 0; i < all.length && i < 10; i++) {
      final item = all[i];
      final name = item.isGroup ? item.group!.groupName : '${item.chat!.firstName} ${item.chat!.lastName}';
      final type = item.isGroup ? 'GROUP' : 'SINGLE';
      print('  ${i + 1}. [$type] $name - ${item.lastMessageTime}');
    }

    return all;
  }

  Widget _buildGroupChatItem(BuildContext context, GroupChat group) {
    return GestureDetector(
      onTap: () {
        // Mark group as read before navigation
        ref.read(chatProvider.notifier).markGroupAsRead(group.groupID);
        
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => GroupChatScreen(group: group),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          // border: shouldHighlight
          //     ? Border.all(color: Colors.blue.shade300, width: 1.5)
          //     : Border.all(color: Colors.grey.shade200, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const CircleAvatar(
                child: Icon(Icons.group),
                radius: 26,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.groupName,
                      style: TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.w500,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      group.decryptedLastMessage ?? 'Start a conversation',
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              // 🎯 Unread count badge
              // if (group.unreadCount > 0)
                // Container(
                //   margin: const EdgeInsets.only(left: 8),
                //   padding: const EdgeInsets.symmetric(
                //     horizontal: 8,
                //     vertical: 4,
                //   ),
                //   decoration: BoxDecoration(
                //     color: Colors.red.shade600,
                //     borderRadius: BorderRadius.circular(12),
                //   ),
                //   child: Text(
                //     group.unreadCount.toString(),
                //     style: const TextStyle(
                //       color: Colors.white,
                //       fontSize: 12,
                //       fontWeight: FontWeight.bold,
                //     ),
                //   ),
                // ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGroupChatItemOld(BuildContext context, GroupChat group) {
    return GestureDetector(
      onTap: () {
        // Mark group as read before navigation
        ref.read(chatProvider.notifier).markGroupAsRead(group.groupID);
        
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => GroupChatScreen(group: group),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ListTile(
            // horizontalTitleGap: 18.0,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: const CircleAvatar(
              child: Icon(Icons.group),
              radius: 26,
            ),
            title: Text(group.groupName,
                style: TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w500,
                )),
            subtitle: Text(group.decryptedLastMessage ?? 'Start a conversation'),
            onTap: () {
              // Mark group as read before navigation
              ref.read(chatProvider.notifier).markGroupAsRead(group.groupID);
              
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => GroupChatScreen(group: group),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/* ========================= MODEL ========================= */

class CombinedChatItem {
  final ChatUser? chat;
  final GroupChat? group;
  final DateTime lastMessageTime;
  final bool isGroup;
  final bool hasMessages;

  CombinedChatItem({
    this.chat,
    this.group,
    required this.lastMessageTime,
    required this.isGroup,
    required this.hasMessages,
  });
}
