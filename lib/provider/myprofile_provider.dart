import 'dart:convert';
import 'package:dio/dio.dart' as dio;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fluttertoast/fluttertoast.dart';
import '../services/api_service.dart';
import '../services/app_env.dart';
import '../services/storage_services.dart';

class MyProfileState {
  final Map<String, dynamic> userData;
  final bool isLoading;
  final bool isUploading;

  MyProfileState({
    required this.userData,
    required this.isLoading,
    this.isUploading = false,
  });

  MyProfileState copyWith({
    Map<String, dynamic>? userData,
    bool? isLoading,
    bool? isUploading,
  }) {
    return MyProfileState(
      userData: userData ?? this.userData,
      isLoading: isLoading ?? this.isLoading,
      isUploading: isUploading ?? this.isUploading,
    );
  }
}

class MyProfileNotifier extends StateNotifier<MyProfileState> {
  MyProfileNotifier() : super(MyProfileState(userData: {}, isLoading: false)) {}

  Future<void> loadUserData() async {
    try {
      final storedData = await StorageServices.read('userInfo');
      if (storedData != null) {
        state = state.copyWith(userData: storedData);
      }
    } catch (e) {
      print('Error loading user data from storage: $e');
    }
  }

  Future<dio.MultipartFile> _platformFileToMultipartFile(
      PlatformFile platformFile) async {
    if (platformFile.bytes != null) {
      return dio.MultipartFile.fromBytes(
        platformFile.bytes!,
        filename: platformFile.name,
      );
    }
    if (platformFile.path != null) {
      return await dio.MultipartFile.fromFile(
        platformFile.path!,
        filename: platformFile.name,
      );
    }

    throw Exception('PlatformFile has no bytes or path');
  }

  Future<dynamic> uploadImage(files) async {
    final accessToken = await StorageServices.read('accessToken');
    state.copyWith(isUploading: true);
    try {
      if (files.isEmpty) {
        throw Exception('No file selected');
      }
      final formData = dio.FormData();
      final file = files[0];
      final multipartFile = await _platformFileToMultipartFile(file);
      formData.files.add(MapEntry('profile', multipartFile));
      dio.Dio dioInstance = dio.Dio();
      // Configure Dio
      dioInstance.options.connectTimeout = Duration(seconds: 30);
      dioInstance.options.receiveTimeout = Duration(seconds: 30);
      final fullUrl = 'https://iam-abeuh0hyazg9c4ay.southindia-01.azurewebsites.net/user/upload/profile';
      final response = await dioInstance.post(
        fullUrl,
        data: formData,
        options: dio.Options(
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $accessToken',
            // Content-Type will be automatically set by Dio for multipart/form-data
          },
        ),
        onSendProgress: (sent, total) {
          if (total > 0) {
            final progress = (sent / total) * 100;
          }
        },
      );

      print("uploadImageresponse$response");
      getProfileData();
    } catch (e) {
      throw Exception('Upload failed: ${e.toString().replaceAll('Exception: ', '')}');
    }
  }

  Future<void> getProfileData() async {
    try {
      state = state.copyWith(isLoading: true);
      final response = await ApiService().get('/user/details',{});
      if (response.data['encryptedData'] != null && response.data['iv'] != null) {
        final decryptedResult = ApiService().decryptData(response.data['encryptedData']!, response.data['iv']
        );
        if (decryptedResult['userDetails'] is List && decryptedResult['userDetails'].isNotEmpty) {
          final userData = decryptedResult['userDetails'][0];
          state = state.copyWith(userData: userData);
          state.copyWith(isUploading: false);
        }
      }
    } catch (e) {} finally {
      state = state.copyWith(isLoading: false,isUploading: false);
    }
  }
}

final myProfileProvider = StateNotifierProvider<MyProfileNotifier, MyProfileState>((ref) {
  return MyProfileNotifier();
});