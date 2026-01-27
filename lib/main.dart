import 'package:ebv/provider/auth_provider.dart';
import 'package:ebv/provider/socket_provider.dart';
import 'package:ebv/provider/voice_call_provider.dart';
import 'package:ebv/screens/appointments/appointments.dart';
import 'package:ebv/screens/chats/combined_chat.dart';
import 'package:ebv/screens/dashboard/dashboard.dart';
import 'package:ebv/screens/home/home.dart';
import 'package:ebv/screens/auth/email_login.dart';
import 'package:ebv/screens/patient/eligibility_patients.dart';
import 'package:ebv/screens/splash_screen.dart';
import 'package:ebv/screens/voip/voice_call_screen.dart';
import 'package:ebv/services/app_env.dart';
import 'package:ebv/services/notification_service.dart';
import 'package:ebv/widgets/voice_call_overlay.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:io';

Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();

  if (message.data['type'] == 'incoming_call') {
    await NotificationService().showIncomingCallNotification(
      callerName: message.data['callerName'] ?? 'Unknown',
      callerId: message.data['callerId'] ?? '0',
      isVideo:
          message.data['isVideo'] == 'true' || message.data['isVideo'] == true,
      additionalData: message.data,
    );
  } else {
    await NotificationService().showNotification(message);
  }
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppEnv.setEnvironment(Environment.dev);
  await Firebase.initializeApp(
    options: Platform.isAndroid
        ? const FirebaseOptions(
            apiKey: 'AIzaSyAkph2bSUTQ_H6XeIMlu_zhoQhDXSHcBiY',
            appId: '1:856535711230:android:f718effaf8a3d8510b14af',
            messagingSenderId: '856535711230',
            projectId: 'ebvproject-47269',
          )
        : null,
  );

  await NotificationService().initialize();
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  runApp(ProviderScope(child: const MyApp()));
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({Key? key}) : super(key: key);

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    // Add observer to ensure socket maintains connection across app lifecycle
    WidgetsBinding.instance.addObserver(this);
    _initializeApp();
  }

  @override
  void dispose() {
    // Remove the observer when the widget is disposed
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    // Get the socket service
    final socketService = ref.read(socketServiceProvider);

    switch (state) {
      case AppLifecycleState.resumed:
        // App is in the foreground - ensure socket is connected
        print('📱 App resumed - Ensuring socket connection...');
        socketService.ensureConnected();
        break;

      case AppLifecycleState.paused:
        // App is in the background - socket stays connected
        print('📱 App paused - Socket remains connected');
        break;

      case AppLifecycleState.detached:
        // App is being terminated by OS
        print('📱 App detached');
        break;

      case AppLifecycleState.inactive:
        print('📱 App inactive - Socket remains connected');
        break;

      case AppLifecycleState.hidden:
        print('📱 App hidden - Socket remains connected');
        break;
    }
  }

  Future<void> _initializeApp() async {
    try {
      await NotificationService().setupFirebaseMessaging();
      await ref.read(authStateProvider.notifier).initializeAuth(context);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        NotificationService.markAppReady();
        // Connect socket when app is ready
        final socketService = ref.read(socketServiceProvider);
        socketService.connect();
      });
      _setupNotificationListeners();
    } catch (error) {
      print("Initialization error: $error");
    }
  }

  void _setupNotificationListeners() {
    FirebaseMessaging.instance.getInitialMessage().then((message) {});
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    if (authState.isLoading) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: const SplashScreen(),
      );
    }

    return MaterialApp(
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'DentiVerify',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: _buildHomeScreen(authState),
      // Define your routes
      routes: {
        '/home': (context) => const Home(),
        '/appointment': (context) => const Appointments(),
        '/patient-eligibility': (context) => const PatientsEligibility(),
        '/Dashboard': (context) => const Dashboard(),
        '/SignIn': (context) => const SignIn(),
        '/Chat': (context) => const CombinedChatScreen(),
        '/voice-call': (context) => const VoiceCallScreen(),
      },
    );
  }

  Widget _buildHomeScreen(AuthState authState) {
    if (authState.userInfo != null && authState.isTokenVerified) {
      return Consumer(
        builder: (context, ref, child) {
          // Initialize voice call provider early
          final voiceCallNotifier = ref.read(voiceCallProvider.notifier);

          // Debug: Print initialization status
          WidgetsBinding.instance.addPostFrameCallback((_) {
            voiceCallNotifier.initialize();
          });

          return VoiceCallOverlayManager(
            child: const Home(),
          );
        },
      );
    }
    return const SignIn();
  }
}
