import 'dart:convert';
import 'package:ebv/models/chat_model.dart';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:pointycastle/asymmetric/api.dart' as pc;

class EncryptServices {
  // Helper to parse public key PEM
  static pc.RSAPublicKey parsePublicKey(String pemString) {
    List<int> publicKeyDER;
    try {
      // Try reading as PEM first
      final parser = encrypt.RSAKeyParser();
      final key = parser.parse(pemString);
      return key as pc.RSAPublicKey;
    } catch (e) {
      // If it fails, it might be a raw base64 string (SPKI) or just missing headers
      // Try wrapping in PEM headers if missing
      if (!pemString.contains('-----BEGIN PUBLIC KEY-----')) {
        String formattedPem =
            '-----BEGIN PUBLIC KEY-----\n$pemString\n-----END PUBLIC KEY-----';
        try {
          final parser = encrypt.RSAKeyParser();
          final key = parser.parse(formattedPem);
          return key as pc.RSAPublicKey;
        } catch (_) {
          // If that fails too, maybe it is just raw DER bytes in base64?
          // But RSAKeyParser expects PEM.
          // Let's assume standard PEM or Base64 of PEM body.
          rethrow;
        }
      }
      rethrow;
    }
  }

  // Helper to parse private key PEM
  static pc.RSAPrivateKey parsePrivateKey(String pemString) {
    String pemKey = pemString.trim();
    if (!pemKey.startsWith('-----BEGIN')) {
      pemKey =
          '-----BEGIN PRIVATE KEY-----\n$pemKey\n-----END PRIVATE KEY-----';
    }
    final parser = encrypt.RSAKeyParser();
    final key = parser.parse(pemKey);
    return key as pc.RSAPrivateKey;
  }

  static Future<EncryptedMessage> encryptMessage({
    required var content,
    required var publicKeyRef,
    required var receiverPubKeyRef,
    required var senderId,
    required var receiverId,
  }) async {
    try {
      // 1. Generate AES-GCM Key (256 bits = 32 bytes)
      final aesKey = encrypt.Key.fromSecureRandom(32);
      final aesKeyBytes = aesKey.bytes;
      final aesStr = base64.encode(aesKeyBytes);

      // 2. Import Sender Public Key & Encrypt AES Key for Sender
      final senderPubKey = parsePublicKey(publicKeyRef);
      final senderEncrypter = encrypt.Encrypter(encrypt.RSA(
        publicKey: senderPubKey,
        encoding: encrypt.RSAEncoding.OAEP,
        digest: encrypt.RSADigest.SHA256,
      ));
      final encForSender = senderEncrypter.encrypt(aesStr);

      // 3. Import Receiver Public Key & Encrypt AES Key for Receiver
      // Note: JS code checks sessionStorage if receiverPubKeyRef is null,
      // here we assume it's passed or we handle it before calling this.
      if (receiverPubKeyRef.isEmpty) {
        throw Exception('No receiver public key available');
      }
      final receiverPubKey = parsePublicKey(receiverPubKeyRef);
      final receiverEncrypter = encrypt.Encrypter(encrypt.RSA(
        publicKey: receiverPubKey,
        encoding: encrypt.RSAEncoding.OAEP,
        digest: encrypt.RSADigest.SHA256,
      ));
      final encForReceiver = receiverEncrypter.encrypt(aesStr);

      // 4. Encrypt Message Content with AES-GCM
      final iv = encrypt.IV.fromSecureRandom(12); // 12 bytes IV for GCM
      final aesEncrypter = encrypt.Encrypter(
        encrypt.AES(aesKey, mode: encrypt.AESMode.gcm),
      );
      final cipher = aesEncrypter.encrypt(content, iv: iv);

      return EncryptedMessage(
        senderId: senderId,
        receiverId: receiverId,
        iv: iv.base64,
        encryptedAesKeyForSender: encForSender.base64,
        encryptedAesKeyForReceiver: encForReceiver.base64,
        encryptedText: cipher.base64,
      );
    } catch (e) {
      print('Encrypt error: $e');
      rethrow;
    }
  }

  static Future<GroupEncryptedMessage> encryptMessageGroup({
    required String content,
    required String publicKeyRef,
    required List<GroupPublicKey> groupReceivers,
    required int senderId,
    required String groupId,
  }) async {
    try {
      // Step 1: Generate AES-GCM key
      final aesKey = encrypt.Key.fromSecureRandom(32);
      final aesKeyBytes = aesKey.bytes;
      final aesStr = base64.encode(aesKeyBytes);

      // Step 2: Import sender's public key & Encrypt AES key for sender
      final senderPubKey = parsePublicKey(publicKeyRef);
      final senderEncrypter = encrypt.Encrypter(encrypt.RSA(
        publicKey: senderPubKey,
        encoding: encrypt.RSAEncoding.OAEP,
        digest: encrypt.RSADigest.SHA256,
      ));
      final encForSender = senderEncrypter.encrypt(aesStr);

      // Step 3 & 4: Encrypt AES key for each group member
      List<Map<String, String>> validReceivers = [];

      for (var receiver in groupReceivers) {
        if (receiver.publicKey.isEmpty) {
          print('No public key found for receiver ${receiver.userId}');
          continue;
        }

        try {
          final receiverPubKey = parsePublicKey(receiver.publicKey);
          final receiverEncrypter = encrypt.Encrypter(encrypt.RSA(
            publicKey: receiverPubKey,
            encoding: encrypt.RSAEncoding.OAEP,
            digest: encrypt.RSADigest.SHA256,
          ));
          final encForReceiver = receiverEncrypter.encrypt(aesStr);

          validReceivers.add({
            'receiverId': receiver.userId.toString(),
            'encryptedAesKey': encForReceiver.base64,
          });
        } catch (e) {
          print('Error encrypting for receiver ${receiver.userId}: $e');
        }
      }

      // Step 6: Encrypt the actual message with AES-GCM
      final iv = encrypt.IV.fromSecureRandom(12);
      final aesEncrypter = encrypt.Encrypter(
        encrypt.AES(aesKey, mode: encrypt.AESMode.gcm),
      );
      final cipher = aesEncrypter.encrypt(content, iv: iv);

      // Step 7: Return encrypted payload
      return GroupEncryptedMessage(
        encryptedText: cipher.base64,
        iv: iv.base64,
        encryptedAesKeyForSender: encForSender.base64,
        groupReceivers: validReceivers,
        groupId: groupId,
      );
    } catch (e) {
      print('Group Encrypt error: $e');
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> decryptMessageGroup({
    required Message messageData,
    required var privateKeyRef,
    required var currentUserId,
  }) async {
    try {
      String? encKeyB64;
      final currentUserIdStr = currentUserId.toString();

      // Find the encrypted key for the current user
      if (messageData.groupReceivers != null &&
          messageData.groupReceivers!.isNotEmpty) {
        // Use a for loop instead of firstWhere for better error handling
        for (final keyObj in messageData.groupReceivers!) {
          // Ensure keyObj is a Map with proper typing
          final Map<String, dynamic> typedKeyObj =
              Map<String, dynamic>.from(keyObj);

          final objReceiverId = typedKeyObj['receiverId']?.toString();

          if (objReceiverId == currentUserIdStr) {
            encKeyB64 = typedKeyObj['encryptedAesKey']?.toString();
            break;
          }
        }
      }

      // Also check if I am the sender
      if (encKeyB64 == null &&
          messageData.senderID.toString() == currentUserIdStr) {
        encKeyB64 = messageData.encryptedAesKeyForSender?.toString();
      }

      if (encKeyB64 == null || encKeyB64.isEmpty) {
        print('No encrypted AES key found for this receiver in group chat.');
        return {'text': 'Unable to display the message...'};
      }

      // Parse Private Key
      final privateKey = parsePrivateKey(privateKeyRef);

      // Decrypt AES Key using RSA-OAEP
      final rsaEncrypter = encrypt.Encrypter(encrypt.RSA(
        privateKey: privateKey,
        encoding: encrypt.RSAEncoding.OAEP,
        digest: encrypt.RSADigest.SHA256,
      ));

      final encryptedAesKey = encrypt.Encrypted.fromBase64(encKeyB64);
      final decryptedAesKeyString = rsaEncrypter.decrypt(encryptedAesKey);

      // The decrypted string is Base64 of the raw AES key bytes
      final aesKeyBytes = base64.decode(decryptedAesKeyString);
      final aesKey = encrypt.Key(aesKeyBytes);

      // Decrypt Content
      final iv = encrypt.IV.fromBase64(messageData.iv!);
      final aesEncrypter = encrypt.Encrypter(
        encrypt.AES(aesKey, mode: encrypt.AESMode.gcm),
      );

      final encryptedContent =
          encrypt.Encrypted.fromBase64(messageData.content);
      final decryptedContent = aesEncrypter.decrypt(encryptedContent, iv: iv);

      return {'text': decryptedContent};
    } catch (e) {
      print('Group Decrypt error: $e');
      return {'text': 'Unable to display the message...'};
    }
  }

  static Future<Map<String, dynamic>> decryptMessage(
    Message m,
    var privateKeyRef,
    var senderId,
  ) async {
    try {
      print(
          "encryptedAesKeyForSenderx${m.encryptedAesKeyForSender}${m.encryptedAesKeyForReceiver}");
      final isSender = m.senderID == senderId;
      final encKeyB64 =
          isSender ? m.encryptedAesKeyForSender : m.encryptedAesKeyForReceiver;

      if (encKeyB64 == null || encKeyB64.isEmpty) {
        print('No encrypted AES key found');
        return {'text': 'Unable to display the message...'};
      }

      print('=== DECRYPTION DEBUG ===');
      print('Encrypted AES key (Base64): $encKeyB64');
      print('IV: ${m.iv} (length: ${m.iv?.length})');
      print('Content to decrypt: ${m.content} (length: ${m.content.length})');

      // 1. Parse Private Key
      final privateKey = parsePrivateKey(privateKeyRef);

      // 2. Decrypt AES Key using RSA-OAEP (SHA-256)
      final rsaEncrypter = encrypt.Encrypter(encrypt.RSA(
        privateKey: privateKey,
        encoding: encrypt.RSAEncoding.OAEP,
        digest: encrypt.RSADigest.SHA256,
      ));

      final encryptedAesKey = encrypt.Encrypted.fromBase64(encKeyB64);
      final decryptedAesKeyString = rsaEncrypter.decrypt(encryptedAesKey);

      print('Decrypted AES key string: "$decryptedAesKeyString"');
      print('Length: ${decryptedAesKeyString.length}');

      // Check if the decrypted string looks like Base64
      final base64Regex = RegExp(r'^[A-Za-z0-9+/]+=*$');
      if (!base64Regex.hasMatch(decryptedAesKeyString)) {
        print('Decrypted AES key does not look like Base64');
        return {'text': m.content};
      }

      // The decrypted string should be Base64 encoded AES key
      try {
        final aesKeyBytes = base64.decode(decryptedAesKeyString);
        print('Decoded AES key bytes length: ${aesKeyBytes.length}');

        // Validate AES key length
        if (aesKeyBytes.length != 16 &&
            aesKeyBytes.length != 24 &&
            aesKeyBytes.length != 32) {
          print('Invalid AES key length: ${aesKeyBytes.length} bytes');
          return {'text': m.content};
        }

        // 3. Prepare IV - make sure it's valid Base64
        String ivBase64 = m.iv!;
        // Check if IV is already Base64 (contains only valid Base64 chars)
        final ivRegex = RegExp(r'^[A-Za-z0-9+/]+=*$');
        if (!ivRegex.hasMatch(ivBase64)) {
          // If IV is not Base64, encode it as Base64
          print('IV is not Base64, encoding it...');
          ivBase64 = base64.encode(utf8.encode(ivBase64));
          print('Encoded IV: $ivBase64');
        }

        // 4. Prepare content
        String contentBase64 = m.content;
        // Check if content is already Base64
        if (!base64Regex.hasMatch(contentBase64)) {
          // If content is not Base64, it might already be plaintext
          print(
              'Content does not look like Base64, might already be decrypted');
          return {'text': m.content};
        }

        // 5. Decrypt Message Content using AES-GCM
        final aesKey = encrypt.Key(aesKeyBytes);
        final iv = encrypt.IV.fromBase64(ivBase64);

        print('AES Key length: ${aesKeyBytes.length} bytes');
        print('IV (Base64): $ivBase64');
        print('Content (Base64): $contentBase64');

        try {
          final aesEncrypter = encrypt.Encrypter(
            encrypt.AES(aesKey, mode: encrypt.AESMode.gcm),
          );

          final encryptedContent = encrypt.Encrypted.fromBase64(contentBase64);

          // Check if the encrypted content is too short for AES-GCM
          final encryptedBytes = base64.decode(contentBase64);
          print('Encrypted content bytes length: ${encryptedBytes.length}');

          // AES-GCM produces ciphertext + authentication tag (usually 16 bytes)
          if (encryptedBytes.length < 16) {
            print('Warning: Encrypted content seems too short for AES-GCM');
          }

          final decryptedContent =
              aesEncrypter.decrypt(encryptedContent, iv: iv);
          print("Decrypted content: $decryptedContent");

          return {'text': decryptedContent};
        } catch (aesError) {
          print('AES-GCM decryption error: $aesError');

          // Try CBC mode as fallback (if server might be using different mode)
          try {
            print('Trying AES-CBC mode as fallback...');
            final aesEncrypterCBC = encrypt.Encrypter(
              encrypt.AES(aesKey, mode: encrypt.AESMode.cbc),
            );

            final encryptedContent =
                encrypt.Encrypted.fromBase64(contentBase64);
            final decryptedContent =
                aesEncrypterCBC.decrypt(encryptedContent, iv: iv);
            print("CBC Decrypted content: $decryptedContent");

            return {'text': decryptedContent};
          } catch (cbcError) {
            print('CBC fallback also failed: $cbcError');
          }

          return {'text': m.content};
        }
      } catch (e) {
        print('Base64 decode or decryption error: $e');
        print('Stack trace: ${e.toString()}');
        return {'text': m.content};
      }
    } catch (e) {
      print('Overall decrypt error: $e');
      print('Stack trace: ${e.toString()}');
      return {'text': 'Unable to display the message...'};
    }
  }

  static Future<String?> decryptLastMessage({
    required String encryptedMessageBase64,
    required String encryptedAesKeyBase64,
    required String ivBase64,
    required String privateKeyPem,
  }) async {
    try {
      // Validate inputs
      if (encryptedMessageBase64.isEmpty ||
          encryptedAesKeyBase64.isEmpty ||
          ivBase64.isEmpty ||
          privateKeyPem.isEmpty) {
        print(
            '❌ Empty input parameters: message=${encryptedMessageBase64.isEmpty}, key=${encryptedAesKeyBase64.isEmpty}, iv=${ivBase64.isEmpty}, pem=${privateKeyPem.isEmpty}');
        return null;
      }

      // 1. Parse Private Key
      final privateKey = parsePrivateKey(privateKeyPem);

      // 2. Decrypt AES Key
      String decryptedAesKeyString;
      try {
        final rsaEncrypter = encrypt.Encrypter(encrypt.RSA(
          privateKey: privateKey,
          encoding: encrypt.RSAEncoding.OAEP,
          digest: encrypt.RSADigest.SHA256,
        ));

        final cleanEncryptedAesKeyBase64 =
            cleanBase64String(encryptedAesKeyBase64);

        // Manual decode safeguard
        try {
          base64.decode(cleanEncryptedAesKeyBase64);
        } catch (e) {
          print('❌ Base64 decode failed for AES key: $e');
          return null;
        }

        final encryptedAesKey =
            encrypt.Encrypted.fromBase64(cleanEncryptedAesKeyBase64);

        print('DEBUG: Attempting RSA decryption of AES key...');
        // This might fail if the AES key wasn't encrypted with this public key
        decryptedAesKeyString = rsaEncrypter.decrypt(encryptedAesKey);
        print('DEBUG: RSA decryption successful');
      } catch (rsaError) {
        print('❌ RSA decryption of AES key failed: $rsaError');
        return null;
      }

      // 3. Decode AES Key Bytes
      encrypt.Key aesKey;
      try {
        final cleanDecryptedAesKeyString =
            cleanBase64String(decryptedAesKeyString);
        final aesKeyBytes = base64.decode(cleanDecryptedAesKeyString);

        if (aesKeyBytes.length != 16 &&
            aesKeyBytes.length != 24 &&
            aesKeyBytes.length != 32) {
          print('❌ Invalid AES key length: ${aesKeyBytes.length}');
          return null;
        }
        aesKey = encrypt.Key(aesKeyBytes);
      } catch (keyError) {
        print('❌ Failed to decode AES key bytes from string: $keyError');
        // If the decrypted string is NOT valid base64 (maybe it's raw bytes?), we can try using it directly?
        // But the protocol seems to be Base64 string.
        return null;
      }

      // 4. Prepare IV
      encrypt.IV iv;
      try {
        final cleanIvBase64 = cleanBase64String(ivBase64);
        iv = encrypt.IV.fromBase64(cleanIvBase64);
      } catch (ivError) {
        print('❌ Invalid IV: $ivError');
        return null;
      }

      // 5. Decrypt Content
      try {
        final cleanEncryptedMessageBase64 =
            cleanBase64String(encryptedMessageBase64);
        final encryptedContent =
            encrypt.Encrypted.fromBase64(cleanEncryptedMessageBase64);

        // Try AES-GCM
        try {
          print(
              'DEBUG: Trying AES-GCM decryption with IV length ${iv.bytes.length}...');
          final aesEncrypter = encrypt.Encrypter(
            encrypt.AES(aesKey, mode: encrypt.AESMode.gcm),
          );
          final decryptedContent =
              aesEncrypter.decrypt(encryptedContent, iv: iv);
          print('✅ AES-GCM decryption successful');
          return decryptedContent;
        } catch (gcmError) {
          print('⚠️ AES-GCM failed: $gcmError. Trying fallback modes...');
          return _tryOtherAesModes(aesKey, iv, encryptedContent, gcmError);
        }
      } catch (contentError) {
        print('❌ Failed to prepare/decrypt content: $contentError');
        return null;
      }
    } catch (e) {
      print('❌ Unexpected decryption error: $e');
      return null;
    }
  }

// Helper function to clean base64 strings
  static String cleanBase64String(String input) {
    if (input.isEmpty) return input;

    // Remove all whitespace and invalid characters
    String cleaned = input.replaceAll(RegExp(r'\s'), '');

    // Only keep valid base64 characters
    cleaned = cleaned.replaceAll(RegExp(r'[^A-Za-z0-9+/=]'), '');

    // Ensure proper padding
    final paddingNeeded = (4 - (cleaned.length % 4)) % 4;
    cleaned += '=' * paddingNeeded;

    return cleaned;
  }

// Fallback function to try other AES modes
  static String? _tryOtherAesModes(encrypt.Key aesKey, encrypt.IV iv,
      encrypt.Encrypted encryptedContent, Object gcmError) {
    print('Trying alternative AES modes...');

    // Try CBC mode
    try {
      print('Trying AES-CBC mode...');
      final aesEncrypterCBC = encrypt.Encrypter(
        encrypt.AES(aesKey, mode: encrypt.AESMode.cbc),
      );

      final decryptedContent =
          aesEncrypterCBC.decrypt(encryptedContent, iv: iv);
      print('✅ Success with AES-CBC mode!');
      return decryptedContent;
    } catch (cbcError) {
      print('❌ AES-CBC decryption failed: $cbcError');
    }

    // Try ECB mode (not recommended, but as last resort)
    try {
      print('Trying AES-ECB mode...');
      final aesEncrypterECB = encrypt.Encrypter(
        encrypt.AES(aesKey, mode: encrypt.AESMode.ecb),
      );

      final decryptedContent = aesEncrypterECB.decrypt(encryptedContent);
      print('✅ Success with AES-ECB mode!');
      return decryptedContent;
    } catch (ecbError) {
      print('❌ All AES modes failed');
      print('Original GCM error: $gcmError');
    }

    return null;
  }
}
