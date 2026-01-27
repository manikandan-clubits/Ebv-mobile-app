import 'dart:convert';
import 'dart:developer';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:iconsax/iconsax.dart';
import '../../models/group_model.dart';
import '../../provider/chat_provider.dart';
import '../../services/datetime_services.dart';
import 'create_group.dart';
import 'group_chat.dart';

class GroupListScreen extends ConsumerStatefulWidget {
  const GroupListScreen({Key? key}) : super(key: key);

  @override
  ConsumerState<GroupListScreen> createState() => _GroupListScreenState();
}

class _GroupListScreenState extends ConsumerState<GroupListScreen> {
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    ref.read(chatProvider.notifier).initializeSocket();
    Future.microtask(() {
      ref.read(chatProvider.notifier).loadGroups();
      ref.read(chatProvider.notifier).setGrpCurrentChatContext();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<GroupChat> _filterGroups(List<GroupChat> groups) {
    List<GroupChat> filtered;

    if (_searchQuery.isEmpty) {
      filtered = groups;
    } else {
      filtered = groups
          .where((group) => group.groupName
              .toLowerCase()
              .contains(_searchQuery.toLowerCase()))
          .toList();
    }

    // Enhanced 3-tier sorting system:
    // 1. Recently created groups (< 24 hours) - by creation date (newest first)
    // 2. Groups with messages - by last message time (newest first)
    // 3. Older groups without messages - by creation date (newest first)

    final now = DateTime.now();
    final recentlyCreatedGroups = <GroupChat>[];
    final groupsWithMessages = <GroupChat>[];
    final olderGroupsWithoutMessages = <GroupChat>[];

    for (final group in filtered) {
      final hasMessage = group.lastMessage != null &&
          group.lastMessage!.isNotEmpty &&
          group.lastMessageTime != null;

      final isRecentlyCreated = group.createdAt != null &&
          now.difference(group.createdAt!).inHours < 24;

      if (isRecentlyCreated && !hasMessage) {
        // Recently created groups without messages go to top
        recentlyCreatedGroups.add(group);
      } else if (hasMessage) {
        // Groups with messages
        groupsWithMessages.add(group);
      } else {
        // Older groups without messages
        olderGroupsWithoutMessages.add(group);
      }
    }

    // Sort recently created groups by creation date (newest first)
    recentlyCreatedGroups.sort((a, b) => (b.createdAt ?? DateTime(1970))
        .compareTo(a.createdAt ?? DateTime(1970)));

    // Sort groups with messages by last message time (newest first)
    groupsWithMessages.sort((a, b) => (b.lastMessageTime ?? DateTime(1970))
        .compareTo(a.lastMessageTime ?? DateTime(1970)));

    // Sort older groups without messages by creation date (newest first)
    olderGroupsWithoutMessages.sort((a, b) => (b.createdAt ?? DateTime(1970))
        .compareTo(a.createdAt ?? DateTime(1970)));

    // Combine in priority order: recently created first, then with messages, then older ones
    return [
      ...recentlyCreatedGroups,
      ...groupsWithMessages,
      ...olderGroupsWithoutMessages
    ];
  }

  void _onCreateGroupPressed(BuildContext context, userId, userName) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            CreateGroup(currentUserId: userId, currentUserName: userName),
      ),
    );

    // Don't reload groups here - the createGroup method already handles the state update
    // Reloading would override the optimistic insertion and cause sorting issues
    if (result != null) {
      // Group creation completed - relying on createGroup state update
    }
  }

  Widget _buildGroupTile(BuildContext context, GroupChat group) {
    final isNewlyCreated =
        DateTime.now().difference(group.createdAt).inMinutes < 2;

    return Container(
      key: ValueKey(
          'group_${group.groupID}_${group.unreadCount}_${group.lastMessageTime.millisecondsSinceEpoch}'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _navigateToGroupChat(context, group),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // Group Avatar
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF6a11cb), Color(0xFF2575fc)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: CircleAvatar(
                      radius: 44,
                      backgroundImage: AssetImage('assets/images/profile.png')
                          as ImageProvider,
                    ),
                  ),
                ),
                const SizedBox(width: 16),

                // Group Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    group.groupName,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.black,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(ref.watch(chatProvider).isGrpLiveScreen.toString()),
                      Text(
                        _getMessagePreview(group, isNewlyCreated),
                        style: TextStyle(
                          fontSize: isNewlyCreated ? 14 : 13,
                          color: Colors.grey.shade600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                    ],
                  ),
                ),

                // Group Icon
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatTimeWithAll(group.lastMessageTime.toLocal()),
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade500,
                      ),
                    ),
                    // 🎯 Unread count badge
                    // if (group.unreadCount > 0) ...[
                    //   const SizedBox(height: 4),
                    //   Container(
                    //     padding: const EdgeInsets.symmetric(
                    //       horizontal: 8,
                    //       vertical: 4,
                    //     ),
                    //     decoration: BoxDecoration(
                    //       color: Colors.red.shade600,
                    //       borderRadius: BorderRadius.circular(12),
                    //     ),
                    //     child: Text(
                    //       group.unreadCount.toString(),
                    //       style: const TextStyle(
                    //         color: Colors.white,
                    //         fontSize: 12,
                    //         fontWeight: FontWeight.bold,
                    //       ),
                    //     ),
                    //   ),
                    // ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _getMessagePreview(GroupChat group, [bool isNewlyCreated = false]) {
    log("group.lastMessage${group.lastMessage}");
    if (isNewlyCreated &&
        (group.lastMessage == null || group.lastMessage!.isEmpty)) {
      return '🎉 Tap to start chatting';
    }

    String messageContent = '';
    if (group.decryptedLastMessage != null &&
        group.decryptedLastMessage!.isNotEmpty) {
      messageContent = group.decryptedLastMessage!;
    } else if (group.lastMessage != null && group.lastMessage!.isNotEmpty) {
      messageContent = group.lastMessage!;
    } else {
      return 'Start a conversation';
    }

    try {
      // Try to parse as JSON to check for reply or rich content
      if (messageContent.trim().startsWith('{') &&
          messageContent.trim().endsWith('}')) {
        final decoded = jsonDecode(messageContent);
        if (decoded is Map) {
          // Check for reply
          if (decoded.containsKey('replyTo') && decoded['replyTo'] != null) {
            String replyText = decoded['text'] ?? '';
            if (replyText.isEmpty) replyText = 'Attachment';
            return '↩️ Replying: $replyText';
          }

          // Check for text content
          if (decoded.containsKey('text')) {
            return decoded['text']?.toString() ?? 'Message';
          }
        }
      }
    } catch (e) {
      // Not JSON or parse error, treat as plain text
    }

    return messageContent;
  }

  Future<void> _navigateToGroupChat(
      BuildContext context, GroupChat group) async {
    final chatNotifier = ref.read(chatProvider.notifier);

    print('🚀 Navigating to group ${group.groupID}');

    // Debug group state before marking as read
    try {
      chatNotifier.debugGroupState(group.groupID);
    } catch (e) {
      // Silently ignore debug errors
    }

    // Mark group as read before navigation
    chatNotifier.markGroupAsRead(group.groupID);

    // Debug group state after marking as read
    try {
      chatNotifier.debugGroupState(group.groupID);
    } catch (e) {
      // Silently ignore debug errors
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => GroupChatScreen(group: group),
      ),
    );

    if (!mounted) return;

    // Clean up group-specific data - use microtask to avoid build lifecycle issues
    Future.microtask(() {
      if (mounted) {
        try {
          chatNotifier.clearGroupMessages();
          chatNotifier.clearGroupMembers();
          chatNotifier.clearError();
        } catch (e) {
          print('Error clearing group data: $e');
        }
      }
    });

    // Don't reload groups as it will override the unhighlighted state
    // The groups list should already be up to date from real-time updates
    print('✅ Returned from group chat - keeping current groups state');
  }

  Widget _buildLoadingState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF075E54)),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Loading groups...',
            style: TextStyle(
              fontSize: 16,
              color: Colors.grey,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(bool isSearching) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isSearching ? Icons.search_off_rounded : Icons.group_off_rounded,
            size: 80,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 20),
          Text(
            isSearching ? 'No groups found' : 'No groups yet',
            style: const TextStyle(
              fontSize: 18,
              color: Colors.grey,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isSearching
                ? 'Try a different search term'
                : 'Create your first group to get started',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade500,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);
    final filteredGroups = _filterGroups(chatState.groups);

    return Scaffold(
      backgroundColor: Colors.white,
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          final chatState = ref.read(chatProvider);
          _onCreateGroupPressed(
              context, chatState.currentUserId, chatState.currentUserName);
        },
        backgroundColor: const Color(0xFF2575fc),
        foregroundColor: Colors.white,
        elevation: 4,
        child: const Icon(Icons.group_add_rounded, size: 28),
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),
          // Groups Count
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${filteredGroups.length} ${filteredGroups.length == 1 ? 'Group' : 'Groups'}',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey.shade600,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (_searchQuery.isNotEmpty)
                  Text(
                    'Search: "$_searchQuery"',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade500,
                    ),
                  ),
              ],
            ),
          ),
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
                  hintText: 'Search Group...',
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

          const SizedBox(height: 8),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                await ref.read(chatProvider.notifier).loadGroups();
              },
              backgroundColor: Colors.white,
              color: const Color(0xFF075E54),
              child: chatState.grpListLoading && chatState.groups.isEmpty
                  ? _buildLoadingState()
                  : filteredGroups.isEmpty
                      ? _buildEmptyState(_searchQuery.isNotEmpty)
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 80),
                          itemCount: filteredGroups.length,
                          itemBuilder: (context, index) {
                            final group = filteredGroups[index];
                            return _buildGroupTile(context, group);
                          },
                          key: ValueKey('group_list_${filteredGroups.length}'),
                        ),
            ),
          ),
        ],
      ),
    );
  }
}
