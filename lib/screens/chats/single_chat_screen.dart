import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:ebv/provider/socket_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:visibility_detector/visibility_detector.dart';
import '../../models/chat_model.dart';
import '../../provider/auth_provider.dart';
import '../../provider/chat_encrpt_provider.dart';
import '../../provider/chat_provider.dart';
import 'package:image_picker/image_picker.dart';
import '../../provider/voice_call_provider.dart';
import '../../services/api_service.dart';
import 'single_message_bubble.dart';

class ChatScreen extends ConsumerStatefulWidget {
  final String chatId;
  final String chatName;
  final ChatUser? chat;

  const ChatScreen({
    super.key,
    required this.chatId,
    required this.chatName,
    this.chat,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _messageFocusNode = FocusNode();
  final _selectedFiles = <PlatformFile>[];
  late var _attachmentUrls = [];
  Timer? _typingTimer;
  Timer? _debounceTimer;
  bool _isUploading = false;
  bool _isSending = false;
  bool _isLoadingMore = false;
  bool _disposed = false;
  Message? _replyingToMessage; // Track message being replied to

  @override
  void initState() {
    super.initState();
    _initializeChat();
  }

  Future<void> _initializeChat() async {
    if (_disposed) return;

    try {
      final authState = ref.read(authStateProvider);
      if (!authState.isTokenVerified) {
        ref.read(authStateProvider.notifier).initializeAuth(context);
        ref.read(voiceCallProvider.notifier).initialize();
      }

      try {
        final chatKeysNotifier = ref.read(chatKeysProvider.notifier);
        await Future.any([
          chatKeysNotifier.ensureInitialized(),
          Future.delayed(Duration(seconds: 3)),
        ]);

        // Get receiver keys if available
        if (widget.chat?.receiverID != null) {
          await chatKeysNotifier.getReceiverChatKeys(widget.chat!.receiverID!);
        }
      } catch (e) {
        print(e.toString());
      }

      // 3. Load messages
      if (widget.chat != null) {
        ref.read(chatProvider.notifier).setCurrentChatContext(
              chatId: widget.chatId,
              otherUserId: widget.chat!.userID,
            );

        await ref.read(chatProvider.notifier).loadMessages(
              widget.chatId,
              widget.chat!.userID,
            );
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed && _scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.minScrollExtent);
        }
      });
    } catch (e) {}
  }

  void _handleScroll() {
    if (_disposed || !_scrollController.hasClients) return;

    final position = _scrollController.position;

    // Load more when near top (reverse list)
    if (position.pixels >= position.maxScrollExtent - 50 && !_isLoadingMore) {
      _loadMoreMessages();
    }
  }

  Future<void> _loadMoreMessages() async {
    if (_disposed || _isLoadingMore) return;

    final chatState = ref.read(chatProvider);
    if (!chatState.hasMoreMessages || chatState.nextOffset == null) return;

    _isLoadingMore = true;
    try {
      await ref.read(chatProvider.notifier).loadOlderMessages(
            widget.chatId,
            widget.chat!.userID,
          );
    } catch (e) {
    } finally {
      if (!_disposed) _isLoadingMore = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _typingTimer?.cancel();
    _debounceTimer?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    _messageFocusNode.dispose();
    
    // Stop active users polling when leaving chat screen
    // Note: We need to do this before super.dispose() and check if mounted
    if (mounted) {
      try {
        // ref.read(chatProvider.notifier).stopActiveUsersPolling();
      } catch (e) {
        print('Error stopping active users polling: $e');
      }
    }
    
    // ref.read(chatProvider.notifier).clearCurrentChatContext();
    super.dispose();
  }

  void _stopTyping() {
    _typingTimer?.cancel();
    _typingTimer = null;
    final chatNotifier = ref.read(chatProvider.notifier);
    final chatState = ref.watch(chatProvider);

    // Call the public stopTyping function with required parameters
    chatNotifier.stopTyping(
      senderId: chatState.currentUserId!,
      senderName: chatState.currentUserName!,
      receiverId: widget.chat!.userID,
      groupId: 0,
      isGroupChat: false,
    );
  }

  void _startTyping() {
    log("Call_startTyping");
    final chatNotifier = ref.read(chatProvider.notifier);
    final chatState = ref.watch(chatProvider);

    if (widget.chat?.userID != null) {
      chatNotifier.startTyping(
        senderId: chatState.currentUserId!,
        senderName: chatState.currentUserName!,
        receiverId: widget.chat!.userID,
        groupId: null,
        isGroupChat: false,
      );
    }
  }

  void _sendMessage() async {
    // Prevent sending if already sending
    if (_isSending) {
      log('⚠️ Already sending, ignoring send request');
      return;
    }
    
    if (_selectedFiles.isNotEmpty) {
      setState(() {
        _isUploading = true;
      });
      try {
        log('📤 Uploading ${_selectedFiles.length} files...');
        _attachmentUrls = await ref.read(chatProvider.notifier).uploadImage(_selectedFiles);
        log('✅ Files uploaded: ${_attachmentUrls.length}');
      } catch (e) {
        log('❌ File upload failed: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to upload files: $e')),
          );
        }
      } finally {
        setState(() {
          _isUploading = false;
        });
      }
    }

    final chatState = ref.watch(chatProvider);
    final messageContent = _messageController.text.trim();

    if (messageContent.isNotEmpty || _attachmentUrls.isNotEmpty) {
      setState(() {
        _isSending = true;
      });
      
      try {
        // Check socket connection first
        final socketService = ref.read(socketServiceProvider);
        if (!socketService.isConnected) {
          log('⚠️ Socket not connected, attempting to connect...');
          socketService.connect();
          await Future.delayed(Duration(milliseconds: 1000));
          
          if (!socketService.isConnected) {
            throw Exception('Unable to connect to server. Please check your internet connection.');
          }
        }

        // 🎯 Prepare replyTo data if replying to a message
        Map<String, dynamic>? replyToData;
        if (_replyingToMessage != null) {
          replyToData = {
            'MessageID': _replyingToMessage!.messageID,
            'SenderID': _replyingToMessage!.senderID,
            'Content': _replyingToMessage!.content,
            'SentAt': _replyingToMessage!.sentAt.toIso8601String(),
            'file': _replyingToMessage!.uploadedUrls.isNotEmpty 
                ? jsonEncode(_replyingToMessage!.uploadedUrls) 
                : null,
          };
        }

        log('📤 Sending single chat message: chatId=${widget.chatId}, receiverId=${widget.chat?.userID}, content=$messageContent, files=${_attachmentUrls.length}');

        await ref.read(chatProvider.notifier).sendMessage(
              currentUserId: chatState.currentUserId!,
              type: MessageType.text,
              uploadUrl: _attachmentUrls.isNotEmpty ? _attachmentUrls : [],
              author: chatState.currentUserName ?? 'User',
              content: messageContent,
              receiverId: widget.chat?.userID,
              chatId: int.tryParse(widget.chatId) ?? 0,
              selectedFiles: _selectedFiles,
              replyTo: replyToData, // Pass replyTo data
            );

        log('✅ Single chat message sent successfully');

        // Clear after sending
        _selectedFiles.clear();
        _attachmentUrls.clear();
        _messageController.clear();
        setState(() {
          _replyingToMessage = null; // Clear reply state
        });
        _handleScroll();
      } catch (e) {
        if (mounted) {
          // ScaffoldMessenger.of(context).showSnackBar(
          //   SnackBar(
          //     content: Text('Failed to send message: ${e.toString().split('\n').first}'),
          //     backgroundColor: Colors.red,
          //     duration: Duration(seconds: 3),
          //     action: SnackBarAction(
          //       label: 'Retry',
          //       textColor: Colors.white,
          //       onPressed: () {
          //         // Restore message and retry
          //         _messageController.text = messageContent;
          //         _sendMessage();
          //       },
          //     ),
          //   ),
          // );
        }
      } finally {
        setState(() {
          _isSending = false;
        });
      }
    }
  }

  Widget _buildMessage(Message message) {
    final chatState = ref.read(chatProvider); // ⬅️ read, not watch
    final isMe = message.senderID == chatState.currentUserId;

    log("🔍 Building message ${message.messageID}: replyTo=${message.replyTo?.messageID}, content='${message.replyTo?.content}'");


    return KeyedSubtree(
      key: ValueKey(message.messageID), // ✅ STABLE KEY
      child: MessageBubble(
        message: message,              // ✅ pass message directly
        isMe: isMe,
        showAvatar: true,
        showTime: true,
        showReply: message.replyTo != null,
        repliedMessage: message.replyTo != null
            ?
        Message(
               replyTo: message.replyTo,
                messageID: message.replyTo!.messageID,
                senderID: message.replyTo!.senderID ?? 0,
                receiverID: message.receiverID,
                content: message.replyTo!.content ?? '',
                attachment: '',
                uploadedUrls: _parseFileUrls(message.replyTo!.file),
                sentAt: message.replyTo!.sentAt ?? DateTime.now(),
                isDeleted: false,
                isPinned: false,
                isSeenBySender: false,
                isSeenByReceiver: false,
                type: MessageType.text,
                isGroup: false,
              )
            : null,
        onLongPress: () => _showMessageOptions(message), // Allow reply for all messages
      ),
    );
  }

  // Helper method to safely parse file URLs
  List<String> _parseFileUrls(dynamic file) {
    if (file == null) return [];
    
    try {
      if (file is List) {
        return List<String>.from(file);
      } else if (file is String) {
        if (file.startsWith('[') && file.endsWith(']')) {
          // Parse JSON array string
          final parsed = jsonDecode(file);
          if (parsed is List) {
            return List<String>.from(parsed);
          }
        }
        return [file];
      }
    } catch (e) {
      log('Error parsing file URLs: $e');
    }
    
    return [];
  }


  void _showMessageOptions(Message message) {
    final chatState = ref.watch(chatProvider);
    final isMyMessage = message.senderID == chatState.currentUserId;

    print("_showMessageOptions${message.messageID}");

    showDialog(
      context: context,
      barrierColor: Colors.transparent,
      builder: (context) {
        return SimpleMessageOptionsPopup(
          message: message,
          isMyMessage: isMyMessage,
          onEdit: () {
            print("SimpleMessageOptionsPopup${message.messageID}");
            _editMessage(message);
          },
          onDelete: () {
            _deleteMessage(message);
          },
          onReply: () {
            setState(() {
              _replyingToMessage = message;
            });
            // Navigator.pop(context);
            _messageFocusNode.requestFocus();
          },
          messageContext: context,
        );
      },
    );
  }

  void _editMessage(Message message) {
    showDialog(
      context: context,
      builder: (context) => EditMessageDialog(
        initialContent: message.content,
        onSave: (newContent) async {
          Navigator.pop(context);
          await _saveEditedMessage(message, newContent);
        },
        onCancel: () => Navigator.pop(context),
      ),
    );
  }

  Future<void> _saveEditedMessage(Message message, String newContent) async {
    if (newContent == message.content) return;
    // Ensure we have a valid message ID before attempting edit
    final int? msgId = message.messageID;
    if (msgId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to edit: message ID is missing'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    try {
      final chatNotifier = ref.read(chatProvider.notifier);

      await chatNotifier.editMessage(
        messageId: msgId,
        newContent: newContent.trim(),
        receiverId: widget.chat?.userID ?? 0,
        isGroup: false,
      );

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Message edited successfully'),
          backgroundColor: Colors.black,
        ),
      );
    } catch (e) {
      print('errorcatch $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to edit message: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _deleteMessage(Message message) async {
    try {
      final chatNotifier = ref.read(chatProvider.notifier);

      await chatNotifier.deleteMessage(
        messageId: message.messageID!,
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Message deleted for you',
          ),
          backgroundColor: Colors.black,
        ),
      );
      // Update contact list if needed
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to delete message: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  String _getFileExtension(String fileName) {
    final parts = fileName.split('.');
    return parts.length > 1 ? parts.last.toLowerCase() : 'file';
  }

  bool _isImageFile(String fileName) {
    final imageExtensions = ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp'];
    final ext = _getFileExtension(fileName);
    return imageExtensions.contains(ext);
  }

  Color _getFileColor(String extension) {
    switch (extension) {
      case 'pdf':
        return Colors.red.shade500;
      case 'doc':
      case 'docx':
        return Colors.blue.shade500;
      case 'xls':
      case 'xlsx':
        return Colors.green.shade500;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'gif':
        return Colors.purple.shade500;
      case 'zip':
      case 'rar':
        return Colors.orange.shade500;
      default:
        return Colors.grey.shade600;
    }
  }

  IconData _getFileIcon(String extension) {
    switch (extension) {
      case 'pdf':
        return Icons.picture_as_pdf;
      case 'doc':
      case 'docx':
        return Icons.description;
      case 'xls':
      case 'xlsx':
        return Icons.table_chart;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'gif':
        return Icons.image;
      case 'zip':
      case 'rar':
        return Icons.folder_zip;
      default:
        return Icons.insert_drive_file;
    }
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1048576).toStringAsFixed(1)} MB';
  }

  Widget _buildSelectedFilesPreview() {
    if (_selectedFiles.isEmpty) return const SizedBox();

    return Container(
      padding: const EdgeInsets.all(8),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Compact file list
          ...List.generate(_selectedFiles.length, (index) {
            final file = _selectedFiles[index];
            final fileExtension = _getFileExtension(file.name);
            final isImage = _isImageFile(file.name);
            final fileSize = _formatFileSize(file.size);

            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  // File icon (small)
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: _getFileColor(fileExtension),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      isImage ? Icons.image : _getFileIcon(fileExtension),
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 8),
                  
                  // File info
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          file.name,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              fileSize,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey.shade600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Status indicator
                            if (_isUploading)
                              Row(
                                children: [
                                  SizedBox(
                                    width: 10,
                                    height: 10,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.5,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        Colors.blue.shade600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Uploading...',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.blue.shade600,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              )
                            else if (_isSending)
                              Row(
                                children: [
                                  SizedBox(
                                    width: 10,
                                    height: 10,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.5,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        Colors.green.shade600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Sending...',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.green.shade600,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  
                  // Remove button (only if not uploading/sending)
                  if (!_isUploading && !_isSending)
                    IconButton(
                      icon: Icon(
                        Icons.close,
                        size: 18,
                        color: Colors.grey.shade600,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      onPressed: () {
                        setState(() {
                          _selectedFiles.removeAt(index);
                        });
                      },
                    ),
                ],
              ),
            );
          }),
          
          // Clear all button (only if not uploading/sending)
          if (_selectedFiles.length > 1 && !_isUploading && !_isSending)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TextButton.icon(
                onPressed: () {
                  setState(() {
                    _selectedFiles.clear();
                    _attachmentUrls.clear();
                  });
                },
                icon: Icon(
                  Icons.delete_outline,
                  size: 14,
                  color: Colors.red.shade600,
                ),
                label: Text(
                  'Clear all',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.red.shade600,
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<bool> _checkAndRequestPermission() async {
    try {
      var status = await Permission.storage.status;
      if (status.isGranted) return true;

      if (status.isDenied || status.isRestricted) {
        status = await Permission.storage.request();
        status = await Permission.photos.request();
        return status.isGranted;
      }

      return false;
    } catch (e) {
      print('Permission error: $e');
      return false;
    }
  }

  Future<void> pickDocuments() async {
    final permissionStatus = await _checkAndRequestPermission();
    if (!permissionStatus) {
      print('Document picker: Permission denied');
      return;
    }

    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'pdf',
          'doc',
          'docx',
          'xls',
          'xlsx',
          'txt',
          'jpg',
          'png',
          'jpeg'
        ],
        allowMultiple: true,
      );

      if (result != null && result.files.isNotEmpty) {
        print('Document picker: Selected ${result.files.length} files');
        setState(() {
          _selectedFiles.addAll(result.files);
        });
      } else {
        print('Document picker: No files selected');
      }
    } catch (e) {
      print("Failed to pick documents: $e");
    }
  }

  Future<void> openCamera(BuildContext context) async {
    try {
      final permissionStatus = await Permission.camera.request();
      if (!permissionStatus.isGranted) {
        print('Camera permission denied');
        return;
      }

      final ImagePicker picker = ImagePicker();
      final XFile? image = await picker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 90,
      );

      if (image != null) {
        final platformFile = await _convertXFileToPlatformFile(image);
        setState(() {
          _selectedFiles.add(platformFile);
        });
      }
    } catch (e) {
      print("Failed to capture image: $e");
    }
  }

  Future<PlatformFile> _convertXFileToPlatformFile(XFile xFile) async {
    final file = File(xFile.path);
    final bytes = await file.readAsBytes();

    return PlatformFile(
      name: xFile.name,
      size: await file.length(),
      bytes: bytes,
      path: xFile.path,
    );
  }

  void _showMediaOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) {
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 10,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'Share Media',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade800,
                    ),
                  ),
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6a11cb).withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child:
                        const Icon(Iconsax.document, color: Color(0xFF6a11cb)),
                  ),
                  title: const Text('Document'),
                  subtitle: Text(
                    'Share files and documents',
                    style: TextStyle(color: Colors.grey.shade500),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    pickDocuments();
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6a11cb).withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Iconsax.camera, color: Color(0xFF6a11cb)),
                  ),
                  title: const Text('Camera'),
                  subtitle: Text(
                    'Take a photo',
                    style: TextStyle(color: Colors.grey.shade500),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    openCamera(context);
                  },
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);
    final messages = chatState.messages;

    return WillPopScope(
      onWillPop: () async {
        // Stop active users polling when navigating back
        ref.read(chatProvider.notifier).stopActiveUsersPolling();
        ref.read(chatProvider.notifier).clearCurrentChatContext();
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
          elevation: 2,
          backgroundColor: Colors.white,
          leading: IconButton(
            icon: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 18,
                color: Colors.black87,
              ),
            ),
            onPressed: () {
              Navigator.pop(context);
              ref.read(chatProvider.notifier).clearCurrentChatContext();
            },
          ),
          actions: [
            LayoutBuilder(
              builder: (context, constraints) {
                final double availableWidth = constraints.maxWidth;
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // if (availableWidth > 350)
                      // Voice call button
                      IconButton(
                        onPressed: () async {
                          print('🔘 ========== VOICE CALL BUTTON CLICKED ==========');
                          
                          try {
                            log("callVoice");
                            final chatState = ref.read(chatProvider);
                            final voiceCallNotifier = ref.read(voiceCallProvider.notifier);
                            final voiceCallState = ref.read(voiceCallProvider);
                            
                            print('🔘 Chat userID: ${widget.chat?.userID}');
                            print('🔘 Chat userName: ${widget.chat?.firstName ?? widget.chat?.username}');
                            print('🔘 Current userID: ${chatState.currentUserId}');
                            print('🔘 Current userName: ${chatState.currentUserName}');
                            print('🔘 Voice call status: ${voiceCallState.status}');
                            
                            final currentUser = {
                              'UserId': chatState.currentUserId,
                              'UserName': chatState.currentUserName,
                            };

                            log("widget.chat?.userID ${widget.chat?.userID}");
                            
                            if (widget.chat?.userID != null && currentUser['UserId'] != null) {
                              log('🎤 Starting voice call to ${widget.chat?.firstName ?? widget.chat?.username}');

                             await ref.read(voiceCallProvider.notifier).initialize();

                              await voiceCallNotifier.startCall(
                                targetUserId: widget.chat!.userID,
                                targetUserName: widget.chat?.firstName ??
                                    widget.chat?.username ??
                                    'User',
                                currentUser: currentUser,
                              );
                              
                              print('🔘 startCall completed');
                            } else {
                              log('❌ Missing user data for voice call');
                              print('❌ chat userID is null: ${widget.chat?.userID == null}');
                              print('❌ current userID is null: ${currentUser['UserId'] == null}');
                            }
                          } catch (e, stackTrace) {
                            print('❌ ERROR IN VOICE CALL BUTTON: $e');
                            print('❌ STACK TRACE: $stackTrace');
                          }
                          
                          print('🔘 ========== BUTTON HANDLER COMPLETE ==========');
                        },
                        icon: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.green.shade100,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.wifi_calling_3,
                            size: 20,
                            color: Colors.green,
                          ),
                        ),
                      ),

                    IconButton(
                      icon: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Iconsax.video,
                          size: 20,
                          color: Colors.indigo,
                        ),
                      ),
                      onPressed: () {
                        // ref.read(voiceCallProvider.notifier).testIncomingCall();
                      },
                    ),
                  ],
                );
              },
            ),
          ],
          title: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.5,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Avatar
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF6a11cb), Color(0xFF2575fc)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: Colors.transparent,
                    backgroundImage: widget.chat!.profilePicture != null &&
                            widget.chat!.profilePicture!.isNotEmpty &&
                            widget.chat!.profilePicture != 'null' &&
                            (widget.chat!.profilePicture!
                                    .startsWith('http://') ||
                                widget.chat!.profilePicture!
                                    .startsWith('https://'))
                        ? NetworkImage(widget.chat!.profilePicture!)
                        : AssetImage('assets/images/profile.png')
                            as ImageProvider,
                  ),
                ),
                const SizedBox(width: 12),
                // User info column
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Username
                      Text(
                        widget.chatName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.black,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      // Online status
                      Consumer(
                        builder: (context, ref, child) {
                          final chatState = ref.watch(chatProvider);
                          final currentChatUser = chatState.chats.firstWhere(
                            (chat) => chat.userID == widget.chat?.userID,
                            orElse: () => widget.chat!,
                          );

                          return Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: currentChatUser.isActive
                                      ? Colors.green.shade500
                                      : Colors.orange.shade500,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                currentChatUser.isActive ? 'Online' : 'Away',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: currentChatUser.isActive
                                      ? Colors.green.shade600
                                      : Colors.orange.shade600,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.grey.shade50,
                      Colors.grey.shade100,
                    ],
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                        maxHeight: constraints.maxHeight,
                      ),
                      child: Stack(
                        children: [
                          Column(
                            children: [
                              // Messages list
                              Expanded(
                                child: chatState.chatMsgLoading &&
                                        chatState.messages.isEmpty
                                    ? Center(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              'Loading messages',
                                              style: TextStyle(
                                                fontSize: 16,
                                                color: Colors.grey.shade600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    : messages.isEmpty && !chatState.chatMsgLoading
                                        ? Center(
                                            child: SingleChildScrollView(
                                              child: Padding(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal:
                                                      constraints.maxWidth > 600
                                                          ? 80
                                                          : 20,
                                                ),
                                                child: Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    Container(
                                                      width:
                                                          constraints.maxWidth >
                                                                  600
                                                              ? 180
                                                              : 120,
                                                      height:
                                                          constraints.maxWidth >
                                                                  600
                                                              ? 180
                                                              : 120,
                                                      decoration: BoxDecoration(
                                                        color: Colors
                                                            .grey.shade100,
                                                        shape: BoxShape.circle,
                                                      ),
                                                      child: Icon(
                                                        Iconsax.messages_3,
                                                        size: constraints
                                                                    .maxWidth >
                                                                600
                                                            ? 70
                                                            : 50,
                                                        color: Colors.grey,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 24),
                                                    Text(
                                                      'No messages yet',
                                                      style: TextStyle(
                                                        fontSize: constraints
                                                                    .maxWidth >
                                                                600
                                                            ? 22
                                                            : 18,
                                                        color: Colors.black,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                      textAlign:
                                                          TextAlign.center,
                                                    ),
                                                    const SizedBox(height: 12),
                                                    Text(
                                                      'start the conversation',
                                                      style: TextStyle(
                                                        fontSize: constraints
                                                                    .maxWidth >
                                                                600
                                                            ? 16
                                                            : 14,
                                                        color: Colors.grey,
                                                      ),
                                                      textAlign:
                                                          TextAlign.center,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          )
                                        : ListView.builder(
                                            controller: _scrollController,
                                            reverse: true,
                                            physics:
                                                const AlwaysScrollableScrollPhysics(),
                                            padding: EdgeInsets.only(
                                              top: _isLoadingMore ? 70 : 16,
                                              bottom: 16,
                                              left: constraints.maxWidth > 600
                                                  ? 24
                                                  : 16,
                                              right: constraints.maxWidth > 600
                                                  ? 24
                                                  : 16,
                                            ),
                                            // Add 1 to itemCount for typing indicator
                                            itemCount: messages.length +
                                                (_shouldShowTypingIndicator(
                                                        chatState)
                                                    ? 1
                                                    : 0),
                                            itemBuilder: (context, index) {
                                              // final msg = messages[index];
                                              // Show typing indicator as first item (bottom due to reverse)
                                              if (index == 0 &&
                                                  _shouldShowTypingIndicator(
                                                      chatState)) {
                                                return _buildTypingIndicator();
                                              }

                                              // Adjust index for messages when typing indicator is shown
                                              final adjustedIndex =
                                                  _shouldShowTypingIndicator(
                                                          chatState)
                                                      ? index - 1
                                                      : index;
                                              final messageIndex =
                                                  messages.length -
                                                      1 -
                                                      adjustedIndex;
                                              final message =
                                                  messages[messageIndex];
                                              final isSender =
                                                  message.senderID ==
                                                      chatState.currentUserId;

                                              return Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                  _buildMessageWithSeenDetector(
                                                    message: message,
                                                    isSender: isSender,
                                                    index: messageIndex,
                                                  ),
                                                ],
                                              );
                                            },
                                          ),
                              ),
                            ],
                          ),

                          // Loading indicator overlay at top
                          if (_isLoadingMore)
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              child: Container(
                                padding: EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.white.withOpacity(0.9),
                                      Colors.white.withOpacity(0.7),
                                      Colors.transparent,
                                    ],
                                    stops: const [0.0, 0.5, 1.0],
                                  ),
                                ),
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                      horizontal: 16,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.grey.shade50,
                                      borderRadius: BorderRadius.circular(20),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withOpacity(0.05),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              Colors.deepPurple,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Text(
                                          'Loading...',
                                          style: TextStyle(
                                            color: Colors.grey.shade700,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),

            _buildSelectedFilesPreview(),

            // Reply preview widget - Teams style
            if (_replyingToMessage != null)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  border: Border(
                    left: BorderSide(
                      color: Colors.deepPurple,
                      width: 3,
                    ),
                    top: BorderSide(color: Colors.grey.shade200),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Replying to ',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                              Text(
                                _replyingToMessage!.senderID == ref.read(chatProvider).currentUserId 
                                    ? 'yourself' 
                                    : widget.chatName,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.grey.shade800,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 4),
                          Text(
                            _replyingToMessage!.content.isNotEmpty 
                                ? _replyingToMessage!.content 
                                : _replyingToMessage!.uploadedUrls.isNotEmpty 
                                    ? '📎 Attachment' 
                                    : 'Message',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.black87,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            _replyingToMessage = null;
                          });
                        },
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: EdgeInsets.all(4),
                          child: Icon(
                            Icons.close,
                            size: 18,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Bottom input area with safe area for devices with bottom navigation
            Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).padding.bottom,
              ),
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    top: BorderSide(color: Colors.grey.shade200),
                  ),
                ),
                child: Stack(
                  children: [
                    Row(
                      children: [
                        // Attachment Button
                        GestureDetector(
                          onTap: (_isUploading || _isSending) ? null : _showMediaOptions,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.black,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Iconsax.add,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),

                        // Message Input
                        Expanded(
                          child: Container(
                            constraints: BoxConstraints(
                              minHeight: 48,
                              maxHeight: 120,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(25),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _messageController,
                                    focusNode: _messageFocusNode,
                                    maxLines: null,
                                    enabled: !_isUploading && !_isSending,
                                    onChanged: (value) {
                                      if (_messageController.text.isNotEmpty) {
                                        _startTyping();
                                      } else {
                                        _stopTyping();
                                      }
                                    },
                                    decoration: InputDecoration(
                                      hintText: _isSending
                                          ? 'Sending...'
                                          : _isUploading
                                          ? 'Uploading...'
                                          : 'Type a message...',
                                      border: InputBorder.none,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 48,
                          height: 48,
                          child: FloatingActionButton(
                            onPressed: _isSending ? null : _sendMessage,
                            backgroundColor: _isSending 
                                ? Colors.deepPurple.withOpacity(0.6)
                                : Colors.deepPurple,
                            elevation: 0,
                            child: const Icon(
                                    Iconsax.send_1,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageWithSeenDetector({
    required Message message,
    required bool isSender,
    required int index,
  }) {
    final chatNotifier = ref.read(chatProvider.notifier);
    final chatState = ref.watch(chatProvider);
    final currentUserId = chatState.currentUserId;
    final chatUser = widget.chat;

    final messageId = message.messageID;

    final shouldTriggerSeen = !isSender && // Not my message
        message.receiverID == currentUserId && // I am the receiver
        message.senderID == chatUser?.userID && // Message from current chat user
        !message.isSeenByReceiver && // Not already seen
        chatState.currentSingleChatUserId == message.senderID; // Currently viewing this chat

    return VisibilityDetector(
      key: ValueKey('message_visibility_$messageId'),
      onVisibilityChanged: (info) {
        if (!mounted || _disposed) return;
        
        // Only process if should trigger seen
        if (!shouldTriggerSeen) return;
        
        // Require 50% visibility (threshold: 0.5 in React)
        if (info.visibleFraction >= 0.5) {
          // Emit socket event to notify sender
          Future.microtask(() {
            if (!mounted || _disposed) return;
            try {
              chatNotifier.socket.emit('messageSeen', {
                'message': message,
                'SenderId': message.senderID,
                'ReceiverId': message.receiverID,
              });
              print('📤 Emitted messageSeen event for message ${message.messageID}');
              
              // Mark locally to prevent re-trigger (like React: messageContent.IsSeenByReceiver = true)
              chatNotifier.markMessageSeen(messageId!);
            } catch (e) {
              print('❌ Error emitting message seen event: $e');
            }
          });
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: _buildMessage(message),
      ),
    );
  }

  void _emitMessageSeenEvent(Message message, chatNotifier) {
    try {
      chatNotifier.socket.emit('messageSeen', {
        'message': message,
        'SenderId': message.senderID,
        'ReceiverId': message.receiverID,
      });
      print('📤 Emitted messageSeen event for message ${message.messageID}');
    } catch (e) {}
  }

  bool _shouldShowTypingIndicator(ChatState chatState) {
    return chatState.typingUserId == widget.chat?.userID &&
        chatState.typingStatus != null &&
        chatState.typingStatus.toString().isNotEmpty;
  }

  Widget _buildTypingIndicator() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Typing bubble
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.7,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.grey.shade50,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(20),
                topRight: Radius.circular(20),
                bottomRight: Radius.circular(20),
                bottomLeft: Radius.circular(4),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(width: 8),
                Text(
                  'Typing...',
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 14,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SimpleMessageOptionsPopup extends StatelessWidget {
  final Message message;
  final bool isMyMessage;
  final Function() onEdit;
  final Function() onDelete;
  final Function() onReply;
  final BuildContext messageContext;

  const SimpleMessageOptionsPopup({
    super.key,
    required this.message,
    required this.isMyMessage,
    required this.onEdit,
    required this.onDelete,
    required this.onReply,
    required this.messageContext,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Semi-transparent overlay
        Positioned.fill(
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              color: Colors.black.withOpacity(0.2),
            ),
          ),
        ),

        // Menu positioned at tap location
        Positioned.fill(
          child: Align(
            alignment: Alignment.center,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 20),
              constraints: const BoxConstraints(maxWidth: 300),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.2),
                    blurRadius: 20,
                    spreadRadius: 2,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Menu items
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        // Reply
                        _buildMenuItem(
                          icon: Icons.reply,
                          label: 'Reply',
                          onTap: onReply,
                          color: Colors.deepPurple,
                        ),

                        // Edit (only for my messages)
                        if (isMyMessage)
                          _buildMenuItem(
                            icon: Iconsax.edit_2,
                            label: 'Edit',
                            onTap: onEdit,
                            color: Colors.blue.shade600,
                          ),

                        // Delete
                        _buildMenuItem(
                          icon: Iconsax.trash,
                          label: 'Delete',
                          onTap: () => _showDeleteOptions(context),
                          color: Colors.red.shade600,
                        ),
                      ],
                    ),
                  ),

                  // Divider
                  Container(
                    height: 1,
                    color: Colors.grey.shade200,
                  ),

                  // Cancel button
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => Navigator.pop(context),
                      borderRadius: const BorderRadius.only(
                        bottomLeft: Radius.circular(16),
                        bottomRight: Radius.circular(16),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: Text(
                            'Cancel',
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.grey.shade700,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMenuItem({
    required IconData icon,
    required String label,
    required Function() onTap,
    required Color color,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          Navigator.pop(messageContext);
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            children: [
              Icon(
                icon,
                size: 22,
                color: color,
              ),
              const SizedBox(width: 16),
              Text(
                label,
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.grey.shade800,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showDeleteOptions(BuildContext context) {
    showDialog(
      context: context, // Use context directly, not messageContext
      builder: (context) => DeleteOptionsDialog(
        isMyMessage: isMyMessage,
        message: message,
        onDelete: () {
          // Navigator.pop(context); // Close the dialog first
          onDelete(); // Then call the original delete function
        },
      ),
    );
  }
}

class DeleteOptionsDialog extends StatelessWidget {
  final bool isMyMessage;
  final Message message;
  final Function() onDelete;

  const DeleteOptionsDialog({
    super.key,
    required this.isMyMessage,
    required this.message,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Iconsax.trash,
                      size: 30,
                      color: Colors.red,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Delete Message',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Are you sure you want to delete this message?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),

            // Options (Delete for me, Delete for everyone)
            Column(
              children: [
                // Delete for me
                ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Iconsax.user,
                      size: 20,
                      color: Colors.grey,
                    ),
                  ),
                  title: const Text('Delete for me'),
                  subtitle: const Text('Remove this message from your chat'),
                  onTap: () {
                    Navigator.pop(context);
                    // Pass false for deleteForEveryone
                    onDelete(); // You might need to pass a parameter here
                  },
                ),

                // Delete for everyone (only for my messages)
                if (isMyMessage)
                  ListTile(
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Iconsax.people,
                        size: 20,
                        color: Colors.red.shade600,
                      ),
                    ),
                    title: const Text('Delete for everyone'),
                    subtitle:
                        const Text('Remove this message for all chat members'),
                    onTap: () {
                      Navigator.pop(context);
                      // Pass true for deleteForEveryone
                      onDelete(); // You might need to pass a parameter here
                    },
                  ),
              ],
            ),

            // Buttons
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.grey.shade100,
                        foregroundColor: Colors.grey.shade800,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        onDelete(); // Call delete function
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: const Text('Delete'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EditMessageDialog extends StatefulWidget {
  final String initialContent;
  final Function(String) onSave;
  final Function() onCancel;

  const EditMessageDialog({
    super.key,
    required this.initialContent,
    required this.onSave,
    required this.onCancel,
  });

  @override
  _EditMessageDialogState createState() => _EditMessageDialogState();
}

class _EditMessageDialogState extends State<EditMessageDialog> {
  late TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialContent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      content: Container(
        constraints: const BoxConstraints(maxWidth: 500, minWidth: 300),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Edit Message',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade800,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                maxLines: 4,
                minLines: 1,
                decoration: const InputDecoration(
                  contentPadding: EdgeInsets.all(16),
                  border: InputBorder.none,
                  hintText: 'Edit your message...',
                ),
                onSubmitted: (value) {
                  if (value.trim().isNotEmpty) {
                    widget.onSave(value.trim());
                  }
                },
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Press Enter to save changes',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade500,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: widget.onCancel,
          child: Text(
            'Cancel',
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ),
        ElevatedButton(
          onPressed: _controller.text.trim().isEmpty
              ? null
              : () => widget.onSave(_controller.text.trim()),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.deepPurple,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text(
            'Save',
            style: TextStyle(color: Colors.white),
          ),
        ),
      ],
    );
  }
}
