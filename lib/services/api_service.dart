import 'dart:convert';
import 'dart:developer';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:ebv/services/storage_services.dart';
import '../main.dart';
import '../screens/auth/email_login.dart';

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal() {
    initialize();
  }

  // dev
  // static const String _baseUrl = "https://dev-ebv-backend-ffafgsdhg8chbvcy.southindia-01.azurewebsites.net";

  //prod
  static const String _baseUrl = "https://ebv-backend-prod-djd7ehhue7fbc7ff.centralus-01.azurewebsites.net";

  static const String _refreshTokenUrl = "/user/refresh/token";
  static const Duration _timeout = Duration(seconds: 120);
  static const int _maxRetries = 3;

  static const String _secretKeyBase64 = "VSZKsJvYFlufUGRcg8szIVBJ3tLf0eh1V2Xq4LuWy5U=";
  final encrypt.Key _encryptionKey = encrypt.Key(base64.decode(_secretKeyBase64));

  final Dio _dio = Dio(BaseOptions(
    baseUrl: _baseUrl,
    connectTimeout: _timeout,
    receiveTimeout: _timeout,
    headers: {
      'Content-Type': 'application/json',
    },
    validateStatus: (status) => status != null && status != 401 && status != 403 && status < 500,
  ));

  // Token refresh management
  bool _isRefreshingToken = false;
  final List<({RequestOptions requestOptions, ErrorInterceptorHandler handler})> _failedRequestsQueue = [];

  void initialize() {
    _dio.interceptors.clear();
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: _onRequestInterceptor,
      onError: _onErrorInterceptor,
      onResponse: _onResponseInterceptor,
    ));
  }

  void _onResponseInterceptor(
      Response response,
      ResponseInterceptorHandler handler,
      ) {
    handler.next(response);
  }

  Map<String, String> encryptData(dynamic data) {
    try {
      final iv = encrypt.IV.fromSecureRandom(16);
      final encrypter = encrypt.Encrypter(encrypt.AES(_encryptionKey, mode: encrypt.AESMode.cbc));

      final jsonString = json.encode(data);
      final encrypted = encrypter.encrypt(jsonString, iv: iv);

      return {
        'encryptedData': base64.encode(encrypted.bytes),
        'iv': base64.encode(iv.bytes)
      };
    } catch (e) {
      throw Exception('Failed to encrypt data: $e');
    }
  }

  dynamic decryptData(String encryptedDataBase64, String ivBase64) {
    try {
      final encryptedBytes = base64.decode(encryptedDataBase64);
      final ivBytes = base64.decode(ivBase64);

      final iv = encrypt.IV(ivBytes);
      final encrypter = encrypt.Encrypter(encrypt.AES(_encryptionKey, mode: encrypt.AESMode.cbc));

      final decrypted = encrypter.decrypt(encrypt.Encrypted(encryptedBytes), iv: iv);
      return json.decode(decrypted);
    } catch (e) {
      throw Exception('Failed to decrypt data: $e');
    }
  }

  Future<dynamic> auth(String apiString, dynamic data) async {
    try {
      final encrypted = encryptData(data);

      final response = await http.post(
        Uri.parse('$_baseUrl$apiString'),
        headers: {
          "Content-Type": "application/json",
        },
        body: json.encode(encrypted),
      );

      final responseBody = json.decode(utf8.decode(response.bodyBytes));

      // Decrypt if response is encrypted
      if (responseBody is Map && responseBody.containsKey('encryptedData') && responseBody.containsKey('iv')) {
        return decryptData(responseBody['encryptedData'], responseBody['iv']);
      }

      return responseBody;
    } catch (e) {
      print("Auth Request Error: $e");
      rethrow;
    }
  }

  Future<void> _onRequestInterceptor(
      RequestOptions options,
      RequestInterceptorHandler handler,
      ) async {
    try {
      // Skip adding auth header for refresh token endpoint and auth endpoints
      if (!options.path.contains('/user/refresh/token') &&
          !options.path.contains('/auth/')) {
        final accessToken = await StorageServices.read('accessToken');
        if (accessToken != null) {
          options.headers['Authorization'] = 'Bearer $accessToken';
        }
      }
      handler.next(options);
    } catch (e) {
      handler.reject(DioError(
        requestOptions: options,
        error: 'Failed to add authentication headers: $e',
      ));
    }
  }

  Future<void> _onErrorInterceptor(
      DioError error,
      ErrorInterceptorHandler handler,
      ) async {
    // Handle 401 Unauthorized - try to refresh token
    if (error.response?.statusCode == 401 || error.response?.statusCode == 500) {
      print("🔒 401 Unauthorized - Attempting token refresh...");

      // Skip if it's already a refresh token request to avoid infinite loop
      if (error.requestOptions.path == _refreshTokenUrl) {
        print("❌ Refresh token request failed, redirecting to login");
        _redirectToLogin();
        return handler.reject(error);
      }

      // Add request to queue if token refresh is in progress
      if (_isRefreshingToken) {
        print("⏳ Token refresh in progress, queuing request");
        _failedRequestsQueue.add((requestOptions: error.requestOptions, handler: handler));
        return;
      }

      try {
        // Try to refresh the token
        _isRefreshingToken = true;
        final isRefreshed = await _refreshToken();

        log("isRefreshed: $isRefreshed");

        _isRefreshingToken = false;

        if (isRefreshed) {
          print("✅ Token refreshed successfully, retrying original request");

          // Retry the original request with new token
          final accessToken = await StorageServices.read('accessToken');
          error.requestOptions.headers['Authorization'] = 'Bearer $accessToken';

          try {
            final response = await _dio.request(
              error.requestOptions.path,
              data: error.requestOptions.data,
              queryParameters: error.requestOptions.queryParameters,
              options: Options(
                method: error.requestOptions.method,
                headers: error.requestOptions.headers,
              ),
            );
            handler.resolve(response);
          } catch (retryError) {
            print("❌ Retry failed after token refresh: $retryError");
            handler.reject(retryError as DioError);
          }

          // Process queued requests
          await _processFailedRequestsQueue();
        } else {
          print("❌ Token refresh failed, redirecting to login");
          _redirectToLogin();
          handler.reject(error);
        }
      } catch (refreshError) {
        _isRefreshingToken = false;
        print("❌ Token refresh failed with error: $refreshError");
        _redirectToLogin();
        handler.reject(error);
      }
      return;
    }

    // Handle Network Errors
    if (error.type == DioErrorType.connectionTimeout ||
        error.type == DioErrorType.receiveTimeout ||
        error.type == DioErrorType.sendTimeout ||
        error.type == DioErrorType.connectionError ||
        error.error.toString().contains('SocketException')) {
      print("📡 Network Error: ${error.message}");
    }

    // Handle 500 errors - don't retry automatically
    if (error.response?.statusCode == 500) {
      print("⚠️ Server Error 500: ${error.response?.data}");
    }

    return handler.next(error);
  }

  Future<void> _processFailedRequestsQueue() async {
    if (_failedRequestsQueue.isEmpty) return;

    print("🔄 Processing ${_failedRequestsQueue.length} queued requests");
    final queueCopy = List.from(_failedRequestsQueue);
    _failedRequestsQueue.clear();

    for (final item in queueCopy) {
      final accessToken = await StorageServices.read('accessToken');
      item.requestOptions.headers['Authorization'] = 'Bearer $accessToken';

      try {
        final response = await _dio.request(
          item.requestOptions.path,
          data: item.requestOptions.data,
          queryParameters: item.requestOptions.queryParameters,
          options: Options(
            method: item.requestOptions.method,
            headers: item.requestOptions.headers,
          ),
        );
        item.handler.resolve(response);
      } catch (e) {
        print("❌ Failed to process queued request: $e");
        item.handler.reject(e as DioError);
      }
    }
  }

  Future<bool> _refreshToken() async {
    try {
      final refreshToken = await StorageServices.read('refreshToken');
      if (refreshToken == null) {
        print("❌ No refresh token found in storage");
        return false;
      }

      print("🔄 Refreshing access token using refresh token");

      // Prepare refresh token request data
      final data = {'refreshtoken': refreshToken};
      log("Refresh token data: $data");

      final encrypted = encryptData(data);

      final response = await http.post(
        Uri.parse('$_baseUrl$_refreshTokenUrl'),
        headers: {
          "Content-Type": "application/json",
        },
        body: json.encode(encrypted),
      );

      log("Refresh token response status: ${response.statusCode}");
      log("Refresh token response body: ${response.body}");

      if (response.statusCode == 200) {
        var responseBody;

        try {
          responseBody = json.decode(utf8.decode(response.bodyBytes));
          log("Decoded response body: $responseBody");
        } catch (e) {
          print("❌ Failed to decode response: $e");
          return false;
        }

        // Decrypt if response is encrypted
        dynamic decryptedData = responseBody;

        if (responseBody is Map &&
            responseBody.containsKey('encryptedData') &&
            responseBody.containsKey('iv')) {
          try {
            decryptedData = decryptData(
                responseBody['encryptedData'],
                responseBody['iv']
            );
            log("Decrypted data: $decryptedData");
          } catch (e) {
            print("❌ Failed to decrypt response: $e");
            return false;
          }
        }

        // Validate and save tokens
        if (decryptedData is Map &&
            decryptedData.containsKey('data') &&
            decryptedData['data'] is Map &&
            decryptedData['data']['AccessToken'] != null &&
            decryptedData['data']['RefreshToken'] != null) {

          try {
            await StorageServices.write('accessToken', decryptedData['data']['AccessToken']);
            await StorageServices.write('refreshToken', decryptedData['data']['RefreshToken']);
            print("✅ Access token refreshed successfully");
            return true;
          } catch (e) {
            print("❌ Failed to save tokens to storage: $e");
            return false;
          }
        } else {
          print("❌ Invalid refresh token response format");
          return false;
        }
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        print("❌ Refresh token is invalid or expired (${response.statusCode})");
        // Clear tokens on invalid refresh token
        await StorageServices.delete('accessToken');
        await StorageServices.delete('refreshToken');
        return false;
      } else {
        print("❌ Refresh token request failed with status: ${response.statusCode}");
        return false;
      }
    } catch (e) {
      print("❌ Error refreshing token: $e");
      return false;
    }
  }

  void _redirectToLogin() async {
    print("🔒 Redirecting to login...");
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Clear stored tokens
      await StorageServices.delete('accessToken');
      await StorageServices.delete('refreshToken');
      await StorageServices.delete('userInfo');

      // Navigate to login screen using navigator key
      navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => SignIn()),
        (route) => false,
      );
    });
  }

  Future<Response> get(String endpoint, Map<String, dynamic>? params) async {
    return _requestWithRetry(
          () => _dio.get(endpoint, queryParameters: params),
    );
  }

  Future<Response> post(String endpoint, dynamic data, {bool encrypt = false}) async {
    return _requestWithRetry(() async {
      dynamic requestData = data;

      if (encrypt) {
        requestData = encryptData(data);
      }

      return _dio.post(endpoint, data: requestData);
    });
  }

  Future<Response> put(String endpoint, dynamic data, {bool encrypt = false}) async {
    return _requestWithRetry(() async {
      dynamic requestData = data;

      if (encrypt) {
        requestData = encryptData(data);
      }

      return _dio.put(endpoint, data: requestData);
    });
  }

  Future<Response> delete(String endpoint, {Map<String, dynamic>? params}) async {
    return _requestWithRetry(
          () => _dio.delete(endpoint, queryParameters: params),
    );
  }

  Future<Response> _requestWithRetry(Future<Response> Function() request) async {
    int attempt = 0;
    DioError? lastError;

    while (attempt < _maxRetries) {
      try {
        final response = await request();

        // Handle 401 - token refresh should handle this via interceptor
        if (response.statusCode == 401) {
          throw DioError(
            requestOptions: response.requestOptions,
            response: response,
            type: DioErrorType.badResponse,
            error: 'Unauthorized',
          );
        }

        // For success
        if (response.statusCode! >= 200 && response.statusCode! < 300) {
          return response;
        }

        // For client errors (4xx), don't retry
        if (response.statusCode! >= 400 && response.statusCode! < 500) {
          throw DioError(
            requestOptions: response.requestOptions,
            response: response,
            type: DioErrorType.badResponse,
            error: 'Client error: ${response.statusCode}',
          );
        }

        // For server errors (5xx), allow retry
        throw DioError(
          requestOptions: response.requestOptions,
          response: response,
          type: DioErrorType.badResponse,
          error: 'Server error: ${response.statusCode}',
        );
      } on DioError catch (e) {
        lastError = e;

        // Check if we should retry
        bool shouldRetry = _shouldRetry(e);

        if (!shouldRetry) {
          throw e;
        }

        attempt++;
        if (attempt >= _maxRetries) break;

        print("⚠️ Retry attempt $attempt due to: ${e.message}");
        await Future.delayed(Duration(seconds: 1 * attempt)); // Exponential backoff
      } catch (e) {
        print("❌ Unexpected error in request: $e");
        rethrow;
      }
    }

    throw lastError ?? DioError(
      requestOptions: RequestOptions(path: ''),
      error: 'Request failed after $_maxRetries attempts',
    );
  }

  bool _shouldRetry(DioError error) {
    // Don't retry 401 (handled by interceptor)
    if (error.response?.statusCode == 401) return false;

    // Don't retry 400 Bad Request
    if (error.response?.statusCode == 400) return false;

    // Don't retry 403 Forbidden
    if (error.response?.statusCode == 403) return false;

    // Don't retry 404 Not Found
    if (error.response?.statusCode == 404) return false;

    // Retry on network errors
    if (error.type == DioErrorType.connectionTimeout ||
        error.type == DioErrorType.receiveTimeout ||
        error.type == DioErrorType.sendTimeout ||
        error.type == DioErrorType.connectionError ||
        error.error.toString().contains('SocketException')) {
      return true;
    }

    // Retry on 5xx Server Errors
    if (error.response?.statusCode != null &&
        error.response!.statusCode! >= 500) {
      return true;
    }

    return false;
  }

  // Utility methods
  bool isSuccess(Response response) {
    return response.statusCode != null &&
        response.statusCode! >= 200 &&
        response.statusCode! < 300;
  }

  bool isServerError(Response response) {
    return response.statusCode != null &&
        response.statusCode! >= 500 &&
        response.statusCode! < 600;
  }

  bool isClientError(Response response) {
    return response.statusCode != null &&
        response.statusCode! >= 400 &&
        response.statusCode! < 500;
  }

  String getErrorMessage(Response response) {
    if (response.data == null) {
      return 'Empty response from server (${response.statusCode})';
    }

    if (response.data is Map) {
      return response.data['Message'] ??
          response.data['message'] ??
          response.data['error'] ??
          'Server returned error (${response.statusCode})';
    }

    if (response.data is String) {
      return response.data;
    }

    return 'Error (${response.statusCode})';
  }

  // Clear all stored tokens (useful for logout)
  Future<void> clearTokens() async {
    await StorageServices.delete('accessToken');
    await StorageServices.delete('refreshToken');
    await StorageServices.delete('userInfo');
    _failedRequestsQueue.clear();
    _isRefreshingToken = false;
  }

  // For debugging
  void printCurrentState() {
    print('''
    🔍 ApiService State:
    - Is refreshing token: $_isRefreshingToken
    - Queued requests: ${_failedRequestsQueue.length}
    - Base URL: $_baseUrl
    ''');
  }
}