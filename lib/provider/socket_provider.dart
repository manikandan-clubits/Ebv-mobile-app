import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/storage_services.dart';

// Shared socket service for both chat and voice call
class SocketService {
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

  IO.Socket? _socket;
  bool _isInitialized = false;
  bool _isConnecting = false;
  bool _isDisposed = false;
  Timer? _connectionWatchdog; // Monitors connection health
  Timer? _keepAliveTimer; // Sends keep-alive signals
  Timer? _activeConnectionCheck; // Active 1-second check (like React implementation)
  // Registry to persist listeners across socket re-initializations
  final Map<String, List<Function(dynamic)>> _externalListeners = {};

  // Production URL
  static const String _baseUrl = "https://ebv-backend-prod-djd7ehhue7fbc7ff.centralus-01.azurewebsites.net";

  // Dev URL (uncomment to use)
  // static const String _baseUrl =
  //     "https://dev-ebv-backend-ffafgsdhg8chbvcy.southindia-01.azurewebsites.net";

  // Add this - the socket.io path
  static const String _socketPath = "/socket.io";

  // Use HTTP(S) URL, not WebSocket URL
  String get _connectionUrl => _baseUrl;

  final Set<String> _activeComponents = {};
  static const String _componentId = 'voice_call';

  IO.Socket get socket {
    if (_socket == null || !_isInitialized) {
      _initialize();
    }
    return _socket!;
  }

  bool get isConnected => _socket?.connected ?? false;

  void registerComponent(String componentId) {
    _activeComponents.add(componentId);
    log('🔌 Component registered: $componentId');
    ensureConnected();
  }

  void unregisterComponent(String componentId) {
    _activeComponents.remove(componentId);
    log('🔌 Component unregistered: $componentId');

    // Don't disconnect - voice_call should stay registered to keep socket alive
    // The socket should persist for the entire app session
    log('🔌 Note: Socket will remain connected for other components');
  }

  void _initialize() {
    if (_isConnecting) {
      log('🔌 Already connecting, skipping...');
      return;
    }

    if (_isInitialized && _socket != null && _socket!.connected) {
      log('🔌 Socket already initialized and connected');
      return;
    }

    _isConnecting = true;

    // Dispose old socket if exists
    if (_socket != null) {
      log('🔌 Cleaning up old socket...');
      try {
        _socket!.clearListeners();
        _socket!.disconnect();
        _socket!.dispose();
      } catch (e) {
        log('⚠️ Error disposing existing socket: $e');
      }
      _socket = null;
      _isInitialized = false;
    }

    log('🔌 Initializing shared socket service to $_connectionUrl');

    try {
      // Use the HTTP(S) URL, NOT the WebSocket URL
      // Socket.IO client will handle the WebSocket upgrade internally
      // Configuration inspired by React reference implementation
      _socket = IO.io(
        _connectionUrl,
        IO.OptionBuilder()
            .setTransports(['websocket', 'polling']) // Allow fallback to polling if WebSocket fails
            .setReconnectionAttempts(double.infinity) // Try forever (like React: Infinity)
            .setReconnectionDelay(1000) // Start with 1000ms (like React: 1000ms)
            .setReconnectionDelayMax(5000) // Max 5s delay (like React: 5000ms)
            .setRandomizationFactor(0.5) // Add randomization to avoid thundering herd
            .setTimeout(10000) // 10s timeout for connection attempts (like React: 10000ms)
            .setQuery({})
            .setPath(_socketPath)
            .setExtraHeaders({'Origin': _baseUrl})
            .disableAutoConnect() // We'll manage connection manually
            // Keep-alive settings to prevent transport close
            // .setEIO(4) // Use EIO protocol version 4 (latest)
            .build(),
      );

      _setupEventListeners();
      log('✅ Socket service initialized');

      // Connect with a small delay
      Future.delayed(const Duration(milliseconds: 100), () {
        _connect();
      });
    } catch (e) {
      log('❌ Error initializing socket: $e');
      _isConnecting = false;
      _reconnectWithBackoff();
    }
  }

  void _setupEventListeners() {
    if (_socket == null) return;

    // 🎯 Re-attach external listeners to the new socket instance
    if (_externalListeners.isNotEmpty) {
      log('🔄 Re-attaching ${_externalListeners.length} event listeners after reconnection');
      int listenerCount = 0;
      _externalListeners.forEach((event, handlers) {
        for (var handler in handlers) {
          _socket!.on(event, handler);
          listenerCount++;
        }
        log('   ✅ Re-attached ${handlers.length} listeners for event: "$event"');
      });
      log('🔄 Total listeners re-attached: $listenerCount');
    } else {
      log('⚠️ No external listeners to re-attach');
    }

    _socket!.onConnect((_) {
      log('✅ Socket connected successfully! ID: ${_socket!.id}');
      _isInitialized = true;
      _isConnecting = false;
      _reconnectAttempts = 0; // Reset on successful connection
      log('🟢 Socket is stable and ready for communication');

      // Emit registration/authentication if needed
      _emitRegistration();
    });

    _socket!.onDisconnect((reason) {
      log('❌ Socket disconnected: $reason');
      _isInitialized = false;
      
      // Log disconnect reason for debugging
      String reasonStr = reason.toString().toLowerCase();
      if (reasonStr.contains('transport close')) {
        log('⚠️ Transport was closed (normal behavior after inactivity or network change)');
      } else if (reasonStr.contains('ping timeout')) {
        log('⚠️ Ping timeout - server not responding');
      } else if (reasonStr.contains('io server disconnect')) {
        log('⚠️ Server disconnected the client');
      }
      
      // Log listener preservation status
      if (_externalListeners.isNotEmpty) {
        log('✅ Listeners preserved: ${_externalListeners.length} events with listeners will be re-attached');
        _externalListeners.forEach((event, handlers) {
          log('   📌 Event "$event" has ${handlers.length} listeners');
        });
      }
      
      // ALWAYS try to reconnect, regardless of reason
      log('🔄 Initiating immediate reconnection attempt...');
      Future.delayed(const Duration(milliseconds: 50), () {
        _reconnectWithBackoff();
      });
    });

    _socket!.onConnectError((error) {
      log('❌ Socket connection error: $error');
      _isConnecting = false;

      // Handle 503 errors specifically - server might be temporarily unavailable
      if (error.toString().contains('503') || error.toString().contains('service unavailable')) {
        log('⚠️ Server temporarily unavailable (503), retrying with backoff...');
        if (_activeComponents.isNotEmpty) {
          Future.delayed(const Duration(milliseconds: 500), () {
            _reconnectWithBackoff();
          });
        }
      } else if (_socket != null && !_socket!.connected) {
        log('🔄 Connection failed, retrying immediately...');
        Future.delayed(const Duration(milliseconds: 500), () {
          _reconnectWithBackoff();
        });
      }
    });

    _socket!.onError((error) {
      log('❌ Socket error: $error');
    });

    // Add reconnection event listeners
    _socket!.onReconnect((attempt) {
      log('🔄 Socket reconnected after $attempt attempts');
      _isInitialized = true;
      _isConnecting = false;
    });

    _socket!.onReconnectAttempt((attempt) {
      log('🔄 Socket reconnection attempt #$attempt');
    });

    _socket!.onReconnectError((error) {
      log('❌ Socket reconnection error: $error');
      _isConnecting = false;
    });

    _socket!.onReconnectFailed((_) {
      log('❌ Socket reconnection failed');
      _isConnecting = false;

      // Reset attempt counter and try again immediately
      log('🔄 Immediately retrying connection...');
      _reconnectAttempts = 0;
      Future.delayed(const Duration(milliseconds: 100), () {
        _reconnectWithBackoff();
      });
    });

    // Socket.io built-in ping/pong is handled automatically
    // But we add an additional keep-alive mechanism
    // Send a "ping" event every 20 seconds to keep connection alive
    Timer.periodic(const Duration(seconds: 20), (timer) {
      if (!_isDisposed && _socket != null && _socket!.connected) {
        try {
          _socket!.emit('ping', {'timestamp': DateTime.now().millisecondsSinceEpoch});
          log('💓 Keep-alive ping sent to prevent transport close');
        } catch (e) {
          log('⚠️ Error sending keep-alive ping: $e');
        }
      }
    });

    // 🎯 ACTIVE CONNECTION CHECK - Similar to React implementation
    // Check socket connection state every 1 second
    // If disconnected, immediately attempt reconnection
    _activeConnectionCheck?.cancel();
    _activeConnectionCheck = Timer.periodic(const Duration(milliseconds: 1000), (timer) {
      if (_isDisposed) {
        timer.cancel();
        return;
      }

      try {
        if (_socket == null) {
          log('⚠️ Socket is null in active check, initializing...');
          _initialize();
          return;
        }

        if (!_socket!.connected) {
          // Socket is offline - try to reconnect immediately
          log('🔴 Socket offline (active check) → reconnecting immediately...');
          if (!_isConnecting) {
            _reconnectWithBackoff();
          }
        } else {
          // Socket is online - log status periodically (less frequently to avoid spam)
          // Log every 5 checks (5 seconds)
          if (DateTime.now().millisecond % 5000 < 1000) {
            log('🟢 Socket online (active check) → connection stable');
          }
        }
      } catch (e) {
        log('⚠️ Error in active connection check: $e');
      }
    });

    // Listen for server pings and respond with pongs
    _socket!.on('ping', (data) {
      log('🏓 Server sent ping, responding with pong');
      try {
        _socket!.emit('pong', data);
      } catch (e) {
        log('⚠️ Error sending pong: $e');
      }
    });

    _socket!.on('pong', (_) {
      log('🏓 Received pong from server');
    });

    // Health check from server
    _socket!.on('health_check', (_) {
      log('❤️ Health check received from server');
      try {
        _socket!.emit('health_response', {'status': 'healthy', 'timestamp': DateTime.now().millisecondsSinceEpoch});
      } catch (e) {
        log('⚠️ Error sending health response: $e');
      }
    });
  }

  Future<void> _emitRegistration() async {
    try {
      final userData = await StorageServices.read('userInfo');
      if (userData != null && userData['UserId'] != null) {
        final currentUserId = userData['UserId'];
        log('🔐 Registering user with ID: $currentUserId');
        _socket!.emit('register', currentUserId);
      }
    } catch (e) {
      log('⚠️ Error reading user info for registration: $e');
    }
  }

  // Safe reconnection method with exponential backoff
  int _reconnectAttempts = 0;
  final int _maxReconnectDelay = 30000; // 30 seconds max

  void _reconnectWithBackoff() {
    if (_isConnecting) {
      return;
    }

    _reconnectAttempts++;

    // Ultra-aggressive reconnection for stability
    // Don't wait too long between attempts
    int delay;
    if (_reconnectAttempts <= 5) {
      // First 5 attempts: immediate to 1.5s
      delay = 300 * _reconnectAttempts;
    } else if (_reconnectAttempts <= 10) {
      // Next 5 attempts: 2s to 3s
      delay = 1500 + (300 * (_reconnectAttempts - 5));
    } else {
      // After that: 3s max
      delay = 3000;
    }

    log('🔄 Reconnection attempt $_reconnectAttempts in ${delay}ms');

    Future.delayed(Duration(milliseconds: delay), () {
      if (!isConnected && !_isConnecting) {
        _connect();
      }
    });
  }

  void _forceReconnect() {
    _reconnectAttempts = 0;
    _initialize();
  }

  // Disconnect without disposing - used for app lifecycle management
  void disconnect() {
    log('🛑 ========== SOCKET DISCONNECT PROTECTION ==========');
    log('🛑 WARNING: disconnect() called on chat socket');
    log('🛑 BLOCKING: This would break chat functionality');
    log('🛑 ACTION: Request ignored - socket remains connected');
    log('🛑 REASON: Sockets must remain active for entire app lifetime');
    log('🛑 SOLUTION: Use ensureConnected() for recovery instead');
    log('🛑 ========== SOCKET DISCONNECT BLOCKED ==========');
    
    // GUARD: Prevent accidental disconnection
    // Socket must remain connected for chat to work
    if (_socket != null) {
      log('🔒 Chat socket: PROTECTED FROM DISCONNECT');
      // Do NOT call _socket!.disconnect()
      // Do NOT set _isInitialized = false
      return; // Exit early, socket stays connected
    }
  }

  void _forceDisconnect() {
    if (_socket != null) {
      log('🔌 Force disconnecting socket...');
      try {
        _socket!.clearListeners();
        _socket!.disconnect();
        _socket!.dispose();
      } catch (e) {
        log('⚠️ Error force disconnecting socket: $e');
      }
      _socket = null;
      _isInitialized = false;
      _isConnecting = false;
      _reconnectAttempts = 0;
    }
  }

  void _connect() {
    try {
      if (_socket == null) {
        log('❌ Socket is null, cannot connect');
        _isConnecting = false;
        return;
      }

      if (_socket!.connected) {
        log('✅ Socket already connected');
        _isConnecting = false;
        return;
      }

      _isConnecting = true;
      log('🔌 Attempting socket connection (with WebSocket + polling fallback)...');
      _socket!.connect();

      // Set timeout for connection attempt
      Future.delayed(const Duration(seconds: 10), () {
        if (_isConnecting && _socket != null && !_socket!.connected) {
          log('⏰ Connection timeout after 10s - will retry with backoff');
          _isConnecting = false;
          _reconnectWithBackoff();
        }
      });
    } catch (e) {
      log('❌ Error during socket.connect(): $e');
      _isConnecting = false;
      if (_activeComponents.isNotEmpty) {
        Future.delayed(const Duration(milliseconds: 500), () {
          _reconnectWithBackoff();
        });
      }
    }
  }

  void connect() {
    if (_socket == null) {
      _initialize();
    } else if (!_socket!.connected && !_isConnecting) {
      log('🔌 Connecting socket...');
      _connect();
    } else if (_isConnecting) {
      log('🔌 Already connecting...');
    } else {
      log('🔌 Socket already connected');
    }
  }

  Future<void> ensureConnected() async {
    log('🔍 Checking socket connection health...');

    if (_socket == null) {
      log('⚠️ Socket is null, initializing...');
      _initialize();
      // Wait for initialization to complete
      await Future.delayed(const Duration(milliseconds: 1000));
      return;
    }

    if (_socket!.connected) {
      log('✅ Socket is connected');
      // Re-register external listeners if any
      if (_externalListeners.isNotEmpty) {
        log('🔄 Ensuring all external listeners are registered...');
        int alreadyRegistered = 0;
        _externalListeners.forEach((event, handlers) {
          for (var handler in handlers) {
            _socket!.on(event, handler);
            alreadyRegistered++;
          }
        });
        log('🔄 Verified/re-registered $alreadyRegistered listeners');
      }
      return;
    }

    if (_isConnecting) {
      log('🔄 Socket is currently connecting, waiting...');
      // Wait up to 10 seconds for connection
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (_socket!.connected) {
          log('✅ Socket connected during wait');
          return;
        }
      }
      log('⚠️ Socket still not connected after waiting');
      return;
    }

    // Not connected and not connecting - attempt reconnection
    log('⚠️ Socket not connected, triggering reconnection...');
    _connect();
    
    // Wait for connection
    for (int i = 0; i < 10; i++) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (_socket!.connected) {
        log('✅ Socket connected after reconnection');
        // Re-register listeners after successful connection
        if (_externalListeners.isNotEmpty) {
          log('🔄 Re-registering external listeners after reconnection...');
          int reregistered = 0;
          _externalListeners.forEach((event, handlers) {
            for (var handler in handlers) {
              _socket!.on(event, handler);
              reregistered++;
            }
          });
          log('🔄 Re-registered $reregistered listeners');
        }
        return;
      }
    }
    log('⚠️ Still unable to connect');
  }

  void dispose() {
    log('🔌 Disposing socket service...');
    _isDisposed = true;
    _forceDisconnect();
    _externalListeners.clear();
    _activeComponents.clear();
  }

  // Event listeners
  void on(String event, Function(dynamic) handler) {
    // Store listener for persistence across reconnections
    _externalListeners.putIfAbsent(event, () => []).add(handler);

    if (_socket != null) {
      _socket!.on(event, handler);
    } else {
      log('⚠️ Socket null, listener for "$event" queued for next connection');
    }
  }

  void off(String event, [Function(dynamic)? handler]) {
    // Remove from registry
    if (handler != null) {
      _externalListeners[event]?.remove(handler);
    } else {
      _externalListeners.remove(event);
    }

    if (_socket != null) {
      _socket!.off(event, handler);
    }
  }

  // Emit events with error handling and retry logic
  Future<void> emit(String event, [dynamic data]) async {
    log(_socket!.connected ? '✅Before Emit In socketService Socket is connected' : '❌ Socket is disconnected');

       _socket!.emit(event, data);

    log(_socket!.connected ? '✅ After EMit In socketService Socket is connected' : '❌ Socket is disconnected');

       
    // Reset reconnect attempts on successful operation
    // _reconnectAttempts = 0;

    // if (_socket == null) {
    //   log('⚠️ Socket is null, initializing...');
    //   _initialize();
    //   await Future.delayed(const Duration(milliseconds: 1000));
    // }

    // if (_socket != null && _socket!.connected) {
    //   try {
    //     _socket!.emit(event, data);
    //     log('📤 Emitted event: $event');
    //   } catch (e) {
    //     log('❌ Error emitting event "$event": $e');

    //     // Try once more on error
    //     await Future.delayed(const Duration(milliseconds: 500));
    //     if (_socket != null && _socket!.connected) {
    //       try {
    //         _socket!.emit(event, data);
    //         log('📤 Emitted event (retry): $event');
    //       } catch (e2) {
    //         log('❌ Error emitting event "$event" on retry: $e2');
    //       }
    //     }
    //   }
    // } else {
    //   log('⚠️ Cannot emit "$event" - socket not connected');

    //   // Try to reconnect if not connected and there are active components
    //   if (_socket != null &&
    //       !_socket!.connected &&
    //       _activeComponents.isNotEmpty) {
    //     log('🔄 Attempting to reconnect before emitting...');
    //     connect();

    //     // Wait a bit and try again
    //     await Future.delayed(const Duration(seconds: 2));
    //     if (_socket != null && _socket!.connected) {
    //       try {
    //         _socket!.emit(event, data);
    //         log('📤 Emitted event after reconnection: $event');
    //       } catch (e) {
    //         log('❌ Error emitting event "$event" after reconnection: $e');
    //       }
    //     } else {
    //       log('❌ Failed to reconnect, cannot emit "$event"');
    //       // Store for later emission when connected
    //       _queueEvent(event, data);
    //     }
    //   } else if (_activeComponents.isEmpty) {
    //     log('📝 No active components, queuing event "$event" for later');
    //     _queueEvent(event, data);
    //   }
    // }
  }

  // Queue for pending events
  final List<Map<String, dynamic>> _pendingEvents = [];

  void _queueEvent(String event, dynamic data) {
    _pendingEvents.add({
      'event': event,
      'data': data,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    // Keep only recent events (last 50)
    if (_pendingEvents.length > 50) {
      _pendingEvents.removeAt(0);
    }
  }

  void _processPendingEvents() {
    if (_pendingEvents.isNotEmpty && _socket != null && _socket!.connected) {
      log('🔄 Processing ${_pendingEvents.length} pending events');
      for (var pending in List.from(_pendingEvents)) {
        try {
          _socket!.emit(pending['event'], pending['data']);
          _pendingEvents.remove(pending);
          log('📤 Emitted pending event: ${pending['event']}');
        } catch (e) {
          log('❌ Error emitting pending event ${pending['event']}: $e');
        }
      }
    }
  }

  // Add authentication to socket connection
  Future<void> authenticate(String token) async {
    if (_socket != null && _socket!.connected) {
      _socket!.emit('authenticate', {'token': token});
      log('🔐 Sent authentication token');
    } else {
      log('⚠️ Cannot authenticate - socket not connected');
      // Store token for when connection is established
      _queueEvent('authenticate', {'token': token});
    }
  }
}

// ==================== VOICE CALL SPECIFIC SOCKET ====================
// Separate socket instance for voice/video calls
// This ensures voice calls have independent connection management from chat
class VoiceCallSocketService {
  static final VoiceCallSocketService _instance = VoiceCallSocketService._internal();
  factory VoiceCallSocketService() => _instance;
  VoiceCallSocketService._internal();

  IO.Socket? _socket;
  bool _isInitialized = false;
  bool _isConnecting = false;
  bool _isDisposed = false;
  Timer? _keepAliveTimer;
  Timer? _activeConnectionCheck; // Active 1-second check for voice calls
  final Map<String, List<Function(dynamic)>> _externalListeners = {};

  static const String _baseUrl = "https://ebv-backend-prod-djd7ehhue7fbc7ff.centralus-01.azurewebsites.net";
  static const String _socketPath = "/socket.io";

  String get _connectionUrl => _baseUrl;

  IO.Socket get socket {
    if (_socket == null || !_isInitialized) {
      _initialize();
    }
    return _socket!;
  }

  bool get isConnected => _socket?.connected ?? false;

  void _initialize() {
    if (_isConnecting) {
      log('☎️ Voice call socket already connecting, skipping...');
      return;
    }

    if (_isInitialized && _socket != null && _socket!.connected) {
      log('☎️ Voice call socket already initialized and connected');
      return;
    }

    _isConnecting = true;

    // Dispose old socket if exists
    if (_socket != null) {
      log('☎️ Cleaning up old voice call socket...');
      try {
        _socket!.clearListeners();
        _socket!.disconnect();
        _socket!.dispose();
      } catch (e) {
        log('⚠️ Error disposing voice call socket: $e');
      }
      _socket = null;
      _isInitialized = false;
    }

    log('☎️ Initializing separate voice call socket to $_connectionUrl');

    try {
      // Configuration matching React reference + SocketService
      _socket = IO.io(
        _connectionUrl,
        IO.OptionBuilder()
            .setTransports(['websocket', 'polling'])
            .setReconnectionAttempts(double.infinity) // Try forever (like React: Infinity)
            .setReconnectionDelay(1000) // Start with 1000ms (like React: 1000ms)
            .setReconnectionDelayMax(5000) // Max 5s delay (like React: 5000ms)
            .setRandomizationFactor(0.5)
            .setTimeout(10000) // 10s timeout (like React: 10000ms)
            .setQuery({})
            .setPath(_socketPath)
            .setExtraHeaders({'Origin': _baseUrl})
            .disableAutoConnect()
            .build(),
      );

      _setupEventListeners();
      log('✅ Voice call socket initialized');

      // Connect with a small delay
      Future.delayed(const Duration(milliseconds: 100), () {
        _connect();
      });
    } catch (e) {
      log('❌ Error initializing voice call socket: $e');
      _isConnecting = false;
      _reconnectWithBackoff();
    }
  }

  void _setupEventListeners() {
    if (_socket == null) return;

    // Re-attach external listeners
    if (_externalListeners.isNotEmpty) {
      log('☎️ Re-attaching ${_externalListeners.length} voice call event listeners');
      int listenerCount = 0;
      _externalListeners.forEach((event, handlers) {
        for (var handler in handlers) {
          _socket!.on(event, handler);
          listenerCount++;
        }
        log('   ✅ Re-attached ${handlers.length} listeners for event: "$event"');
      });
      log('☎️ Total voice call listeners re-attached: $listenerCount');
    }

    _socket!.onConnect((_) {
      log('✅ Voice call socket connected! ID: ${_socket!.id}');
      _isInitialized = true;
      _isConnecting = false;
      log('🟢 Voice call socket is stable and ready');
      _emitRegistration();
    });

    _socket!.onDisconnect((reason) {
      log('❌ Voice call socket disconnected: $reason');
      _isInitialized = false;

      if (_externalListeners.isNotEmpty) {
        log('✅ Voice call listeners preserved: ${_externalListeners.length} events');
      }

      log('☎️ Initiating voice call socket reconnection...');
      Future.delayed(const Duration(milliseconds: 50), () {
        _reconnectWithBackoff();
      });
    });

    _socket!.onReconnect((_) {
      log('✅ Voice call socket reconnected');
      _isInitialized = true;
    });

    _socket!.onError((error) {
      log('❌ Voice call socket error: $error');
    });

    // Keep-alive ping for voice call socket
    _keepAliveTimer?.cancel();
    _keepAliveTimer = Timer.periodic(const Duration(seconds: 25), (timer) {
      if (!_isDisposed && _socket != null && _socket!.connected) {
        try {
          _socket!.emit('ping', {'timestamp': DateTime.now().millisecondsSinceEpoch});
          log('💓 Voice call socket keep-alive ping');
        } catch (e) {
          log('⚠️ Error sending voice call keep-alive: $e');
        }
      }
    });

    // 🎯 ACTIVE CONNECTION CHECK for Voice Call Socket (React-style)
    // Check every 1 second - if disconnected, immediately reconnect
    _activeConnectionCheck?.cancel();
    _activeConnectionCheck = Timer.periodic(const Duration(milliseconds: 1000), (timer) {
      if (_isDisposed) {
        timer.cancel();
        return;
      }

      try {
        if (_socket == null) {
          log('⚠️ Voice call socket is null in active check, initializing...');
          _initialize();
          return;
        }

        if (!_socket!.connected) {
          // Voice call socket offline - reconnect immediately
          log('🔴 Voice call socket offline (active check) → reconnecting immediately...');
          if (!_isConnecting) {
            _reconnectWithBackoff();
          }
        } else {
          // Voice call socket online - status check (log less frequently)
          if (DateTime.now().millisecond % 5000 < 1000) {
            log('🟢 Voice call socket online (active check) → connection stable');
          }
        }
      } catch (e) {
        log('⚠️ Error in voice call active connection check: $e');
      }
    });
  }

  Future<void> _emitRegistration() async {
    try {
      final userData = await StorageServices.read('userInfo');
      if (userData != null && userData['UserId'] != null) {
        final currentUserId = userData['UserId'];
        log('🔐 Registering user for voice calls: $currentUserId');
        _socket!.emit('register', currentUserId);
      }
    } catch (e) {
      log('⚠️ Error registering voice call user: $e');
    }
  }

  int _reconnectAttempts = 0;
  final int _maxReconnectDelay = 30000;

  void _reconnectWithBackoff() {
    if (_isConnecting) return;

    _reconnectAttempts++;

    int delay;
    if (_reconnectAttempts <= 5) {
      delay = 300 * _reconnectAttempts;
    } else if (_reconnectAttempts <= 10) {
      delay = 1500 + (300 * (_reconnectAttempts - 5));
    } else {
      delay = 3000;
    }

    log('☎️ Voice call socket reconnection attempt $_reconnectAttempts in ${delay}ms');

    Future.delayed(Duration(milliseconds: delay), () {
      if (!isConnected && !_isConnecting) {
        _connect();
      }
    });
  }

  void _connect() {
    try {
      if (_socket == null) {
        log('❌ Voice call socket is null');
        _isConnecting = false;
        return;
      }

      if (_socket!.connected) {
        log('✅ Voice call socket already connected');
        _isConnecting = false;
        return;
      }

      _isConnecting = true;
      log('☎️ Attempting voice call socket connection...');
      _socket!.connect();

      Future.delayed(const Duration(seconds: 10), () {
        if (_isConnecting && _socket != null && !_socket!.connected) {
          log('⏰ Voice call socket connection timeout');
          _isConnecting = false;
          _reconnectWithBackoff();
        }
      });
    } catch (e) {
      log('❌ Error connecting voice call socket: $e');
      _isConnecting = false;
      _reconnectWithBackoff();
    }
  }

  Future<void> ensureConnected() async {
    log('☎️ Checking voice call socket connection...');

    if (_socket == null) {
      log('⚠️ Voice call socket is null, initializing...');
      _initialize();
      await Future.delayed(const Duration(milliseconds: 1000));
      return;
    }

    if (_socket!.connected) {
      log('✅ Voice call socket is connected');
      // Re-register listeners
      if (_externalListeners.isNotEmpty) {
        int registered = 0;
        _externalListeners.forEach((event, handlers) {
          for (var handler in handlers) {
            _socket!.on(event, handler);
            registered++;
          }
        });
        log('☎️ Verified $registered voice call listeners');
      }
      return;
    }

    if (_isConnecting) {
      log('🔄 Voice call socket is connecting, waiting...');
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (_socket!.connected) {
          log('✅ Voice call socket connected during wait');
          return;
        }
      }
      log('⚠️ Voice call socket still not connected');
      return;
    }

    log('⚠️ Voice call socket not connected, triggering reconnection...');
    _connect();

    for (int i = 0; i < 10; i++) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (_socket!.connected) {
        log('✅ Voice call socket connected after reconnection');
        if (_externalListeners.isNotEmpty) {
          int reregistered = 0;
          _externalListeners.forEach((event, handlers) {
            for (var handler in handlers) {
              _socket!.on(event, handler);
              reregistered++;
            }
          });
          log('☎️ Re-registered $reregistered voice call listeners');
        }
        return;
      }
    }
    log('⚠️ Unable to connect voice call socket');
  }

  void on(String event, Function(dynamic) handler) {
    _externalListeners.putIfAbsent(event, () => []).add(handler);
    if (_socket != null) {
      _socket!.on(event, handler);
    }
  }

  void off(String event, [Function(dynamic)? handler]) {
    if (handler != null) {
      _externalListeners[event]?.remove(handler);
    } else {
      _externalListeners.remove(event);
    }

    if (_socket != null) {
      _socket!.off(event, handler);
    }
  }

  Future<void> emit(String event, [dynamic data]) async {
    if (_socket != null && _socket!.connected) {
      _socket!.emit(event, data);
    } else {
      log('⚠️ Voice call socket not connected, cannot emit event: $event');
    }
  }

  void connect() {
    _initialize();
  }

  void disconnect() {
    log('🛑 ========== VOICE SOCKET DISCONNECT PROTECTION ==========');
    log('🛑 WARNING: disconnect() called on voice call socket');
    log('🛑 BLOCKING: This would break incoming call detection');
    log('🛑 ACTION: Request ignored - socket remains connected');
    log('🛑 REASON: Voice socket must stay connected for incoming calls');
    log('🛑 SOLUTION: Use ensureConnected() for recovery instead');
    log('🛑 ========== VOICE SOCKET DISCONNECT BLOCKED ==========');
    
    // GUARD: Prevent accidental disconnection
    // Socket must remain connected for incoming calls
    if (_socket != null) {
      log('🔒 Voice socket: PROTECTED FROM DISCONNECT');
      // Do NOT call _socket!.disconnect()
      // Do NOT set _isInitialized = false
      return; // Exit early, socket stays connected
    }
  }

  void dispose() {
    log('☎️ Disposing voice call socket service...');
    _isDisposed = true;
    _keepAliveTimer?.cancel();
    try {
      _socket?.clearListeners();
      _socket?.disconnect();
      _socket?.dispose();
    } catch (e) {
      log('⚠️ Error disposing voice call socket: $e');
    }
    _socket = null;
    _externalListeners.clear();
  }
}

// Provider for the separate voice call socket
final voiceCallSocketProvider = Provider<VoiceCallSocketService>((ref) {
  final service = VoiceCallSocketService();

  ref.onDispose(() {
    log('☎️ Voice call socket provider disposed');
  });

  return service;
});

// Provider for the shared socket service
final socketServiceProvider = Provider<SocketService>((ref) {
  final service = SocketService();

  // Cleanup when provider is disposed
  ref.onDispose(() {
    log('🔌 Socket service provider disposed');
    // We don't dispose the singleton here since it might be used elsewhere
    // The singleton will manage its own lifecycle based on active components
  });

  return service;
});
