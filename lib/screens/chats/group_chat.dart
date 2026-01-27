import 'dart:convert';
import 'dart:developer';
import 'package:ebv/models/chat_model.dart';
import 'package:ebv/models/group_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shimmer/shimmer.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import '../../provider/chat_encrpt_provider.dart';
import '../../provider/chat_provider.dart';
import '../../provider/socket_provider.dart';
import '../../services/datetime_services.dart';
import 'group_details.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:iconsax/iconsax.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'dart:io';

import 'package:path/path.dart' as path;

class GroupChatScreen extends ConsumerStatefulWidget {
  final GroupChat group;

  const GroupChatScreen({
    Key? key,
    required this.group,
  }) : super(key: key);

  @override
  ConsumerState<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends ConsumerState<GroupChatScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _selectedFiles = <PlatformFile>[];
  final _attachmentUrls = <String>[];
  bool _isUploading = false;
  bool _isDisposed = false;
  GroupMessage? _replyingToMessage; // 🎯 Track reply state

  @override
  void initState() {
    super.initState();
    _initializeChat();
  }

  Future<void> _initializeChat() async {
    if (_isDisposed) return;

    try {
      // Set current group ID for auto-marking messages as seen - use microtask to avoid build lifecycle issues
      Future.microtask(() {
        if (mounted) {
          try {
            final chatNotifier = ref.read(chatProvider.notifier);
            chatNotifier.setCurrentGroupId(widget.group.groupID);
            chatNotifier.setGrpCurrentChatContext();
            // ref.read(chatProvider.notifier).loadGroupMembers(widget.group.groupID);
          } catch (e) {
            print('Error setting group ID: $e');
          }
        }
      });

      // Initialize encryption (timeout after 3 seconds)
      await Future.any([
        ref.read(chatKeysProvider.notifier).ensureInitialized(),
        Future.delayed(Duration(seconds: 3)),
      ]);

      // Load chat data
      await Future.wait([
        ref.read(chatProvider.notifier).loadGroupMessages(widget.group.groupID),
        ref.read(chatProvider.notifier).loadGroupMembers(widget.group.groupID),
      ]);

      // Scroll to bottom
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_isDisposed && _scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    } catch (e) {
      log('Chat init error: $e');
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _messageController.dispose();
    _scrollController.dispose();

    // Stop active users polling when leaving group chat screen
    if (mounted) {
      try {
        ref.read(chatProvider.notifier).stopActiveUsersPolling();
      } catch (e) {
        print('Error stopping active users polling: $e');
      }
    }

    super.dispose();
  }

  void _sendMessage() async {
    final message = _messageController.text.trim();
    if (message.isEmpty && _selectedFiles.isEmpty) return;

    // Prevent multiple sends
    if (_isUploading) {
      log('⚠️ Already uploading, ignoring send request');
      return;
    }

    List<dynamic> uploadedUrls = [];

    try {
      // Set uploading state
      setState(() {
        _isUploading = true;
      });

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

      // Upload files if any
      if (_selectedFiles.isNotEmpty) {
        log('📤 Uploading ${_selectedFiles.length} files...');
        uploadedUrls =
            await ref.read(chatProvider.notifier).uploadImage(_selectedFiles);
        log('✅ Files uploaded: ${uploadedUrls.length}');
      }

      final chatState = ref.read(chatProvider);
      if (chatState.currentUserId == null) {
        throw Exception('User not authenticated');
      }

      // 🎯 Prepare replyTo data if replying
      Map<String, dynamic>? replyToData;
      if (_replyingToMessage != null) {
        replyToData = {
          "MessageID": _replyingToMessage!.messageID,
          "SenderID": _replyingToMessage!.senderID,
          "Content": _replyingToMessage!.content ?? '',
          "SentAt": _replyingToMessage!.sentAt.toIso8601String(),
          "file": jsonEncode(_replyingToMessage!.uploadedUrls ?? []),
        };
      }

      log('📤 Sending group message: groupId=${widget.group.groupID}, userId=${chatState.currentUserId}, content=$message, files=${uploadedUrls.length}');

      // Send message
      await ref.read(chatProvider.notifier).sendMessage(
            currentUserId: chatState.currentUserId!,
            type: _selectedFiles.isNotEmpty
                ? MessageType.image
                : MessageType.text,
            chatId: 0,
            author: chatState.currentUserName ?? 'User',
            uploadUrl: uploadedUrls,
            selectedFiles: _selectedFiles,
            groupId: widget.group.groupID,
            content: message,
            replyTo: replyToData, // 🎯 Pass reply data
          );

      log('✅ Group message sent successfully');

      // Clear inputs
      _selectedFiles.clear();
      _messageController.clear();
      setState(() {
        _replyingToMessage = null; // 🎯 Clear reply state
        _isUploading = false;
      });

      // Scroll to bottom
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (e) {
      log('❌ Error sending group message: $e');
      setState(() {
        _isUploading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to send: ${e.toString().split('\n').first}'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 3),
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: () {
                // Restore message and retry
                _messageController.text = message;
                _sendMessage();
              },
            ),
          ),
        );
      }
    }
  }

  void _showMessageOptions(GroupMessage message, bool isMe) {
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
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Icon(Icons.reply, color: Colors.deepPurple),
                  title: Text('Reply'),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() {
                      _replyingToMessage = message;
                    });
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildReplyIndicator(ReplyToMessage replyMsg, bool isMe) {
    final hasAttachment = replyMsg.file != null &&
        replyMsg.file!.isNotEmpty &&
        replyMsg.file != '[]';
    final replyContent = hasAttachment && replyMsg.content.toString().isEmpty
        ? '📎 Attachment'
        : replyMsg.content;

    return Container(
      margin: EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isMe ? Colors.white.withOpacity(0.15) : Colors.grey.shade300,
        borderRadius: BorderRadius.circular(8),
        border: Border(
          left: BorderSide(
            color: isMe
                ? Colors.white.withOpacity(0.8)
                : Colors.deepPurple.withOpacity(0.8),
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            replyMsg.senderID.toString() ==
                    ref.read(chatProvider).currentUserId.toString()
                ? 'You'
                : 'User',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isMe ? Colors.white.withOpacity(0.9) : Colors.deepPurple,
            ),
          ),
          SizedBox(height: 3),
          Row(
            children: [
              if (hasAttachment)
                Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(
                    Icons.attach_file,
                    size: 14,
                    color: isMe
                        ? Colors.white.withOpacity(0.7)
                        : Colors.grey.shade600,
                  ),
                ),
              Expanded(
                child: Text(
                  replyContent.toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: isMe
                        ? Colors.white.withOpacity(0.8)
                        : Colors.grey.shade700,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(GroupMessage message, bool isMe) {
    List<String>? getAttachments(GroupMessage msg) {
      try {
        // Handle uploadedUrls - it might be a String, List, or null
        if (msg.uploadedUrls != null) {
          if (msg.uploadedUrls is String) {
            // If it's a string, try to parse it as JSON
            final String urlString = msg.uploadedUrls as String;
            if (urlString.trim().isNotEmpty) {
              try {
                final parsed = jsonDecode(urlString);
                if (parsed is List) {
                  return List<String>.from(parsed.map((e) => e.toString()));
                } else if (parsed is String) {
                  return [parsed];
                }
              } catch (e) {
                // If JSON parsing fails, treat it as a single URL string
                return [urlString];
              }
            }
          } else if (msg.uploadedUrls is List) {
            // If it's already a list, convert to List<String>
            final List<dynamic> urlList = msg.uploadedUrls as List<dynamic>;
            if (urlList.isNotEmpty) {
              return urlList.map((e) => e.toString()).toList();
            }
          }
        }

        // Handle attachment field
        if (msg.attachment != null && msg.attachment!.isNotEmpty) {
          final attachment = msg.attachment!;
          try {
            final parsed = jsonDecode(attachment);
            if (parsed is List) {
              return List<String>.from(parsed.map((e) => e.toString()));
            } else if (parsed is String) {
              return [parsed];
            }
          } catch (e) {
            return [attachment];
          }
        }
      } catch (e) {
        print('Error parsing attachments: $e');
      }

      return null;
    }

    final attachments = getAttachments(message);
    final hasAttachments = attachments != null && attachments.isNotEmpty;
    final author = message.author ?? 'Unknown User';
    final content = message.content ?? '';
    final hasContent = content.isNotEmpty;
    final sentAt = message.sentAt;

    // 🎯 Parse reply data from content
    ReplyToMessage? replyToMessage = message.replyTo;
    String displayContent = content;

    // If replyTo is not already set in the model, try to parse it from content (backward compatibility)
    if (replyToMessage == null) {
      try {
        if (content.isNotEmpty) {
          final decoded = jsonDecode(content);
          if (decoded is Map && decoded.containsKey('text')) {
            displayContent = decoded['text'] ?? '';
            if (decoded.containsKey('replyTo') && decoded['replyTo'] != null) {
              replyToMessage = ReplyToMessage.fromJson(decoded['replyTo']);
            }
          }
        }
      } catch (e) {
        // Content is plain text, not JSON
        displayContent = content;
      }
    } else {
      // If we used message.replyTo, we still need to handle potential JSON content if the content wasn't cleaned
      try {
        if (content.isNotEmpty && content.trim().startsWith('{')) {
          final decoded = jsonDecode(content);
          if (decoded is Map && decoded.containsKey('text')) {
            displayContent = decoded['text'] ?? '';
          }
        }
      } catch (e) {
        // Content is plain text
      }
    }

    return GestureDetector(
      onLongPress: () => _showMessageOptions(message, isMe),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
        child: Row(
          mainAxisAlignment:
              isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Column(
                crossAxisAlignment:
                    isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  if (!isMe)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4, left: 12),
                      child: Text(
                        author,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isMe ? const Color(0xFF6a11cb) : Colors.white,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(20),
                        topRight: const Radius.circular(20),
                        bottomLeft: isMe
                            ? const Radius.circular(20)
                            : const Radius.circular(4),
                        bottomRight: isMe
                            ? const Radius.circular(4)
                            : const Radius.circular(20),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 🎯 Reply indicator
                        if (replyToMessage != null)
                          _buildReplyIndicator(replyToMessage, isMe),

                        if (hasContent)
                          Text(
                            displayContent,
                            style: TextStyle(
                              color: isMe ? Colors.white : Colors.black87,
                              fontSize: 16,
                              height: 1.4,
                            ),
                          ),
                        if (hasAttachments) ...[
                          if (hasContent) const SizedBox(height: 12),
                          Column(
                            children: attachments.map((url) {
                              if (isImageUrl(url)) {
                                return _buildImageAttachment(url);
                              } else {
                                return _buildFileAttachment(url);
                              }
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(top: 4, left: 12, right: 12),
                    child: Text(
                      formatTimeWithAll(sentAt.toLocal()),
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade500,
                        fontWeight: FontWeight.w500,
                      ),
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

  Widget _buildImageAttachment(String imageUrl) {
    return GestureDetector(
      onTap: () => _showImagePreview(imageUrl),
      child: Container(
        width: 200,
        height: 150,
        margin: EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              Image.network(
                imageUrl,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Container(
                    color: Colors.grey.shade200,
                    child: Center(
                      child: CircularProgressIndicator(
                        value: loadingProgress.expectedTotalBytes != null
                            ? loadingProgress.cumulativeBytesLoaded /
                                loadingProgress.expectedTotalBytes!
                            : null,
                      ),
                    ),
                  );
                },
                errorBuilder: (context, error, stackTrace) {
                  return Container(
                    color: Colors.grey.shade200,
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.error, color: Colors.grey),
                          SizedBox(height: 4),
                          Text(
                            'Failed to load',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              Positioned(
                bottom: 8,
                right: 8,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.photo, size: 12, color: Colors.white),
                      SizedBox(width: 4),
                      Text(
                        'Photo',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFileAttachment(String fileUrl) {
    final fileName = getFileName(fileUrl);
    final isPdf = isPdfUrl(fileUrl);

    return GestureDetector(
      onTap: () => viewFiles(fileUrl),
      child: Container(
        width: 200,
        margin: EdgeInsets.only(bottom: 8),
        padding: EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.grey.shade50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isPdf ? Colors.red.shade100 : Colors.blue.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                isPdf ? Icons.picture_as_pdf : Icons.insert_drive_file,
                color: isPdf ? Colors.red : Colors.blue,
                size: 24,
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: 2),
                  Text(
                    isPdf ? 'PDF Document' : 'File',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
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

  bool isImageUrl(String url) {
    final imageExtensions = ['.png', '.jpg', '.jpeg', '.gif', '.bmp', '.webp'];
    final lowerUrl = url.toLowerCase();
    return imageExtensions.any((ext) => lowerUrl.contains(ext));
  }

  // Check if URL is a PDF
  bool isPdfUrl(String url) {
    return url.toLowerCase().contains('.pdf');
  }

  String getFileName(String url) {
    try {
      final uri = Uri.parse(url);
      final pathSegments = uri.pathSegments;
      return pathSegments.isNotEmpty ? pathSegments.last : 'file';
    } catch (e) {
      return 'file';
    }
  }

  void viewFiles(String fileUrl) {
    if (isPdfUrl(fileUrl)) {
      _showPdfViewer(fileUrl);
    } else if (isImageUrl(fileUrl)) {
      _showImagePreview(fileUrl);
    } else {
      _showFileOptions(fileUrl);
    }
  }

  void _showPdfViewer(String pdfUrl) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: Text('Preview File'),
            backgroundColor: Colors.white,
          ),
          body: FutureBuilder<File>(
            // You'll need to implement file downloading logic here
            // For now, using network URL directly
            future: _downloadFile(pdfUrl),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.error, color: Colors.red, size: 48),
                      SizedBox(height: 16),
                      Text('Failed to load PDF'),
                      SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () => viewFiles(pdfUrl),
                        child: Text('Retry'),
                      ),
                    ],
                  ),
                );
              }
              if (snapshot.hasData) {
                return SfPdfViewer.file(
                  snapshot.data!,
                  onDocumentLoaded: (PdfDocumentLoadedDetails details) {
                    print('PDF loaded successfully');
                  },
                  onDocumentLoadFailed: (PdfDocumentLoadFailedDetails details) {
                    print('PDF load failed: ${details.error}');
                  },
                  canShowScrollHead: true,
                  canShowScrollStatus: true,
                  pageLayoutMode: PdfPageLayoutMode.single,
                  scrollDirection: PdfScrollDirection.horizontal,
                );
              }
              return Center(child: Text('Unable to load PDF'));
            },
          ),
        ),
      ),
    );
  }

  void _showImagePreview(String imageUrl) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            leading: IconButton(
              icon: Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: Center(
            child: InteractiveViewer(
              panEnabled: true,
              minScale: 0.5,
              maxScale: 3.0,
              child: Image.network(
                imageUrl,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) {
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.error, color: Colors.white, size: 48),
                      SizedBox(height: 16),
                      Text(
                        'Failed to load image',
                        style: TextStyle(color: Colors.white),
                      ),
                    ],
                  );
                },
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Center(
                    child: CircularProgressIndicator(
                      value: loadingProgress.expectedTotalBytes != null
                          ? loadingProgress.cumulativeBytesLoaded /
                              loadingProgress.expectedTotalBytes!
                          : null,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showFileOptions(String fileUrl) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('File Download'),
        content: Text('Would you like to download "${getFileName(fileUrl)}"?'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _downloadFile(fileUrl);
            },
            child: Text('Download'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<File> _downloadFile(String url) async {
    try {
      if (url.isEmpty) {
        throw Exception('URL is empty');
      }
      final client = http.Client();
      final response = await client.get(
        Uri.parse(url),
        headers: {
          'User-Agent': 'Your-App-Name/1.0',
        },
      ).timeout(const Duration(seconds: 30));

      // Check if request was successful
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}: Failed to download file');
      }

      // Check if response has content
      if (response.bodyBytes.isEmpty) {
        throw Exception('Downloaded file is empty');
      }

      // Get temporary directory for storing the file
      final Directory tempDir = await getTemporaryDirectory();

      // Generate filename from URL or use a timestamp
      String fileName = _getFileNameFromUrl(url);

      // Create file path
      final String filePath = path.join(tempDir.path, fileName);
      final File file = File(filePath);

      // Write bytes to file
      await file.writeAsBytes(response.bodyBytes);

      // Verify file was created and has content
      if (!await file.exists()) {
        throw Exception('Failed to create file');
      }

      final fileLength = await file.length();
      if (fileLength == 0) {
        throw Exception('Downloaded file is empty');
      }

      print('File downloaded successfully: $filePath (${fileLength} bytes)');

      return file;
    } on http.ClientException catch (e) {
      throw Exception('Network error: ${e.message}');
    } on SocketException catch (e) {
      throw Exception('Network connection failed: ${e.message}');
    } catch (e) {
      throw Exception('Download failed: $e');
    }
  }

  String _getFileNameFromUrl(String url) {
    try {
      final uri = Uri.parse(url);
      String fileName = path.basename(uri.path);

      // If no filename in URL, generate one with timestamp
      if (fileName.isEmpty || fileName == '/') {
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final extension = _getFileExtensionFromUrl(url);
        fileName = 'download_$timestamp$extension';
      }

      return fileName;
    } catch (e) {
      // Fallback filename
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      return 'download_$timestamp';
    }
  }

// Helper method to guess file extension from URL
  String _getFileExtensionFromUrl(String url) {
    final uri = Uri.parse(url);
    final path = uri.path.toLowerCase();

    if (path.endsWith('.jpg') || path.endsWith('.jpeg')) return '.jpg';
    if (path.endsWith('.png')) return '.png';
    if (path.endsWith('.gif')) return '.gif';
    if (path.endsWith('.pdf')) return '.pdf';
    if (path.endsWith('.doc') || path.endsWith('.docx')) return '.doc';
    if (path.endsWith('.xls') || path.endsWith('.xlsx')) return '.xls';
    if (path.endsWith('.zip')) return '.zip';
    if (path.endsWith('.mp4')) return '.mp4';
    if (path.endsWith('.mp3')) return '.mp3';
    if (path.endsWith('.txt')) return '.txt';

    return ''; // No extension
  }

  Future<bool> _checkAndRequestPermission() async {
    try {
      var status = await Permission.storage.status;

      if (status.isGranted) return true;

      status = await Permission.storage.request();

      if (status.isGranted) return true;

      if (status.isPermanentlyDenied) {
        _showSettingsDialog();
      }

      return false;
    } catch (e) {
      print('Permission error: $e');
      return false;
    }
  }

  void _showSettingsDialog() {
    showDialog(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Permission Required'),
        content: const Text(
            'Storage permission is required to select files. Please enable it in app settings.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  Future<void> pickDocuments() async {
    final permissionStatus = await _checkAndRequestPermission();
    if (!permissionStatus) {
      print('Document picker: Permission denied');
      return;
    }
    _selectedFiles.clear();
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
          'png'
        ],
        allowMultiple: true,
      );

      if (result != null && result.files.isNotEmpty) {
        print('Document picker: Selected ${result.files.length} files');
        setState(() {
          _selectedFiles.addAll(result.files);
          // _messageController.text = result.files.first.name;
        });

        for (final file in result.files) {
          setState(() {
            _selectedFiles.removeWhere((f) => f.path == file.path);
            _selectedFiles.add(file);
          });
        }
      } else {
        print('Document picker: No files selected');
      }
    } catch (e) {
      print("Failed to pick documents: $e");
    }
  }

  Future<void> openCamera(BuildContext context) async {
    _selectedFiles.clear();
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
        print("Processing captured image...");
        final platformFile = await _convertXFileToPlatformFile(image);
        setState(() {
          _selectedFiles.add(platformFile);
          // _messageController.text = image.name;
        });
        // setState(() {
        //   _messageController.text = platformFile.name;
        // });
      }
    } catch (e) {
      print("Failed to capture image");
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

  Widget _buildSelectedFilesPreview() {
    if (_selectedFiles.isEmpty) return const SizedBox();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        border: Border.all(color: Colors.grey.shade200, width: 1),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.deepPurple.shade100,
                      Colors.blue.shade100,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.attach_file_rounded,
                  size: 20,
                  color: Colors.deepPurple,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Attachments',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.grey.shade800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_selectedFiles.length} file${_selectedFiles.length > 1 ? 's' : ''} selected',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              if (_selectedFiles.isNotEmpty)
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _selectedFiles.clear();
                        _attachmentUrls.clear();
                      });
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                            color: Colors.grey.shade700,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Clear',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 120,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _selectedFiles.length,
              separatorBuilder: (context, index) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final file = _selectedFiles[index];
                return _buildFilePreview(file, index);
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: Colors.grey.shade500,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Max 3 files • 5MB each',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey.shade500,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
              if (_selectedFiles.length >= 3)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: Text(
                    'Limit reached',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.orange.shade800,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilePreview(PlatformFile file, int index) {
    final sizeInMB = (file.size / (1024 * 1024)).toStringAsFixed(2);
    final extension = file.extension?.toLowerCase() ?? 'unknown';

    return Stack(
      children: [
        Container(
          width: 140,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.grey.shade200),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Column(
            children: [
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: _getFileColor(extension).withOpacity(0.1),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(10),
                      topRight: Radius.circular(10),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _getFileIcon(extension),
                        size: 32,
                        color: _getFileColor(extension),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(10),
                    bottomRight: Radius.circular(10),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.name,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$sizeInMB MB',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Positioned(
          right: -4,
          top: -4,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                setState(() {
                  _selectedFiles.removeAt(index);
                });
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: Colors.grey.shade700,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

// Helper function to truncate file names
  String _truncateFileName(String fileName, int maxLength) {
    if (fileName.length <= maxLength) return fileName;
    final extension = fileName.split('.').last;
    final nameWithoutExtension =
        fileName.substring(0, fileName.lastIndexOf('.'));
    final truncatedName =
        nameWithoutExtension.substring(0, maxLength - extension.length - 1);
    return '$truncatedName….$extension';
  }

// Helper methods for file handling
  String _getFileExtension(String fileName) {
    final parts = fileName.split('.');
    return parts.length > 1 ? parts.last.toLowerCase() : 'file';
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

  Widget _buildEmptyState() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.chat_bubble_outline, size: 64, color: Colors.grey),
          SizedBox(height: 16),
          Text(
            'No messages yet',
            style: TextStyle(
              fontSize: 16,
              color: Colors.grey,
            ),
          ),
          Text(
            'Start the conversation!',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemberShimmer() {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade200),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        leading: Shimmer.fromColors(
          baseColor: Colors.grey.shade300,
          highlightColor: Colors.grey.shade100,
          child: CircleAvatar(
            backgroundColor: Colors.grey.shade300,
          ),
        ),
        title: Shimmer.fromColors(
          baseColor: Colors.grey.shade300,
          highlightColor: Colors.grey.shade100,
          child: Container(
            height: 16,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        subtitle: Shimmer.fromColors(
          baseColor: Colors.grey.shade300,
          highlightColor: Colors.grey.shade100,
          child: Container(
            height: 12,
            margin: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ),
        trailing: Shimmer.fromColors(
          baseColor: Colors.grey.shade300,
          highlightColor: Colors.grey.shade100,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);
    final currentUserId = chatState.currentUserId;
    final groupMessages = chatState.groupMessages;

    return WillPopScope(
      onWillPop: () async {
        // Stop active users polling when navigating back
        ref.watch(chatProvider.notifier).stopActiveUsersPolling();
        ref.watch(chatProvider.notifier).clearGrpCurrentChatContext();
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
                ref.watch(chatProvider.notifier).clearGrpCurrentChatContext();
                Navigator.pop(context);
              }),
          titleSpacing: 0,
          title: GestureDetector(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => GroupDetailsScreen(group: widget.group),
                ),
              );
            },
            child: Row(
              children: [
                // User Avatar
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF6a11cb), Color(0xFF2575fc)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: CircleAvatar(
                      radius: 21,
                      backgroundColor: Colors.transparent,
                      backgroundImage: AssetImage('assets/images/profile.png')
                          as ImageProvider,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.group.groupName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.black87,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Consumer(
                        builder: (context, ref, child) {
                          final groupState = ref.watch(chatProvider);
                          // final groupMembers = groupState.groups
                          //     .firstWhere(
                          //       (g) => g.groupID == widget.group.groupID,
                          //   orElse: () => widget.group,
                          // );

                          final activeMembers = groupState.groupMembers
                              .map((member) => member.isActive)
                              .length;

                          return Text(
                            '${groupState.groupMembers.length} members',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                              fontWeight: FontWeight.w500,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            IconButton(
              icon: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Iconsax.call,
                  size: 20,
                  color: Colors.green,
                ),
              ),
              onPressed: () {
                // _initiateGroupCall();
              },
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
                // _initiateGroupVideoCall();
              },
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Column(
          children: [
            // Chat Messages
            Expanded(
              child: chatState.grpMsgLoading
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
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
                  : groupMessages.isEmpty
                      ? _buildEmptyState()
                      : RefreshIndicator(
                          onRefresh: () async {
                            await ref
                                .read(chatProvider.notifier)
                                .loadGroupMessages(widget.group.groupID);
                          },
                          child: ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(8),
                            itemCount: groupMessages.length,
                            itemBuilder: (context, index) {
                              final message = groupMessages[index];
                              final isMe = message.senderID == currentUserId;
                              return _buildMessageBubble(message, isMe);
                            },
                          ),
                        ),
            ),

            _buildSelectedFilesPreview(),

            // 🎯 Reply preview
            if (_replyingToMessage != null)
              Container(
                margin: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border(
                    left: BorderSide(
                      color: Colors.deepPurple,
                      width: 3,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.reply,
                                  size: 16, color: Colors.deepPurple),
                              SizedBox(width: 4),
                              Text(
                                'Replying to ${_replyingToMessage!.author ?? "User"}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.deepPurple,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 4),
                          Text(
                            _replyingToMessage!.content ?? '📎 Attachment',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close, size: 20),
                      onPressed: () {
                        setState(() {
                          _replyingToMessage = null;
                        });
                      },
                    ),
                  ],
                ),
              ),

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
                          onTap: _isUploading ? null : _showMediaOptions,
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
                                    maxLines: null,
                                    enabled: !_isUploading,
                                    onChanged: (value) {},
                                    decoration: InputDecoration(
                                      hintText: _isUploading
                                          ? 'Uploading...'
                                          : 'Type a message...',
                                      border: InputBorder.none,
                                      hintStyle: TextStyle(
                                        color: _isUploading
                                            ? Colors.grey.shade400
                                            : Colors.grey,
                                      ),
                                    ),
                                    onSubmitted: (_) => _sendMessage(),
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
                            onPressed: _isUploading ? null : _sendMessage,
                            backgroundColor: _isUploading 
                                ? Colors.grey 
                                : Colors.deepPurple,
                            elevation: 0,
                            child: _isUploading
                                ? SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        Colors.white,
                                      ),
                                    ),
                                  )
                                : const Icon(
                                    Iconsax.send_2,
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
}
