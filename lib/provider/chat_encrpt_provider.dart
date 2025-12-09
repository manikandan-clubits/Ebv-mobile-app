import 'dart:developer';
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

  ChatKeysState({
    this.senderKeys,
    this.receiverKeys = const {},
    this.isLoading = false,
    this.error,
  });

  ChatKeysState copyWith({
    ChatKeys? senderKeys,
    Map<String, ReceiverPublicKey>? receiverKeys,
    bool? isLoading,
    String? error,
  }) {
    return ChatKeysState(
      senderKeys: senderKeys ?? this.senderKeys,
      receiverKeys: receiverKeys ?? this.receiverKeys,
      isLoading: isLoading ?? this.isLoading,
      error: error ?? this.error,
    );
  }
}

// Provider
class ChatKeysNotifier extends StateNotifier<ChatKeysState> {
  ChatKeysNotifier() : super(ChatKeysState());

  Future<void> verifyAuthKeys() async {
    try {
      state = state.copyWith(isLoading: true, error: null);
      final response = await ApiService().get(
        '/chat/users/verifyAuthKeys',
        {},
      );

      // Handle encrypted response if needed
      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData != null && iv != null) {
        final result = ApiService().decryptData(encryptedData, iv);
        print('Decrypted verification result: $result');
      }
      // If we reach here, verification was successful
      state = state.copyWith(
        isLoading: false,
        error: null,
      );
    } catch (error) {
      print('Error verifying auth keys: $error');
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to verify auth keys: ${error.toString()}',
      );
      rethrow;
    }
  }

  // Get sender chat keys
  Future<void> getSenderChatKeys() async {
    print("CallgetSenderChatKeys");
    try {
      state = state.copyWith(isLoading: true, error: null);
      final response =
          await ApiService().post('/chat/users/getSenderChatKeys', {});

      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData == null || iv == null) {
        throw Exception('Missing encrypted data or IV');
      }

      final result = ApiService().decryptData(encryptedData, iv);
      final currentUser = result["keys"]?['currentUser'];

      print("getSenderChatKeys$result");

      if (currentUser?['publicKey'] != null && currentUser?['privateKey'] != null) {
        final senderKeys = ChatKeys(
          publicKey: currentUser['publicKey'],
          privateKey: currentUser['privateKey'],
        );

        print("senderKeys${senderKeys.privateKey}");

        state = state.copyWith(
          senderKeys: senderKeys,
          isLoading: false,
        );

        if (kDebugMode) {
          print('Sender keys stored successfully');
        }
      } else {
        throw Exception('Missing public/private key data in response');
      }
    } catch (error) {
      state = state.copyWith(
        error: 'Failed to fetch sender keys: ${error.toString()}',
        isLoading: false,
      );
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

      print('🔑 Fetching chat keys for receiver: $receiverIdInt');

      final response = await ApiService().post(
        '/chat/users/getRecieversChatKeys',
        {'recvId': receiverIdInt},
      );

      if (response.data == null) {
        throw Exception('No response data received');
      }

      print('🔑 Raw response: ${response.data}');

      // Handle encrypted response
      dynamic result = response.data;
      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData != null && iv != null) {
        print('🔑 Decrypting encrypted response...');
        result = ApiService().decryptData(encryptedData, iv);
        print('🔑 Decrypted result: $result');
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

      print('🔑 Extracted user data: $currentUser');

      // Get public key from different possible field names
      final publicKey = currentUser?['publicKey'] ??
          currentUser?['PublicKey'] ??
          currentUser?['Public_Key'] ??
          currentUser?['public_key'];

      if (publicKey != null && publicKey is String && publicKey.isNotEmpty) {
        final String keyString = receiverIdInt.toString();

        // Check what type your state expects
        // If it expects ReceiverPublicKey, use that
        state = state.copyWith(
          receiverKeys: {
            ...state.receiverKeys,
            keyString: ReceiverPublicKey(  // Changed to ReceiverPublicKey
              publicKey: publicKey, recvId: receiverIdInt,
            ),
          },
        );

        print('✅ Successfully stored receiver key for user $receiverIdInt');
      } else {
        print('⚠️ Could not find valid public key in response');
        print('⚠️ CurrentUser data: $currentUser');
        throw Exception('Missing or invalid public key in response');
      }
    } catch (e, stackTrace) {
      print('❌ Error fetching receiver chat keys: $e');
      print('❌ Stack trace: $stackTrace');
      rethrow;
    }
  }

  // Get receiver public key by ID
  String? getReceiverPublicKey(String recvId) {
    print("receiverKeyspublicKey$recvId${state.receiverKeys[recvId]?.publicKey}");
    return state.receiverKeys[recvId]?.publicKey;
  }

  // Get sender public key
  String? get senderPublicKey => state.senderKeys?.publicKey;

  // Get sender private key
  String? get senderPrivateKey => state.senderKeys?.privateKey;

  // Clear all keys (for logout)
  void clearAllKeys() {
    state = ChatKeysState();
  }

  // Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }
}

// Provider declaration
final chatKeysProvider =
    StateNotifierProvider<ChatKeysNotifier, ChatKeysState>((ref) {
  return ChatKeysNotifier();
});
