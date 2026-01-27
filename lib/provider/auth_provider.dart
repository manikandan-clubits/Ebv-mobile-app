import 'dart:async';
import 'dart:developer';
import 'package:ebv/screens/auth/email_login.dart';
import 'package:flutter/material.dart';
import 'package:riverpod/riverpod.dart';
import '../services/api_service.dart';
import '../services/storage_services.dart';

final authStateProvider = StateNotifierProvider<AuthStateNotifier, AuthState>((ref) {
  return AuthStateNotifier();
});

class AuthState {
  final dynamic userInfo;
  final bool isLoading;
  final bool isTokenVerified;
  final String? error;
  final bool _isInitialized; // Add this private flag

  AuthState({
    this.userInfo,
    this.isLoading = true,
    this.isTokenVerified = false,
    this.error,
    bool isInitialized = false, // Initialize as false
  }) : _isInitialized = isInitialized;

  AuthState copyWith({
    dynamic userInfo,
    bool? isLoading,
    bool? isTokenVerified,
    String? error,
    bool? isInitialized,
  }) {
    return AuthState(
      userInfo: userInfo ?? this.userInfo,
      isLoading: isLoading ?? this.isLoading,
      isTokenVerified: isTokenVerified ?? this.isTokenVerified,
      error: error ?? this.error,
      isInitialized: isInitialized ?? _isInitialized,
    );
  }
}

class AuthStateNotifier extends StateNotifier<AuthState> {
  AuthStateNotifier() : super(AuthState());

  bool _isVerifyingToken = false;

  Future<void> initializeAuth(BuildContext context) async {
    final userInfo = await StorageServices.read("userInfo");
    final token = await StorageServices.read("accessToken");

    // final isExpired = JwtDecoder.isExpired(token);

    print("initializeAuth$userInfo");
    print("token$token");
    if (state._isInitialized) return;

    try {
      state = state.copyWith(isLoading: true);

      // Load user info from storage FIRST
      final userInfo = await StorageServices.read("userInfo");
      // final bool isTokenValid = await _verifyTokenOnce(context);
      // print("isTokenValid$isTokenValid");


      if (userInfo != null) {
        state = state.copyWith(userInfo: userInfo);
        final bool isTokenValid = await _verifyTokenOnce(context);

        print("isTokenValid$isTokenValid");

        if (userInfo!=null) {
          state = state.copyWith(
            userInfo: userInfo,
            isLoading: false,
            isTokenVerified: true,
            isInitialized: true,
            error: null,
          );
          return; // Success, stay on current screen (usually Home)
        } else {
          // Token invalid/expired - Clear data and Redirect
          await _clearInvalidAuthData();
          state = state.copyWith(
            userInfo: null,
            isLoading: false,
            isTokenVerified: false,
            isInitialized: true,
          );
          if (context.mounted) {
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (context) => SignIn()),
              (route) => false,
            );
          }
          return;
        }
      }

      // No User Info - Redirect to Login
      state = state.copyWith(
        userInfo: null,
        isLoading: false,
        isTokenVerified: false,
        isInitialized: true,
      );

      if (context.mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => SignIn()),
          (route) => false,
        );
      }
    } catch (e) {
      // Error case - Safe fallback to Login
      // await _clearInvalidAuthData();
      state = state.copyWith(
        error: e.toString(),
        isLoading: false,
        isTokenVerified: false,
        isInitialized: true,
      );

      if (context.mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => SignIn()),
          (route) => false,
        );
      }
    }
  }




  Future<bool> _verifyTokenOnce(BuildContext? context) async {
    if (_isVerifyingToken) return state.isTokenVerified;
    _isVerifyingToken = true;
    try {
      final String? accessToken = await StorageServices.read('accessToken');
      if (accessToken == null || accessToken.isEmpty) {
        if (context != null && context.mounted) {
          _showErrorToast('No token found', context);
        }
        return false;
      }

      final Map<String, dynamic> body = {
        "Token": accessToken,
      };
      final response = await ApiService().post(
        '/user/verify/token',
        body,
        encrypt: true,
      );
      if (response.statusCode != 200) {
        if (context != null && context.mounted && response.statusCode == 401) {
          _showErrorToast('Token expired or invalid', context);
        }
        return false;
      }

      if (response.data == null) {
        return false;
      }

      // Decrypt response data
      final String? encryptedData = response.data['encryptedData'];
      final String? iv = response.data['iv'];

      if (encryptedData == null || iv == null) {
        return false;
      }

      final Map<String, dynamic>? result = ApiService().decryptData(encryptedData, iv);
      if (result == null) {
        return false;
      }

      print("result$result");

      final bool isValid =
          result['message']?.toString().toLowerCase() == 'valid token';
      return isValid;
    } catch (e) {
      return false;
    } finally {
      _isVerifyingToken = false;
    }
  }

  Future<bool> verifyToken([BuildContext? context]) async {
    return await _verifyTokenOnce(context);
  }

  Future<void> _clearInvalidAuthData() async {
    try {
      await StorageServices.delete("userInfo");
      await StorageServices.delete('accessToken');
    } catch (e) {
      log('Error clearing auth data: $e');
    }
  }

  void _showErrorToast(String message, BuildContext context) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );
    }
  }

  // Future<void> logout() async {
  //   try {
  //     await _clearInvalidAuthData();
  //     state = state.copyWith(
  //       userInfo: null,
  //       isLoading: false,
  //       isTokenVerified: false,
  //       error: null,
  //       isInitialized: true,
  //     );
  //   } catch (e) {
  //     state = state.copyWith(error: e.toString());
  //   }
  // }
}
