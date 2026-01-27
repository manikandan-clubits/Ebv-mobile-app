import 'dart:async';
import 'dart:developer';
import 'dart:isolate';
import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:ebv/services/toast_service.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:reactive_forms/reactive_forms.dart';
import '../models/user_model.dart';
import '../screens/auth/change_password.dart';
import '../screens/home/home.dart' hide SplashScreen;
import '../screens/auth/email_login.dart';
import '../screens/auth/otp.dart';
import '../screens/auth/otp_login.dart';
import '../screens/splash_screen.dart';
import '../services/api_service.dart';
import '../services/storage_services.dart';




final countdownTimerProvider = StateNotifierProvider<CountdownTimerNotifier, int>(
      (ref) => CountdownTimerNotifier(),
);

final resendTriggerProvider = StateProvider<bool>((ref) => false);


class CountdownTimerNotifier extends StateNotifier<int> {
  Timer? _timer;

  CountdownTimerNotifier() : super(0);

  void startTimer() {
    if (_timer != null && _timer!.isActive) return; // Prevent multiple timers
    state = 90;

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (state > 0) {
        state--;
      } else {
        timer.cancel();
      }
    });
  }

  bool get isRunning => state > 0; // Helper to check timer status

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class signinState {
  final FormGroup loginForm;
  final UserModel? userInfo;
  final bool isLoading;
  final bool isVerifyLoading;
  final TextEditingController? mobileOtp;
  final String? otpPin;
  final String attemptMsg;
  final String? otpType;
  final int? remainingSeconds;

  signinState({
    required this.loginForm,
    this.isLoading = false,
    this.isVerifyLoading = false,
    this.mobileOtp,
    this.otpType,
    this.attemptMsg="",
    this.userInfo,
    this.otpPin,
    this.remainingSeconds,
  });

  signinState copyWith({
    FormGroup? loginForm,
    bool? isLoading,
    UserModel? userInfo,
    bool? isVerifyLoading,
    String? otpPin,
    String? attemptMsg,
    String? otpType,
    int? remainingSeconds,
    TextEditingController? mobileOtp,
  }) {
    return signinState(
      loginForm: loginForm ?? this.loginForm,
      userInfo: userInfo ?? this.userInfo,
      isLoading: isLoading ?? this.isLoading,
      isVerifyLoading: isVerifyLoading ?? this.isVerifyLoading,
      mobileOtp: mobileOtp ?? this.mobileOtp,
      otpType: otpType ?? this.otpType,
      attemptMsg: attemptMsg ?? this.attemptMsg,
      otpPin: otpPin ?? this.otpPin,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
    );
  }
}

class SignInNotifier extends StateNotifier<signinState> {

  late FirebaseMessaging _messaging;
  String? tokens;
  String? deviceId;
  Isolate? isolate;
  late ReceivePort receivePort;

  SignInNotifier() : super(signinState(
      loginForm: FormGroup({
        "Email": FormControl<String>(validators: [Validators.required, Validators.email]),
        "Password": FormControl<String>(validators: [Validators.required]),
        "ipAddress": FormControl(value: ""),
        "loginMethod": FormControl(value: "Web-LoginWithPassword"),
      }),
    ),);

  Future<String?> getDeviceId() async {
    final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      return (await deviceInfo.androidInfo).id;
    } else if (Platform.isIOS) {
      return (await deviceInfo.iosInfo).identifierForVendor;
    }
    return null;
  }

  setEmailMobileValue(value){
    state=state.copyWith(mobileOtp:value);
  }

  setOtpPin(value){
    state=state.copyWith(otpPin:value);
  }


  setOtpType(context,value){
    state=state.copyWith(otpType: value);
    Navigator.push(context, MaterialPageRoute(builder: (context)=> SignInEmailMobileView()));
  }


  void navigateToLogin(BuildContext context) async {
    await StorageServices.delete("userInfo");
    await StorageServices.delete('accessToken');
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => SignIn()),
          (route) => false,
    );
    ToastService.showErrorSnackbar(context, 'Sorry Your Token has been expired');
  }


  Future<void> signIn(BuildContext context) async {
    try {
      state = state.copyWith(isLoading: true, attemptMsg: '');

      final email = state.loginForm.value['Email']?.toString().trim() ?? '';
      final password = state.loginForm.value['Password']?.toString().trim() ?? '';
      final token = await getFCMToken();
      final Map<String, dynamic> body = {
        "Mobile": "",
        "Email": email,
        "Password": password,
        "IP": "27.4.25.58",
        "DeviceId": deviceId ?? "",
        "FCMToken": token ?? "",
        "IsMobile": 1
      };

      log("Request body: $body");

      dynamic response;
      try {
        response = await ApiService().auth(
          '/user/login',
          body,
        ).timeout(const Duration(seconds: 30));
      } on TimeoutException {
        if (mounted) {
          ToastService.showErrorSnackbar(context, 'Request timeout. Please try again.');
        }
        return;
      } catch (e) {
        log('❌ Auth request error: $e');
        if (mounted) {
          ToastService.showErrorSnackbar(context, 'Network error. Please try again.');
        }
        return;
      }

      log("response: $response");

      // Handle failed responses from API
      if (response == null) {
        log('❌ Response is null');
        if (mounted) {
          ToastService.showErrorSnackbar(context, 'No response from server');
        }
        return;
      }

      if (response is! Map<String, dynamic>) {
        log('❌ Response is not a Map: ${response.runtimeType}');
        if (mounted) {
          ToastService.showErrorSnackbar(context, 'Invalid server response');
        }
        return;
      }

      // Check for failed status
      final status = response['status']?.toString().toLowerCase() ?? '';
      final message = response['message']?.toString() ?? response['Message']?.toString() ?? 'Login failed. Please try again.';
      
      if (status == 'failed' || status == 'error') {
        log('❌ Login API returned error: $message');
        if (mounted) {
          ToastService.showErrorSnackbar(context, message);
        }
        return;
      }
      
      // Check for Success status (case-insensitive)
      final responseStatus = response['Status']?.toString() ?? '';
      if (responseStatus.toLowerCase() == 'success') {
        log('✅ Login successful, processing response...');
        if (mounted) {
          await _handleSuccessfulLogin(response, context);
        }
      } else {
        final errorMessage = response['message'] ?? response['Message'] ?? 'Login failed. Please try again.';
        log('❌ Login failed with status: $responseStatus, message: $errorMessage');
        if (mounted) {
          ToastService.showErrorSnackbar(context, errorMessage.toString());
        }
      }

    } catch (e, stackTrace) {
      log('❌ Unexpected error in signIn: $e');
      log('Stack trace: $stackTrace');
      if (mounted) {
        ToastService.showErrorSnackbar(context, 'An unexpected error occurred: ${e.toString().split('\n').first}');
      }
    } finally {
      if (mounted) {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  void _handleServerError(context,response) {
    final res = ApiService().decryptData(
        response.data['encryptedData']!,
        response.data['iv']!
    );
    String errorMessage;

    switch (response.statusCode) {
      case 500:
        errorMessage = res['message'].toString();
        break;
      default:
        errorMessage = 'Server error (${response.statusCode}). Please try again later.';
    }
    ToastService.showErrorSnackbar(context,errorMessage);
  }

  Future<void> _handleSuccessfulLogin(
      Map<String, dynamic> response, BuildContext context) async {
    try {
      // Extract all required fields with proper null checking
      final userData = response['UserDetails'];
      final authToken = response['Token'];
      final refreshToken = response['RefreshToken'];

      log('📦 Extracted from response:');
      log('  UserDetails: ${userData != null ? 'present' : 'null'}');
      log('  Token: ${authToken != null ? 'present (${authToken.toString().length} chars)' : 'null'}');
      log('  RefreshToken: ${refreshToken != null ? 'present (${refreshToken.toString().length} chars)' : 'null'}');

      // Validate all required fields
      if (userData == null) {
        throw Exception('UserDetails missing from response');
      }
      if (authToken == null) {
        throw Exception('Token missing from response');
      }
      if (authToken.toString().trim().isEmpty) {
        throw Exception('Token is empty');
      }
      if (refreshToken == null) {
        throw Exception('RefreshToken missing from response');
      }
      if (refreshToken.toString().trim().isEmpty) {
        throw Exception('RefreshToken is empty');
      }

      log('✅ Response validation passed');
      log('👤 User: ${userData['UserName'] ?? userData['Email'] ?? 'Unknown'}');
      log('🔐 Tokens received and will be stored');

      // Clear previous data
      await StorageServices.delete("userInfo");
      await StorageServices.delete("accessToken");
      await StorageServices.delete("refreshToken");
      log('✅ Previous data cleared');

      // Convert and validate UserDetails
      final Map<String, dynamic> userDetailsMap;
      if (userData is Map<String, dynamic>) {
        userDetailsMap = userData;
      } else if (userData is Map) {
        userDetailsMap = Map<String, dynamic>.from(userData);
      } else {
        throw Exception('UserDetails is in unexpected format: ${userData.runtimeType}');
      }

      log('✅ UserDetails converted to Map');

      final UserModel newUser = UserModel.fromJson(userDetailsMap);
      log('✅ UserModel created: ${newUser.userName}');
      
      // Store user info
      await StorageServices.write('userInfo', newUser.toJson());
      log('✅ User info stored');

      // Store access token
      final accessTokenStr = authToken.toString().trim();
      await StorageServices.write('accessToken', accessTokenStr);
      log('✅ Access token stored (length: ${accessTokenStr.length})');

      // Store refresh token
      final refreshTokenStr = refreshToken.toString().trim();
      await StorageServices.write('refreshToken', refreshTokenStr);
      log('✅ Refresh token stored (length: ${refreshTokenStr.length})');

      // Verify storage
      final savedUserInfo = await StorageServices.read('userInfo');
      final savedAccessToken = await StorageServices.read('accessToken');
      final savedRefreshToken = await StorageServices.read('refreshToken');

      if (savedUserInfo == null || savedAccessToken == null || savedRefreshToken == null) {
        log('❌ Storage verification failed:');
        log('  userInfo: ${savedUserInfo != null ? 'OK' : 'MISSING'}');
        log('  accessToken: ${savedAccessToken != null ? 'OK' : 'MISSING'}');
        log('  refreshToken: ${savedRefreshToken != null ? 'OK' : 'MISSING'}');
        throw Exception('Failed to verify storage save');
      }

      log('✅ Storage verification passed - all data saved correctly');

      // Update state safely
      if (mounted) {
        state = state.copyWith(
          isLoading: false,
          userInfo: newUser,
          attemptMsg: '',
        );
        log('✅ State updated');
      }

      // Navigate to home
      if (context.mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => SplashScreen()),
          (route) => false,
        );
        log('✅ Navigation to SplashScreen initiated');
      }

      // Show success message
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Login successful! 🎉'),
            duration: Duration(seconds: 2),
          ),
        );
      }
      
      log('✅ Login completed successfully');
    } catch (e, stackTrace) {
      log('❌ Error in _handleSuccessfulLogin: $e');
      log('Stack trace:\n$stackTrace');
      
      if (mounted) {
        state = state.copyWith(isLoading: false);
      }
      
      if (context.mounted) {
        final errorMsg = e.toString().split(':').last.trim();
        ToastService.showErrorSnackbar(
          context,
          'Login processing failed: $errorMsg',
        );
      }
      
      rethrow;
    }
  }


  Future<void> readUser() async {
    state = state.copyWith(isLoading: true);
    var result = await getSavedUser();
    if (result != null) {
      state = state.copyWith(userInfo: result,isLoading: false);
    }
  }

  Future<UserModel?> getSavedUser() async {
    try {
      final userString = await StorageServices.read('userInfo');
      if (userString != null) {
        return UserModel.fromJson(userString);
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<String> getFCMToken() async {
    _messaging = FirebaseMessaging.instance;
    final token = await _messaging.getToken();
    return token ?? ""; // Handle null case
  }

  void _showErrorSnackbar(context,String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  void signInWithEmailOtp(BuildContext context, emailController, WidgetRef ref) async {
    state = state.copyWith(mobileOtp: emailController);

    final token = await getFCMToken();
    Map<String, dynamic> body = {
      "Mobile": "",
      "Email": emailController.text.trim(),
      "Password": "",
      "IP": "",
      "DeviceId": deviceId ?? "",
      "FCMToken": token ?? "",
      "IsMobile": 1
    };

    log("body$body");

    try {
      // Show loading state before API call
      state = state.copyWith(isLoading: true);
      final response = await ApiService().post('/user/login', body, encrypt: true,);
      final res=  ApiService().decryptData(response.data['encryptedData']!, response.data['iv']);
      if (res != null) {
        Navigator.push(context, MaterialPageRoute(builder: (context) => OtpScreen()));
      }

    } catch (e) {
      state = state.copyWith(isLoading: false);
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  void verifyOtp(context, var otp) async {
    state = state.copyWith(isVerifyLoading: true);
    deviceId = await getDeviceId();

    Map<String, dynamic> body = {
      "Email": state.mobileOtp!.text.toString().trim(),
      "Mobile": "",
      "OTP": otp,
      "ISLogin": 1,
      "IsMobile":1
    };

    log("body: ${body.toString()}");

    try {
      final response = await ApiService().post('/user/verify/otp', body, encrypt: true);

      // 1. Decrypt the data
      final res = ApiService().decryptData(response.data['encryptedData']!, response.data['iv']);

      log("verifyOtp decrypted result: ${res.toString()}");
      debugPrint("verifyOtp decrypted result: ${res.toString()}");

      if (res != null && res is Map<String, dynamic>) {
        // 2. Check status from response (your response shows "Status: Success")
        final status = res['Status']?.toString() ?? '';
        final isSuccess = status.toLowerCase() == 'success';

        if (isSuccess) {
          // 3. Extract data from your specific response format
          final accessToken = res['Token']?.toString() ?? '';
          final refreshToken = res['RefreshToken']?.toString() ?? '';

          final userData = res['UserDetails'];
          print("userData$userData");

          if (accessToken.isEmpty) {
            throw Exception('Token is missing in response');
          }

          if (userData == null) {
            throw Exception('UserDetails are missing in response');
          }

          // 4. Clear previous data
          await StorageServices.delete("userInfo");
          await StorageServices.delete("accessToken");
          await StorageServices.delete("refreshToken");

          // 5. Convert UserDetails to proper UserModel
          // Based on your response, UserDetails is a Map with these keys:
          // UserId, UserGuid, UserName, Email, TwoFactorAuth, RoleId, RoleName, AccountGuid, LocationId, LocationName
          final Map<String, dynamic> userDetailsMap;

          if (userData is Map<String, dynamic>) {
            userDetailsMap = userData;
          } else if (userData is Map) {
            // Convert from Map<dynamic, dynamic> to Map<String, dynamic>
            userDetailsMap = Map<String, dynamic>.from(userData);
          } else {
            throw Exception('UserDetails is in unexpected format: ${userData.runtimeType}');
          }

          // 6. Create UserModel and save to storage
          try {
            final UserModel newUser = UserModel.fromJson(userDetailsMap);

            // Add any additional fields that might be needed
            final userJson = newUser.toJson();

            // Also store the privileges if needed
            final privileges = res['Privilliages'] ?? [];
            if (privileges is List) {
              userJson['Privileges'] = privileges;
            }

            // Save user info
            await StorageServices.write('userInfo', userJson);
            print('✅ User info saved: ${newUser.userName} (ID: ${newUser.userID})');

            // Save access token
            await StorageServices.write('accessToken', accessToken.toString());
            await StorageServices.write('refreshToken', refreshToken.toString());
            print('✅ Access token saved (length: ${accessToken.length})');

            // 7. Verify the save worked
            final savedUserInfo = await StorageServices.read('userInfo');
            final savedToken = await StorageServices.read('accessToken');
            // final refreshToken = await StorageServices.read('refreshToken');

            if (savedUserInfo != null && savedToken != null) {
              print('✅ Storage verification passed');


              // 9. Update UI state and navigate
              state = state.copyWith(
                isVerifyLoading: false,
                userInfo: newUser, // If your state has a user field
              );

              // Navigate to home with clean stack
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (context) => Home()),
                    (route) => false,
              );

              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('OTP verified successfully!'),
                  duration: Duration(seconds: 2),
                ),
              );
            } else {
              throw Exception('Failed to verify storage save');
            }
          } catch (e) {
            print('❌ Error creating/saving UserModel: $e');
            rethrow;
          }
        } else {
          // Handle API error (OTP verification failed)
          final errorMessage = res['Message']?.toString() ?? 'OTP verification failed';
          state = state.copyWith(isVerifyLoading: false);

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(errorMessage),
              backgroundColor: Colors.red,
            ),
          );
        }
      } else {
        state = state.copyWith(isVerifyLoading: false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Invalid response from server'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      print('❌ OTP verification error: $e');
      print('Stack trace: ${e.toString()}');
      state = state.copyWith(isVerifyLoading: false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Verification error: ${e.toString().split('\n').first}'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void  forgotVerifyOtp(context,var otp) async {
    deviceId = await getDeviceId();
    state = state.copyWith(isVerifyLoading: true);

    Map<String, dynamic> body = {
    "Email": state.mobileOtp!.text.toString().trim(),
    "Mobile":"",
    "OTP":otp,
    "ISLogin": 0
    };

    log("body${body.toString()}");
    try {
      final response = await ApiService().post('/api/resident/resloginotpvalidation', body, encrypt: true,);
      final res=  ApiService().decryptData(response.data['encryptedData']!, response.data['iv']);

      if (res['success']) {
        Navigator.push(
            context, MaterialPageRoute(builder: (context) => ChangePassword()));

        Fluttertoast.showToast(
          msg: "Otp verified Successfully",
          toastLength: Toast.LENGTH_SHORT,
          gravity: ToastGravity.SNACKBAR,
          backgroundColor: Colors.black,
          textColor: Colors.white,
          fontSize: 14.0,
        );
        state = state.copyWith(isVerifyLoading: false);
      } else {
        state = state.copyWith(isVerifyLoading: false);
        _showErrorSnackbar(context,res['message']);
      }
    }  catch (e) {
      state = state.copyWith(isVerifyLoading: false);
    }finally{
      state = state.copyWith(isVerifyLoading: false);
    }
  }

  void  updatePassword(context,var password) async {
    state = state.copyWith(isLoading: true);

    Map<String, dynamic> body = {
      "Email": state.userInfo?.email.toString().trim(),
      "Pwd": password.toString().trim(),
    };

    log("body${body.toString()}");
    try {

      dynamic response = await ApiService().put('/api/resident/updatepassword', body);
      final result=  ApiService().decryptData(response.data['encryptedData']!, response.data['iv']);
      log("response${response.toString()}");
      if (result!=null) {
        Navigator.push(context, MaterialPageRoute(builder: (context) => SignIn()));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Password Updated Successfully')),
        );

        state = state.copyWith(isLoading: false);
      } else {
        state = state.copyWith(isLoading: false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(response['message'])));

      }
    }  catch (e) {
      state = state.copyWith(isLoading: false);
    }finally{
      state = state.copyWith(isLoading: false);
    }
  }

  void  resentOtp(WidgetRef ref) async {
    state = state.copyWith(isLoading: true);
    Map<String, dynamic> body = {
      "Email": state.mobileOtp?.text.toString().trim()
    };
    log(body.toString());
    try {
      final response = await ApiService().post('/api/Resident/GenerateOTP', body, encrypt: true,);
      final res=  ApiService().decryptData(response.data['encryptedData']!, response.data['iv']);
      if (res['status']==200) {
        Fluttertoast.showToast(
          msg: res['message'],
          toastLength: Toast.LENGTH_SHORT,
          gravity: ToastGravity.SNACKBAR,
          backgroundColor: Colors.black,
          textColor: Colors.white,
          fontSize: 14.0,
        );
      } else {
        state = state.copyWith(isLoading: false);
      }
    }  catch (e) {
      state = state.copyWith(isLoading: false);
    }finally{
      state = state.copyWith(isLoading: false);
    }
  }

}

final signInProvider = StateNotifierProvider<SignInNotifier, signinState>((ref) {
  return SignInNotifier();
});


class EmailValidator {
  static bool validate(String email) {
    final emailRegex = RegExp(
      r'^[a-zA-Z0-9.]+@[a-zA-Z0-9]+\.[a-zA-Z]+',
    );
    return emailRegex.hasMatch(email);
  }
}