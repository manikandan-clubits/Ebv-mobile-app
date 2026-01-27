import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import '../models/chat_model.dart';
import '../services/api_service.dart';

// State class
class ChatKeysState {
  final ChatKeys? senderKeys;
  final Map<String, ReceiverPublicKey> receiverKeys; // recvId -> ReceiverPublicKey
  final bool isLoading;
  final String? error;
  final bool isInitialized;

  ChatKeysState({
    this.senderKeys,
    this.receiverKeys = const {},
    this.isLoading = false,
    this.error,
    this.isInitialized = false,
  });

  ChatKeysState copyWith({
    ChatKeys? senderKeys,
    Map<String, ReceiverPublicKey>? receiverKeys,
    bool? isLoading,
    String? error,
    bool? isInitialized,
  }) {
    return ChatKeysState(
      senderKeys: senderKeys ?? this.senderKeys,
      receiverKeys: receiverKeys ?? this.receiverKeys,
      isLoading: isLoading ?? this.isLoading,
      error: error ?? this.error,
      isInitialized: isInitialized ?? this.isInitialized,
    );
  }
}

// Provider
class ChatKeysNotifier extends StateNotifier<ChatKeysState> {
  bool _isMounted = true;
  bool _isInitializing = false;
  bool _hasAttemptedInitialization = false;
  Completer<void>? _initCompleter;

  ChatKeysNotifier() : super(ChatKeysState()) {
    // Don't auto-initialize in constructor
    // Let the chat screen trigger initialization when needed
  }

  @override
  void dispose() {
    _isMounted = false;
    _initCompleter?.completeError(StateError('Notifier disposed'));
    super.dispose();
  }

  @override
  bool get mounted => _isMounted;

  // Public method to ensure initialization
  Future<void> ensureInitialized() async {
    // If already initialized, return immediately
    if (state.isInitialized) {
      if (kDebugMode) {
        print('✅ ChatKeys already initialized, skipping');
      }
      return;
    }

    // If currently initializing, wait for it to complete
    if (_isInitializing && _initCompleter != null) {
      if (kDebugMode) {
        print('⏳ Waiting for existing initialization to complete...');
      }
      await _initCompleter!.future;
      return;
    }

    // Start initialization
    await _initializeKeys();
  }

  Future<void> _initializeKeys() async {
    if (_isInitializing || _hasAttemptedInitialization) return;

    _isInitializing = true;
    _hasAttemptedInitialization = true;
    _initCompleter = Completer<void>();

    try {
      if (kDebugMode) {
        print('🔄 ChatKeysNotifier starting initialization...');
      }

      state = state.copyWith(isLoading: true, error: null);

      // Step 1: Verify auth keys
      await _verifyAuthKeys();
      if (!_isMounted) {
        _initCompleter?.completeError(StateError('Notifier disposed'));
        return;
      }

      // Step 2: Get sender keys
      await _getSenderChatKeys();
      if (!_isMounted) {
        _initCompleter?.completeError(StateError('Notifier disposed'));
        return;
      }

      // Mark as initialized
      state = state.copyWith(
        isLoading: false,
        isInitialized: true,
        error: null,
      );

      if (kDebugMode) {
        print('✅ ChatKeysNotifier initialization complete');
      }

      _initCompleter?.complete();
    } catch (e, stackTrace) {
      if (kDebugMode) {
        print('❌ ChatKeysNotifier initialization failed: $e');
        print('Stack trace: $stackTrace');
      }

      // Reset flags to allow retry
      _hasAttemptedInitialization = false;

      state = state.copyWith(
        isLoading: false,
        error: 'Initialization failed: ${e.toString()}',
        isInitialized: false,
      );

      _initCompleter?.completeError(e);
      rethrow;
    } finally {
      if (_isMounted) {
        _isInitializing = false;
      }
    }
  }

  Future<void> _verifyAuthKeys() async {
    try {
      if (kDebugMode) {
        print('🔐 Verifying auth keys...');
      }

      final response = await ApiService().get('/chat/users/verifyAuthKeys', {});

      // Handle encrypted response if needed
      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData != null && iv != null) {
        final result = await ApiService().decryptData(encryptedData, iv);
        if (kDebugMode) {
          print('Decrypted verification result: $result');
        }
      }

      if (kDebugMode) {
        print('✅ Auth keys verified successfully');
      }
    } catch (error) {
      if (kDebugMode) {
        print('❌ Error verifying auth keys: $error');
      }
      rethrow;
    }
  }

  Future<void> _getSenderChatKeys() async {
    try {
      if (kDebugMode) {
        print('📤 Getting sender chat keys...');
      }

      final response = await ApiService().post('/chat/users/getSenderChatKeys', {});

      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData == null || iv == null) {
        throw Exception('Missing encrypted data or IV');
      }

      final result = await ApiService().decryptData(encryptedData, iv);
      final currentUser = result["keys"]?['currentUser'];

      if (kDebugMode) {
        print('🔑 Sender keys response received');
      }

      if (currentUser?['publicKey'] != null && currentUser?['privateKey'] != null) {
        final senderKeys = ChatKeys(
          publicKey: currentUser['publicKey'],
          privateKey: currentUser['privateKey'],
        );

        state = state.copyWith(senderKeys: senderKeys);

        if (kDebugMode) {
          print('✅ Sender keys stored successfully');
          print('🔑 Public key: ${senderKeys.publicKey.substring(0, 20)}...');
        }
      } else {
        throw Exception('Missing public/private key data in response');
      }
    } catch (error) {
      if (kDebugMode) {
        print('❌ Failed to fetch sender keys: $error');
      }
      rethrow;
    }
  }

  // Get receiver chat keys
  Future<void> getReceiverChatKeys(dynamic receiverId) async {
    try {
      // Convert receiverId to int
      final int receiverIdInt;
      if (receiverId is int) {
        receiverIdInt = receiverId;
      } else if (receiverId is String) {
        receiverIdInt = int.tryParse(receiverId) ?? 0;
      } else {
        receiverIdInt = int.tryParse(receiverId.toString()) ?? 0;
      }

      if (receiverIdInt <= 0) {
        throw Exception('Invalid receiver ID: $receiverId');
      }

      if (kDebugMode) {
        print('🔑 Fetching chat keys for receiver: $receiverIdInt');
      }

      // Check if we already have this receiver's keys
      final receiverIdStr = receiverIdInt.toString();
      if (state.receiverKeys.containsKey(receiverIdStr)) {
        if (kDebugMode) {
          print('✅ Receiver keys already cached for $receiverIdInt');
        }
        return;
      }

      final response = await ApiService().post(
        '/chat/users/getRecieversChatKeys',
        {'recvId': receiverIdInt},
      );

      if (response.data == null) {
        throw Exception('No response data received');
      }

      // Handle encrypted response
      dynamic result = response.data;
      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData != null && iv != null) {
        if (kDebugMode) {
          print('🔑 Decrypting encrypted response...');
        }
        result = await ApiService().decryptData(encryptedData, iv);
      }

      // Try different response structures
      dynamic currentUser;

      if (result is Map && result.containsKey('keys')) {
        currentUser = result['keys']?['requestedUser'];
      } else if (result is Map && result.containsKey('requestedUser')) {
        currentUser = result['requestedUser'];
      } else if (result is Map && (result.containsKey('publicKey') || result.containsKey('PublicKey'))) {
        currentUser = result;
      } else if (result is List && result.isNotEmpty) {
        final firstItem = result[0];
        if (firstItem is Map) {
          currentUser = firstItem;
        }
      }

      // Get public key from different possible field names
      final publicKey = currentUser?['publicKey'] ??
          currentUser?['PublicKey'] ??
          currentUser?['Public_Key'] ??
          currentUser?['public_key'];

      if (publicKey != null && publicKey is String && publicKey.isNotEmpty) {
        final receiverKey = ReceiverPublicKey(
          publicKey: publicKey,
          recvId: receiverIdInt,
        );

        state = state.copyWith(
          receiverKeys: {
            ...state.receiverKeys,
            receiverIdStr: receiverKey,
          },
        );

        if (kDebugMode) {
          print('✅ Successfully stored receiver key for user $receiverIdInt');
          print('🔑 Public key: ${publicKey.substring(0, 20)}...');
        }
      } else {
        if (kDebugMode) {
          print('⚠️ Could not find valid public key in response');
          print('⚠️ CurrentUser data: $currentUser');
        }
        throw Exception('Missing or invalid public key in response');
      }
    } catch (e, stackTrace) {
      if (kDebugMode) {
        print('❌ Error fetching receiver chat keys: $e');
        print('❌ Stack trace: $stackTrace');
      }
      // Don't rethrow - just log and continue
    }
  }

  // Get receiver public key by ID
  String? getReceiverPublicKey(String recvId) {
    final key = state.receiverKeys[recvId]?.publicKey;
    if (kDebugMode) {
      print('🔑 Getting receiver public key for $recvId: ${key != null ? "Found" : "Not found"}');
    }
    return key;
  }

  // Get sender public key
  String? get senderPublicKey => state.senderKeys?.publicKey;

  // Get sender private key
  String? get senderPrivateKey => state.senderKeys?.privateKey;

  // Clear all keys (for logout)
   clearAllKeys() {
    state = ChatKeysState();
    _hasAttemptedInitialization = false;
    _initCompleter = null;
  }

  // Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }

  // Check if initialized
  bool get isInitialized => state.isInitialized;
}

// Provider declaration
final chatKeysProvider = StateNotifierProvider<ChatKeysNotifier, ChatKeysState>((ref) {
  return ChatKeysNotifier();
});