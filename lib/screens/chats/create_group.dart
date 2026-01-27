import 'package:ebv/models/chat_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// import 'package:lottie/lottie.dart';

import '../../provider/chat_provider.dart'; // Add this dependency

class CreateGroup extends ConsumerStatefulWidget {
  final int currentUserId;
  final String? currentUserName;
  const CreateGroup(
      {required this.currentUserId, required this.currentUserName});

  @override
  ConsumerState<CreateGroup> createState() => _CreateGroupState();
}

class _CreateGroupState extends ConsumerState<CreateGroup> {
  final TextEditingController _groupNameController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _groupNameFocusNode = FocusNode();
  final List<String> _selectedMemberIds = [];
  final List<String> _selectedMemberNames = [];
  final ScrollController _scrollController = ScrollController();
  bool _isMounted = false;
  bool _showSearchBar = false;

  @override
  void initState() {
    super.initState();
    _isMounted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 300), () {
        if (_isMounted) {
          _groupNameFocusNode.requestFocus();
        }
      });
    });
  }

  @override
  void dispose() {
    _isMounted = false;
    _groupNameController.dispose();
    _searchController.dispose();
    _groupNameFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleMemberSelection(ChatUser user) {
    if (!_isMounted) return;
    setState(() {
      if (_selectedMemberIds.contains(user.userID.toString())) {
        _selectedMemberIds.remove(user.userID.toString());
        _selectedMemberNames.remove(user.username);
      } else {
        _selectedMemberIds.add(user.userID.toString());
        _selectedMemberNames.add(user.username);
        // Scroll to show the selected member in list
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _toggleSearchBar() {
    setState(() {
      _showSearchBar = !_showSearchBar;
      if (!_showSearchBar) {
        _searchController.clear();
        FocusScope.of(context).unfocus();
      }
    });
  }

  Future<void> _handleSubmit() async {
    if (!_isMounted) return;

    final navigator = Navigator.of(context);
    final String groupName = _groupNameController.text.trim();

    if (groupName.isEmpty) {
      _showErrorSnackBar('Please enter a group name');
      _groupNameFocusNode.requestFocus();
      return;
    }

    if (_selectedMemberIds.isEmpty) {
      _showErrorSnackBar('Select at least one member');
      return;
    }

    try {
      print('🎯 Creating group: $groupName with ${_selectedMemberIds.length} members');
      
      await ref.read(chatProvider.notifier).createGroup(
            groupName: groupName,
            memberIds: _selectedMemberNames,
          );

      print('✅ Group creation API call completed');

      if (_isMounted) {
        _showSuccessSnackBar('Group created successfully!');
        await Future.delayed(const Duration(milliseconds: 500));
        if (_isMounted) {
          // Return success result to trigger refresh
          print('🔙 Navigating back with success result');
          Navigator.pop(context, 'success');
        }
      }
    } catch (e) {
      print('❌ Group creation failed: $e');
      if (_isMounted) {
        _showErrorSnackBar('Failed to create group. Please try again.');
      }
    }
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: Colors.green.shade600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildSelectedMembersChips() {
    if (_selectedMemberIds.isEmpty) {
      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: Colors.amber.shade700, size: 18),
            const SizedBox(width: 8),
            Text(
              'No members selected yet',
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Selected Members',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: Colors.deepPurple.shade700,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _selectedMemberNames.map((name) {
              return Chip(
                label: Text(name),
                backgroundColor: Colors.deepPurple.shade50,
                deleteIconColor: Colors.deepPurple.shade600,
                onDeleted: () {
                  final index = _selectedMemberNames.indexOf(name);
                  if (index != -1) {
                    setState(() {
                      _selectedMemberNames.removeAt(index);
                      _selectedMemberIds.removeAt(index);
                    });
                  }
                },
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: Colors.deepPurple.shade200),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildUserList(List<ChatUser> filteredUsers, bool hasSearchQuery) {
    if (filteredUsers.isEmpty) {
      return Expanded(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Lottie.asset(
            //   'assets/animations/empty_search.json', // Add your Lottie file
            //   width: 200,
            //   height: 200,
            //   fit: BoxFit.contain,
            // ),
            const SizedBox(height: 20),
            Text(
              hasSearchQuery ? 'No matching contacts' : 'No contacts available',
              style: TextStyle(
                color: Colors.grey.shade700,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Text(
                hasSearchQuery
                    ? 'Try searching with a different name'
                    : 'Your contacts will appear here',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.grey.shade500,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Expanded(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.deepPurple.withOpacity(0.05),
              blurRadius: 20,
              spreadRadius: 1,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.all(12),
            physics: const BouncingScrollPhysics(),
            itemCount: filteredUsers.length,
            itemBuilder: (context, index) {
              final user = filteredUsers[index];
              final isSelected =
                  _selectedMemberIds.contains(user.userID.toString());

              return AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(
                  color: isSelected
                      ? Colors.deepPurple.shade50
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isSelected
                        ? Colors.deepPurple.shade200
                        : Colors.transparent,
                    width: 1.5,
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: Colors.deepPurple.withOpacity(0.1),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : [],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => _toggleMemberSelection(user),
                    borderRadius: BorderRadius.circular(16),
                    splashColor: Colors.deepPurple.withOpacity(0.2),
                    highlightColor: Colors.deepPurple.withOpacity(0.1),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      child: Row(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected
                                  ? Colors.deepPurple
                                  : Colors.deepPurple.shade100,
                              border: Border.all(
                                color: isSelected
                                    ? Colors.deepPurple
                                    : Colors.grey.shade300,
                                width: 2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.deepPurple
                                      .withOpacity(isSelected ? 0.3 : 0.1),
                                  blurRadius: isSelected ? 10 : 5,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Center(
                              child: Text(
                                user.username.isNotEmpty
                                    ? user.username[0].toUpperCase()
                                    : '?',
                                style: TextStyle(
                                  color: isSelected
                                      ? Colors.white
                                      : Colors.deepPurple,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user.username,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: isSelected
                                        ? Colors.deepPurple
                                        : Colors.black87,
                                    fontSize: 16,
                                    letterSpacing: -0.3,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  user.email,
                                  style: TextStyle(
                                    color: isSelected
                                        ? Colors.deepPurple.shade700
                                        : Colors.grey.shade600,
                                    fontSize: 13,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected
                                  ? Colors.deepPurple
                                  : Colors.transparent,
                              border: Border.all(
                                color: isSelected
                                    ? Colors.deepPurple
                                    : Colors.grey.shade400,
                                width: 2,
                              ),
                            ),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 300),
                              transitionBuilder: (child, animation) {
                                return ScaleTransition(
                                  scale: animation,
                                  child: child,
                                );
                              },
                              child: isSelected
                                  ? Icon(
                                      Icons.check_rounded,
                                      size: 18,
                                      color: Colors.white,
                                      key: const ValueKey('selected'),
                                    )
                                  : const SizedBox(
                                      key: ValueKey('not-selected')),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingState() {
    return Expanded(
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: 8,
        itemBuilder: (context, index) {
          return Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.grey.withOpacity(0.1),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.grey.shade200,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 16,
                        width: 120 + (index % 3) * 40,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 12,
                        width: 180,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.grey.shade200,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);
    final isCreatingGroup = chatState.isCreatingGroup;
    final userList = chatState.chats;
    final searchQuery = _searchController.text.trim().toLowerCase();
    final hasSearchQuery = searchQuery.isNotEmpty;
    final isMembersLoading = chatState.isLoading && userList.isEmpty;

    final List<ChatUser> filteredUsers = hasSearchQuery
        ? userList.where((user) {
            return user.username.toLowerCase().contains(searchQuery) ||
                user.email.toLowerCase().contains(searchQuery) ||
                user.firstName.toLowerCase().contains(searchQuery) ||
                user.lastName.toLowerCase().contains(searchQuery);
          }).toList()
        : userList;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 0,
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.black87),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'New Group',
          style: TextStyle(
            color: Colors.black87,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // 1. Group Name Input Area
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        height: 64,
                        width: 64,
                        decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.grey.shade300)),
                        child: const Icon(Icons.camera_alt_outlined,
                            color: Colors.grey),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: TextField(
                          controller: _groupNameController,
                          focusNode: _groupNameFocusNode,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            hintText: 'Group Subject',
                            hintStyle: TextStyle(color: Colors.grey.shade400),
                            border: const UnderlineInputBorder(
                              borderSide: BorderSide(color: Colors.grey),
                            ),
                            focusedBorder: const UnderlineInputBorder(
                              borderSide: BorderSide(
                                  color: Colors.deepPurple, width: 2),
                            ),
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.emoji_emotions_outlined,
                          color: Colors.grey),
                    ],
                  )
                ],
              ),
            ),

            Divider(height: 1, color: Colors.grey.shade200),


            // 3. Search Bar
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(10)),
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                      icon: Icon(Icons.search, color: Colors.grey),
                      hintText: 'Search friends',
                      border: InputBorder.none),
                ),
              ),
            ),

            // 4. Contact List
            if (isMembersLoading)
              _buildLoadingState()
            else
              Expanded(
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemCount: filteredUsers.length,
                  itemBuilder: (context, index) {
                    final user = filteredUsers[index];
                    final isSelected =
                        _selectedMemberIds.contains(user.userID.toString());

                    return ListTile(
                      onTap: () => _toggleMemberSelection(user),
                      leading: Stack(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: Colors.grey.shade200,
                            backgroundImage: user.profilePicture != null &&
                                    user.profilePicture!.isNotEmpty
                                ? NetworkImage(user
                                    .profilePicture!) // Ensure you handle network images safely
                                : null,
                            child: (user.profilePicture == null ||
                                    user.profilePicture!.isEmpty)
                                ? Icon(Icons.person,
                                    color: Colors.grey.shade400)
                                : null,
                          ),
                          if (isSelected)
                            Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                    decoration: const BoxDecoration(
                                        color: Colors.deepPurple,
                                        shape: BoxShape.circle),
                                    child: const Icon(Icons.check,
                                        size: 14, color: Colors.white)))
                        ],
                      ),
                      title: Text(
                        user.username,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 16),
                      ),
                      subtitle: Text(user.email,
                          style: TextStyle(color: Colors.grey.shade600)),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      floatingActionButton: _selectedMemberIds.isNotEmpty
          ? FloatingActionButton(
              onPressed: isCreatingGroup ? null : _handleSubmit,
              backgroundColor: Colors.green,
              child: isCreatingGroup
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Icon(Icons.check, color: Colors.white),
            )
          : null,
    );
  }
}
