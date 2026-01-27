import 'dart:developer';

import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../main.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  // Track if app is initialized
  static bool _isAppInitialized = false;
  static final List<Map<String, dynamic>> _pendingNotifications = [];

  // 🔒 Track navigation to prevent duplicates
  static bool _isNavigating = false;
  static String? _lastNavigatedChatId;
  static DateTime? _lastNavigationTime;

  Future<void> initialize() async {
    const AndroidInitializationSettings androidInitializationSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const InitializationSettings initializationSettings =
        InitializationSettings(android: androidInitializationSettings);

    await _flutterLocalNotificationsPlugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        _handleLocalNotificationTap(response.payload);
      },
    );

    await _createNotificationChannel();
  }

  Future<void> _createNotificationChannel() async {
    // Regular message channel
    const AndroidNotificationChannel messageChannel =
        AndroidNotificationChannel(
      'high_importance_channel',
      'High Importance Notifications',
      description: 'This channel is used for important notifications.',
      importance: Importance.high,
    );

    // Voice call channel - highest priority for incoming calls
    const AndroidNotificationChannel callChannel = AndroidNotificationChannel(
      'voice_call_channel',
      'Voice Calls',
      description: 'This channel is used for incoming voice calls.',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      enableLights: true,
      showBadge: true,
    );

    final plugin =
        _flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    await plugin?.createNotificationChannel(messageChannel);
    await plugin?.createNotificationChannel(callChannel);

    print('✅ Notification channels created (messages + calls)');
  }

  void handleNotification(RemoteMessage message,
      {bool fromBackground = false}) {
    print("\n🔍 ===== NOTIFICATION DETAILS ===== ");
    print("📢 Title: ${message.notification?.title}");
    print("📝 Body: ${message.notification?.body}");
    print("🆔 Message ID: ${message.messageId}");
    print("🆔 Message ID: ${message?.data.values}");

    // ================= CRITICAL: Extract chatId =================
    // Your chatId is in: message.data['notification']['chatId']

    String? chatId;
    String? screenData;

    // Print ALL data for debugging
    print("\n📊 Full data payload:");
    message.data.forEach((key, value) {
      print("  $key: ${value.toString()}...");
    });

    // Method 1: Direct extraction (if notification is a JSON string)
    if (message.data.containsKey('notification')) {
      final notificationStr = message.data['notification'].toString();
      print("\n🔧 Parsing notification string: $notificationStr");

      try {
        // Try to parse as JSON
        final notificationMap = json.decode(notificationStr);
        chatId = notificationMap['chatId']?.toString();
        print("✅ Found chatId from JSON parsing: $chatId");
      } catch (e) {
        print("⚠️ Could not parse as JSON, trying different approach...");

        // Method 2: Manual extraction from string
        if (notificationStr.contains('"chatId":')) {
          final match = RegExp(r'"chatId":(\d+)').firstMatch(notificationStr);
          if (match != null) {
            chatId = match.group(1);
            print("✅ Found chatId via regex: $chatId");
          }
        }
      }
    }

    // Method 3: Check flutterRoute for screenData
    if (message.data.containsKey('flutterRoute')) {
      final flutterRouteStr = message.data['flutterRoute'].toString();
      try {
        final flutterRouteMap = json.decode(flutterRouteStr);
        screenData = flutterRouteMap['screenData']?.toString();
        print("✅ Found screenData: $screenData");
      } catch (e) {
        print("⚠️ Could not parse flutterRoute");
      }
    }

    // If still no chatId, try direct keys
    if (chatId == null && message.data.containsKey('chatId')) {
      chatId = message.data['chatId'].toString();
      print("✅ Found chatId from direct key: $chatId");
    }

    // ================= PROCESS THE NOTIFICATION =================
    if (chatId != null) {
      print("\n🎯 FINAL RESULT:");
      print("   Chat ID: $chatId");
      print("   Screen Data: $screenData");
      print("   From Background: $fromBackground");

      // Handle navigation or UI update
      if (fromBackground) {
        // navigateToChatScreen(int.parse(chatId), screenData);
      } else {
        // showInAppNotification(int.parse(chatId), message);
      }
    } else {
      print("\n❌ ERROR: Could not extract chatId!");
      print("   Please check your Node.js payload structure");

      // Emergency fallback: try to extract from raw data
      print("\n🆘 EMERGENCY DEBUG - Raw data types:");
      message.data.forEach((key, value) {
        print("   $key: ${value.runtimeType}");
      });
    }
  }

  Future<void> showNotification(RemoteMessage message) async {
    final int notificationId =
        DateTime.now().millisecondsSinceEpoch.remainder(100000);
    log("Remotemessage${message.toMap().toString()}");

    handleNotification(message);

    // 🔒 Extract chatId to check if user is viewing this chat
    // ChatId is directly in message.data (with capital C)
    String? chatId;

    // Method 1: Direct extraction from data (most common)
    if (message.data.containsKey('ChatId')) {
      chatId = message.data['ChatId']?.toString();
      log('✅ Found ChatId from direct key: $chatId');
    } else if (message.data.containsKey('chatId')) {
      chatId = message.data['chatId']?.toString();
      log('✅ Found chatId from direct key: $chatId');
    }

    // Method 2: Try nested notification string (fallback)
    if (chatId == null && message.data.containsKey('notification')) {
      try {
        final notifStr = message.data['notification'].toString();
        final notifMap = json.decode(notifStr);
        chatId =
            notifMap['chatId']?.toString() ?? notifMap['ChatId']?.toString();
        log('✅ Found chatId from notification JSON: $chatId');
      } catch (e) {
        // Regex fallback
        final notifStr = message.data['notification'].toString();
        final match = RegExp(r'"[Cc]hatId":(\d+)').firstMatch(notifStr);
        if (match != null) {
          chatId = match.group(1);
          log('✅ Found chatId from regex: $chatId');
        }
      }
    }

    log('🎯 Final extracted chatId: $chatId');

    // 🔒 Check if user is currently viewing this chat
    if (chatId != null && _isViewingChat(chatId)) {
      log('👁️ User is currently viewing chat $chatId, skipping notification');
      return;
    }

    const AndroidNotificationDetails androidPlatformChannelSpecifics =
        AndroidNotificationDetails(
      'high_importance_channel',
      'High Importance Notifications',
      channelDescription: 'This channel is used for important notifications.',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      playSound: true,
      // Enable tap action
      enableLights: true,
      color: Colors.blue,
    );

    const NotificationDetails platformChannelSpecifics =
        NotificationDetails(android: androidPlatformChannelSpecifics);

    try {
      // Store both notification data and message data
      final payload = json.encode({
        'title': message.notification?.title,
        'body': message.notification?.body,
        'data': message.data,
      });

      await _flutterLocalNotificationsPlugin.show(
        notificationId,
        message.notification?.title ?? "Notification",
        message.notification?.body ?? "New message",
        // "",
        platformChannelSpecifics,
        payload: payload,
      );
      print('📱 Notification shown: ${message.notification?.title}');
    } catch (e) {
      print('Error showing notification: $e');
    }
  }

  /// Show incoming call notification (high priority, full-screen)
  /// This is called when app is closed/background and a call comes in via FCM
  Future<void> showIncomingCallNotification({
    required String callerName,
    required String callerId,
    required bool isVideo,
    Map<String, dynamic>? additionalData,
  }) async {
    final int notificationId =
        DateTime.now().millisecondsSinceEpoch.remainder(100000);

    print('📞 Showing incoming call notification from $callerName');

    // Android notification with full-screen intent
    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      'voice_call_channel',
      'Voice Calls',
      channelDescription: 'This channel is used for incoming voice calls.',
      importance: Importance.max,
      priority: Priority.max,
      showWhen: true,
      playSound: true,
      enableLights: true,
      enableVibration: true,
      fullScreenIntent: true, // Show as full-screen when locked
      category: AndroidNotificationCategory.call,
      ongoing: true, // Can't be dismissed by swipe
      autoCancel: false,
      color: const Color(0xFF2196F3),
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
    );

    final NotificationDetails platformChannelSpecifics =
        NotificationDetails(android: androidDetails);

    try {
      final payload = json.encode({
        'type': 'incoming_call',
        'callerId': callerId,
        'callerName': callerName,
        'isVideo': isVideo,
        ...?additionalData,
      });

      await _flutterLocalNotificationsPlugin.show(
        notificationId,
        '${isVideo ? 'Video' : 'Voice'} Call',
        'Incoming ${isVideo ? 'video' : 'voice'} call from $callerName',
        platformChannelSpecifics,
        payload: payload,
      );

      print('✅ Incoming call notification shown');
    } catch (e) {
      print('❌ Error showing call notification: $e');
    }
  }

  // 🔒 Static callback to check if user is viewing a specific chat
  static bool Function(String chatId)? _isViewingChatCallback;

  static void setIsViewingChatCallback(bool Function(String chatId) callback) {
    _isViewingChatCallback = callback;
  }

  static bool _isViewingChat(String chatId) {
    if (_isViewingChatCallback != null) {
      return _isViewingChatCallback!(chatId);
    }
    return false;
  }

  // Mark app as ready for navigation
  static void markAppReady() {
    _isAppInitialized = true;
    _processPendingNotifications();
    print('✅ App is ready for notification navigation');
  }

  // Process queued notifications
  static void _processPendingNotifications() {
    if (!_isAppInitialized || _pendingNotifications.isEmpty) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final notification in _pendingNotifications) {
        _executeNavigation(notification);
      }
      _pendingNotifications.clear();
    });
  }

  // Add pending notification to queue
  static void _addToPendingQueue(Map<String, dynamic> data) {
    _pendingNotifications.add(data);
    if (_isAppInitialized) {
      _processPendingNotifications();
    }
  }

  // Handle local notification tap (from flutter_local_notifications)
  void _handleLocalNotificationTap(String? payload) {
    print('🔔 Local notification tapped: $payload');

    if (payload == null) {
      _executeNavigation({'title': 'Notification'});
      return;
    }

    try {
      final data = json.decode(payload) as Map<String, dynamic>;
      print('📋 Parsed payload: $data');

      final navigationData = {
        'title': data['title'],
        'body': data['body'],
        'data': data['data'] ?? {},
      };

      if (_isAppInitialized) {
        _executeNavigation(navigationData);
      } else {
        _addToPendingQueue(navigationData);
      }
    } catch (e) {
      print('❌ Error parsing payload: $e');
      if (_isAppInitialized) {
        _executeNavigation({'title': 'Notification'});
      } else {
        _addToPendingQueue({'title': 'Notification'});
      }
    }
  }

  // Execute navigation (safe method)
  static void _executeNavigation(Map<String, dynamic> data) {
    try {
      print('🚀 Attempting navigation with data: $data');

      // 🔒 Prevent duplicate navigation
      if (_isNavigating) {
        print('⏸️ Navigation already in progress, skipping...');
        return;
      }

      // Check if navigator is ready
      if (navigatorKey.currentState?.context == null) {
        print('⏳ Navigator not ready, re-queuing...');
        _addToPendingQueue(data);
        return;
      }

      final title = (data['title'] ?? '').toString();
      final body = data['body']?.toString();
      var extraData = Map<String, dynamic>.from(data['data'] ?? {});

      // Extract ChatId - it's directly in the data payload
      if (!extraData.containsKey('ChatId') &&
          !extraData.containsKey('chatId')) {
        // Check inside 'notification' string if present (fallback)
        if (extraData.containsKey('notification')) {
          try {
            final notifStr = extraData['notification'].toString();
            final notifMap = json.decode(notifStr);
            if (notifMap['chatId'] != null) {
              extraData['ChatId'] = notifMap['chatId'];
            } else if (notifMap['ChatId'] != null) {
              extraData['ChatId'] = notifMap['ChatId'];
            }
          } catch (e) {
            // Regex fallback
            final notifStr = extraData['notification'].toString();
            final match = RegExp(r'"[Cc]hatId":(\d+)').firstMatch(notifStr);
            if (match != null) {
              extraData['ChatId'] = match.group(1);
            }
          }
        }
      }

      // Normalize chatId to ChatId (capital C)
      if (extraData.containsKey('chatId') && !extraData.containsKey('ChatId')) {
        extraData['ChatId'] = extraData['chatId'];
      }

      print('🎯 Navigation title: $title');
      print('🎯 Extracted ChatId: ${extraData['ChatId']}');

      // Build arguments
      final arguments = {
        'fromNotification': true,
        'title': title,
        'body': body,
        ...extraData,
      };

      // Check current route to avoid duplicates
      final currentRoute =
          ModalRoute.of(navigatorKey.currentState!.context)?.settings.name;
      print('📍 Current route: $currentRoute');

      // Determine target route
      String targetRoute = '/home';
      bool shouldNavigate = true;

      if (title.toLowerCase().contains('appointment alert')) {
        targetRoute = '/appointment';
        if (currentRoute == '/appointment') {
          print('⏭️ Already on appointment screen');
          shouldNavigate = false;
        }
      } else if (extraData['type'] == 'incoming_call') {
        // Handle incoming call navigation
        targetRoute = '/voice-call';
        // Ensure we navigate even if already there to refresh state/show call
        shouldNavigate = true;
        print('📞 Navigating to voice call screen from notification');
      } else if (title.toLowerCase().contains('eligibility verification')) {
        targetRoute = '/patient-eligibility';
        if (currentRoute == '/patient-eligibility') {
          print('⏭️ Already on eligibility screen');
          shouldNavigate = false;
        }
      } else if (title.toLowerCase().contains('dashboard')) {
        targetRoute = '/Dashboard';
        if (currentRoute == '/Dashboard') {
          print('⏭️ Already on Dashboard screen');
          shouldNavigate = false;
        }
      } else if (title.toLowerCase().trim().contains('unread messages') ||
          title.toLowerCase().trim().contains('new message') ||
          title.toLowerCase().trim().contains('chat')) {
        targetRoute = '/Chat';

        // Inject Mock Chat ID if missing (User Request)
        if (!arguments.containsKey('ChatId')) {
          print("⚠️ chatId missing in payload, injecting MOCK chatId: 5487");
          arguments['ChatId'] = data['ChatId'];
        }

        // 🔒 Check if we recently navigated to this chat
        final chatId = arguments['ChatId']?.toString();
        if (chatId != null &&
            _lastNavigatedChatId == chatId &&
            _lastNavigationTime != null &&
            DateTime.now().difference(_lastNavigationTime!) <
                Duration(seconds: 2)) {
          print(
              '⏭️ Recently navigated to this chat, skipping duplicate navigation');
          shouldNavigate = false;
        }

        // Always navigate to chat to allow CombinedChatScreen to handle the specific chat navigation
        // even if we are already on /Chat (because we might need to push a specific chat)
        if (currentRoute == '/Chat') {
          // If we are already on CombinedChat, we might need to trigger the check manually
          // But pushing it again is the easiest way to trigger initState/check
          shouldNavigate = true;
        }
      }

      if (shouldNavigate) {
        _isNavigating = true;
        _lastNavigatedChatId = arguments['ChatId']?.toString();
        _lastNavigationTime = DateTime.now();

        Future.delayed(const Duration(milliseconds: 300), () {
          if (targetRoute == '/home') {
            navigatorKey.currentState?.pushNamedAndRemoveUntil(
              targetRoute,
              (route) => false,
              arguments: arguments,
            );
          } else {
            navigatorKey.currentState?.pushNamed(
              targetRoute,
              arguments: arguments,
            );
          }

          // Reset navigation flag after a delay
          Future.delayed(const Duration(milliseconds: 500), () {
            _isNavigating = false;
          });
        });
      }
    } catch (e) {
      _isNavigating = false;
      if (navigatorKey.currentState?.context != null) {
        Future.delayed(const Duration(milliseconds: 500), () {
          navigatorKey.currentState?.pushNamedAndRemoveUntil(
            '/home',
            (route) => false,
            arguments: {'fromNotification': true},
          );
        });
      }
    }
  }

  Future<void> setupFirebaseMessaging() async {
    final messaging = FirebaseMessaging.instance;

    // Request permissions
    await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      if (message.data['type'] == 'incoming_call') {
        showIncomingCallNotification(
          callerName: message.data['callerName'] ?? 'Unknown',
          callerId: message.data['callerId'] ?? '0',
          isVideo: message.data['isVideo'] == 'true' ||
              message.data['isVideo'] == true,
          additionalData: message.data,
        );
      } else {
        showNotification(message);
      }
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      final navigationData = {
        'title': message.notification?.title,
        'body': message.notification?.body,
        'data': message.data,
      };

      if (_isAppInitialized) {
        _executeNavigation(navigationData);
      } else {
        _addToPendingQueue(navigationData);
      }
    });

    // Handle initial message when app is opened from terminated state
    FirebaseMessaging.instance
        .getInitialMessage()
        .then((RemoteMessage? message) {
      if (message != null) {
        final navigationData = {
          'title': message.notification?.title,
          'body': message.notification?.body,
          'data': message.data,
        };

        // Wait a bit for app to initialize
        Future.delayed(const Duration(seconds: 1), () {
          if (_isAppInitialized) {
            _executeNavigation(navigationData);
          } else {
            _addToPendingQueue(navigationData);
          }
        });
      }
    });
  }

  // Public method to trigger navigation (for testing)
  static void testNavigation(String title) {
    _executeNavigation({'title': title});
  }
}
