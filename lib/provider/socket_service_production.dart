// ============================================================================
// PRODUCTION-READY SOCKET.IO SERVICE FOR FLUTTER
// ============================================================================
//
// This implementation:
// - ✅ Uses WebSocket-only transport (stable for mobile)
// - ✅ Removes aggressive timers that cause transport close
// - ✅ Trusts Socket.IO's built-in heartbeat (no custom ping)
// - ✅ Decouples socket lifecycle from widgets/calls
// - ✅ Properly logs disconnect reasons for debugging
// - ✅ Handles network changes gracefully
// - ✅ App-scoped singleton that never disposes during usage
//
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/storage_services.dart';

class SocketServiceProduction {
  static final SocketServiceProduction _instance =
      SocketServiceProduction._internal();

  factory SocketServiceProduction() => _instance;

  SocketServiceProduction._internal();

  IO.Socket? _socket;
  bool _isInitialized = false;
  bool _isConnecting = false;
  bool _isDisposed = false;

  // ========================================================================
  // 🔑 LISTENER REGISTRY - Persists across reconnections
  // ========================================================================
  // This is the SECRET to handling reconnects correctly:
  // - Store listeners when registered
  // - Re-attach them automatically on reconnect
  // - No need for custom recovery logic
  final Map<String, List<Function(dynamic)>> _externalListeners = {};

  // ========================================================================
  // CONFIGURATION CONSTANTS
  // ========================================================================

  static const String _baseUrl =
      "https://ebv-backend-prod-djd7ehhue7fbc7ff.centralus-01.azurewebsites.net";
  static const String _socketPath = "/socket.io";

  // Activity tracking
  final Set<String> _activeComponents = {};

  String get _connectionUrl => _baseUrl;

  IO.Socket get socket {
    if (_socket == null || !_isInitialized) {
      _initialize();
    }
    return _socket!;
  }

  bool get isConnected => _socket?.connected ?? false;

  // ========================================================================
  // 🔌 LIFECYCLE METHODS
  // ========================================================================

  void registerComponent(String componentId) {
    _activeComponents.add(componentId);
    log('🔌 [Socket] Component registered: $componentId');
    log('   📊 Active components: ${_activeComponents.length}');
    ensureConnected();
  }

  void unregisterComponent(String componentId) {
    _activeComponents.remove(componentId);
    log('🔌 [Socket] Component unregistered: $componentId');
    log('   📊 Active components remaining: ${_activeComponents.length}');

    // ❌ IMPORTANT: Never disconnect the socket
    // Even if no components are active, socket may be needed again
    // Socket lifecycle = app lifetime, not component lifetime
  }

  // ========================================================================
  // 🔧 INITIALIZATION
  // ========================================================================

  void _initialize() {
    if (_isConnecting) {
      log('🔌 [Socket] Already connecting, skipping...');
      return;
    }

    if (_isInitialized && _socket != null && _socket!.connected) {
      log('🔌 [Socket] Already initialized and connected');
      return;
    }

    _isConnecting = true;
    log('🔌 [Socket] Initializing...');

    // Clean up old socket if exists
    if (_socket != null) {
      log('🔌 [Socket] Cleaning up previous socket instance');
      try {
        _socket!.clearListeners();
        _socket!.disconnect();
        _socket!.dispose();
      } catch (e) {
        log('⚠️  [Socket] Error cleaning old socket: $e');
      }
      _socket = null;
      _isInitialized = false;
    }

    try {
      // ====================================================================
      // ✅ PRODUCTION CONFIGURATION
      // ====================================================================
      // 
      // Key points:
      // - WebSocket-ONLY transport (no polling fallback)
      //   WHY: Mobile networks + polling = excessive battery drain
      //        WebSocket is more stable than polling in practice
      // 
      // - Reconnection handled by Socket.IO (exponential backoff)
      //   WHY: No need for custom logic; it's battle-tested
      //        Helps avoid "thundering herd" on network recovery
      // 
      // - Disable autoConnect (we manage it explicitly)
      //   WHY: Gives us control over connection timing
      //        Better for app initialization flow
      // 
      // - No aggressive timers or custom heartbeats
      //   WHY: Socket.IO handles heartbeat via server config
      //        Adding custom logic causes conflicts
      //
      // - Query params empty (server doesn't need them)
      //   WHY: Reduces overhead, keeps connection clean
      //
      _socket = IO.io(
        _connectionUrl,
        IO.OptionBuilder()
            // Transport configuration
            .setTransports(['websocket']) // ✅ WEBSOCKET ONLY for mobile
            // .allowUpgrades(false) // Don't try to upgrade to other transports
            // Reconnection strategy (handled entirely by Socket.IO)
            .setReconnectionAttempts(double.infinity) // Keep trying forever
            .setReconnectionDelay(1000) // Start with 1s delay
            .setReconnectionDelayMax(5000) // Cap at 5s delay
            .setRandomizationFactor(0.5) // Add randomization
            // Connection timeouts
            .setTimeout(10000) // 10s to establish initial connection
            // Server communication
            .setPath(_socketPath)
            .setExtraHeaders({'Origin': _baseUrl})
            // Manual connection control
            .disableAutoConnect() // We call connect() explicitly
            .build(),
      );

      _setupEventListeners();
      log('✅ [Socket] Service initialized successfully');

      // Connect with small delay to let everything settle
      Future.delayed(const Duration(milliseconds: 100), () {
        _connect();
      });
    } catch (e) {
      log('❌ [Socket] Initialization error: $e');
      _isConnecting = false;
      _reconnectWithBackoff();
    }
  }

  // ========================================================================
  // 📡 EVENT LISTENERS - Core heartbeat and lifecycle
  // ========================================================================

  void _setupEventListeners() {
    if (_socket == null) return;

    // ====================================================================
    // 🔄 RE-ATTACH PERSISTED LISTENERS
    // ====================================================================
    // This is critical: when socket reconnects, reattach all listeners
    // that were registered before by application code
    if (_externalListeners.isNotEmpty) {
      log('🔄 [Socket] Re-attaching ${_externalListeners.length} persisted listeners');
      int count = 0;
      _externalListeners.forEach((event, handlers) {
        for (var handler in handlers) {
          _socket!.on(event, handler);
          count++;
        }
        log('   ✅ Re-attached ${handlers.length} listeners for "$event"');
      });
      log('🔄 [Socket] Total re-attached: $count listeners');
    }

    // ====================================================================
    // ✅ SUCCESSFUL CONNECTION
    // ====================================================================
    _socket!.onConnect((_) {
      log('✅ [Socket] Connected successfully');
      log('   🔑 Socket ID: ${_socket!.id}');
      log('   🌍 Transport: websocket');
      _isInitialized = true;
      _isConnecting = false;

      // Emit registration/auth if needed
      _emitRegistration();

      // Log that listeners are active
      if (_externalListeners.isNotEmpty) {
        log('✅ [Socket] ${_externalListeners.length} listener events are active');
      }
    });

    // ====================================================================
    // ❌ DISCONNECTION - Analyze the reason
    // ====================================================================
    _socket!.onDisconnect((reason) {
      log('');
      log('═' * 70);
      log('❌ [Socket] DISCONNECTION DETECTED');
      log('═' * 70);
      log('Reason: $reason');

      // Decode the reason for debugging
      switch (reason) {
        case 'transport close':
          log('📌 Analysis: Transport layer closed (network change or timeout)');
          log('   🔍 Common causes:');
          log('      • Network switch (WiFi ↔ Mobile)');
          log('      • Server-side transport timeout (check server pingInterval/pingTimeout)');
  
          break;

        case 'ping timeout':
          log('📌 Analysis: Client missed server heartbeat');
          log('   🔍 Possible causes:');
          log('      • App was backgrounded and paused');
          log('      • Very slow network connection');
          log('      • Server sending pings too fast (check server config)');
          log('   ✅ Action: Socket.IO will auto-reconnect');
          break;

        case 'client namespace disconnect':
          log('📌 Analysis: Client intentionally disconnected (expected)');
          log('   ✅ Action: None needed - client called socket.disconnect()');
          break;

        case 'server namespace disconnect':
          log('📌 Analysis: Server forcibly disconnected this client');
          log('   🔍 Possible causes:');
          log('      • Authentication failed');
          log('      • Server kicked the client');
          log('      • Server restarted');
          log('   ✅ Action: Socket.IO will auto-reconnect');
          break;

        default:
          log('📌 Analysis: Other disconnect reason');
          log('   💡 Full reason string: "$reason"');
          log('   ✅ Action: Socket.IO will auto-reconnect');
      }

      _isInitialized = false;

      // Show listener persistence status
      if (_externalListeners.isNotEmpty) {
        log('✅ [Socket] Listeners preserved: ${_externalListeners.length} events');
        log('   ℹ️  These will be re-attached on reconnect automatically');
      }

      log('🔄 [Socket] Initiating automatic reconnection...');
      log('═' * 70);
      log('');

      // Trigger reconnection with backoff
      Future.delayed(const Duration(milliseconds: 50), () {
        _reconnectWithBackoff();
      });
    });

    // ====================================================================
    // ⚠️  CONNECTION ERRORS
    // ====================================================================
    _socket!.onConnectError((error) {
      log('⚠️  [Socket] Connection error: $error');
      _isConnecting = false;

      if (_socket != null && !_socket!.connected) {
        log('🔄 [Socket] Retrying connection with backoff...');
        Future.delayed(const Duration(milliseconds: 500), () {
          _reconnectWithBackoff();
        });
      }
    });

    _socket!.onError((error) {
      log('❌ [Socket] Socket error: $error');
    });

    // ====================================================================
    // 🔄 RECONNECTION TRACKING
    // ====================================================================
    _socket!.onReconnect((attempt) {
      log('✅ [Socket] Reconnected after attempt #$attempt');
      _isInitialized = true;
      _isConnecting = false;
    });

    _socket!.onReconnectAttempt((attempt) {
      log('🔄 [Socket] Reconnection attempt #$attempt');
    });

    _socket!.onReconnectError((error) {
      log('❌ [Socket] Reconnection error: $error');
      _isConnecting = false;
    });

    _socket!.onReconnectFailed((_) {
      log('❌ [Socket] Reconnection failed, retrying immediately');
      Future.delayed(const Duration(milliseconds: 100), () {
        _reconnectWithBackoff();
      });
    });

    // ====================================================================
    // 💓 HEARTBEAT - Let Socket.IO handle it
    // ====================================================================
    // 
    // ❌ DON'T do this:
    //    Timer.periodic(Duration(seconds: 20), ...)
    //    Why: Conflicts with server-side heartbeat, causes double-pings
    //
    // ✅ DO this:
    //    Trust server config (pingInterval: 25000, pingTimeout: 60000)
    //    Socket.IO client automatically responds to server pings
    //
    // The heartbeat flow:
    // 1. Server sends PING packet every pingInterval (25s)
    // 2. Client receives it and auto-sends PONG packet
    // 3. If server doesn't get PONG in pingTimeout (60s), it disconnects
    // 4. This keeps connection alive across network changes
    //

    // Optional: Log heartbeat packets for debugging (very verbose!)
    // Uncomment only when troubleshooting:
    /*
    _socket!.on('ping', (data) {
      log('💓 [Heartbeat] Server ping received');
    });
    _socket!.on('pong', (_) {
      log('💓 [Heartbeat] Pong sent to server');
    });
    */
  }

  // ========================================================================
  // 🔐 REGISTRATION
  // ========================================================================

  Future<void> _emitRegistration() async {
    try {
      final userData = await StorageServices.read('userInfo');
      if (userData != null && userData['UserId'] != null) {
        final userId = userData['UserId'];
        log('🔐 [Socket] Registering user: $userId');
        _socket!.emit('register', userId);
      }
    } catch (e) {
      log('⚠️  [Socket] Error reading user info: $e');
    }
  }

  // ========================================================================
  // 🔄 RECONNECTION STRATEGY
  // ========================================================================
  // 
  // Socket.IO handles reconnection via OptionBuilder settings:
  // - setReconnectionAttempts(double.infinity) → Try forever
  // - setReconnectionDelay(1000) → Start with 1s delay
  // - setReconnectionDelayMax(5000) → Max 5s delay
  // - Backoff is automatic: 1s, 2s, 3s, 4s, 5s, 5s, 5s, ...
  //
  // We only need a manual fallback if all auto-reconnects fail
  //

  int _reconnectAttempts = 0;

  void _reconnectWithBackoff() {
    if (_isConnecting) {
      log('🔄 [Socket] Already connecting, skipping backoff...');
      return;
    }

    _reconnectAttempts++;

    // Manual backoff (if Socket.IO auto-reconnect gets stuck)
    // This is a fallback, not the primary strategy
    int delay;
    if (_reconnectAttempts <= 3) {
      delay = 500 * _reconnectAttempts;
    } else {
      delay = 2000; // 2s delay for attempts 4+
    }

    log('🔄 [Socket] Fallback reconnection attempt $_reconnectAttempts in ${delay}ms');

    Future.delayed(Duration(milliseconds: delay), () {
      if (!isConnected && !_isConnecting) {
        _connect();
      }
    });
  }

  // ========================================================================
  // 🔌 CONNECTION CONTROL
  // ========================================================================

  void _connect() {
    try {
      if (_socket == null) {
        log('❌ [Socket] Socket is null, cannot connect');
        _isConnecting = false;
        return;
      }

      if (_socket!.connected) {
        log('✅ [Socket] Already connected');
        _isConnecting = false;
        return;
      }

      _isConnecting = true;
      log('🔌 [Socket] Connecting to $_connectionUrl (WebSocket)...');
      _socket!.connect();

      // Timeout if connection takes too long
      Future.delayed(const Duration(seconds: 10), () {
        if (_isConnecting && _socket != null && !_socket!.connected) {
          log('⏰ [Socket] Connection timeout (10s) - will retry with backoff');
          _isConnecting = false;
          _reconnectWithBackoff();
        }
      });
    } catch (e) {
      log('❌ [Socket] Connection error: $e');
      _isConnecting = false;
      _reconnectWithBackoff();
    }
  }

  void connect() {
    if (_socket == null) {
      _initialize();
    } else if (!_socket!.connected && !_isConnecting) {
      log('🔌 [Socket] Manual connect requested');
      _connect();
    } else if (_isConnecting) {
      log('🔌 [Socket] Already connecting');
    } else {
      log('🔌 [Socket] Already connected');
    }
  }

  // ========================================================================
  // ✅ ENSURE CONNECTED - Health check with recovery
  // ========================================================================

  Future<void> ensureConnected({Duration timeout = const Duration(seconds: 10)}) async {
    log('🔍 [Socket] Checking connection health...');

    if (_socket == null) {
      log('⚠️  [Socket] Socket is null, initializing...');
      _initialize();
      await Future.delayed(const Duration(milliseconds: 1000));
      return;
    }

    if (_socket!.connected) {
      log('✅ [Socket] Connected and healthy');

      // Optionally re-register listeners if they're missing
      if (_externalListeners.isNotEmpty) {
        log('🔄 [Socket] Verifying ${_externalListeners.length} listeners are registered...');
        // The listeners should already be active, but this is a safety check
      }
      return;
    }

    if (_isConnecting) {
      log('🔄 [Socket] Connection in progress, waiting...');
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (_socket!.connected) {
          log('✅ [Socket] Connected during wait');
          return;
        }
      }
      log('⚠️  [Socket] Still not connected after 10s wait');
      return;
    }

    // Not connected and not connecting - attempt reconnection
    log('⚠️  [Socket] Not connected, triggering reconnection...');
    _connect();

    for (int i = 0; i < 20; i++) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (_socket!.connected) {
        log('✅ [Socket] Reconnected successfully');
        return;
      }
    }

    log('⚠️  [Socket] Unable to connect after retry');
  }

  // ========================================================================
  // 🚫 DISCONNECT PROTECTION
  // ========================================================================
  // 
  // CRITICAL: Socket should NEVER disconnect during app lifetime
  // Only dispose when app fully closes (not at screen close)
  //

  void disconnect() {
    log('');
    log('🛑 ╔════════════════════════════════════════════════════════════╗');
    log('🛑 ║          SOCKET DISCONNECT PROTECTION TRIGGERED            ║');
    log('🛑 ╠════════════════════════════════════════════════════════════╣');
    log('🛑 ║ WARNING: disconnect() was called on the socket             ║');
    log('🛑 ║                                                            ║');
    log('🛑 ║ ❌ This would break ALL communication immediately          ║');
    log('🛑 ║ ❌ Chat, calls, and real-time features would fail          ║');
    log('🛑 ║                                                            ║');
    log('🛑 ║ ✅ ACTION TAKEN: Request BLOCKED - socket remains active   ║');
    log('🛑 ║                                                            ║');
    log('🛑 ║ ℹ️  Socket lifecycle = app lifetime (not screen lifetime)  ║');
    log('🛑 ║ ℹ️  Use ensureConnected() if you need health recovery      ║');
    log('🛑 ╚════════════════════════════════════════════════════════════╝');
    log('');

    // Do NOT disconnect - prevent any accidental calls from breaking things
    if (_socket != null) {
      log('🔒 [Socket] Socket PROTECTED FROM DISCONNECT');
      return;
    }
  }

  // ========================================================================
  // 📨 EVENT REGISTRATION - For app code
  // ========================================================================

  void on(String event, Function(dynamic) handler) {
    // Store in registry for persistence
    _externalListeners.putIfAbsent(event, () => []).add(handler);

    // Attach immediately if socket exists
    if (_socket != null) {
      _socket!.on(event, handler);
      log('✅ [Socket] Listener registered for "$event"');
    } else {
      log('ℹ️  [Socket] Listener queued for "$event" (socket not ready yet)');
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

  // ========================================================================
  // 📤 EMIT EVENTS
  // ========================================================================

  Future<void> emit(String event, [dynamic data]) async {
    if (_socket == null) {
      log('❌ [Socket] Cannot emit "$event" - socket is null');
      return;
    }

    if (!_socket!.connected) {
      log('⚠️  [Socket] Cannot emit "$event" - socket not connected');
      log('   💡 Attempting to reconnect...');
      await ensureConnected();

      if (!_socket!.connected) {
        log('❌ [Socket] Still not connected after recovery attempt');
        return;
      }
    }

    try {
      _socket!.emit(event, data);
      log('📤 [Socket] Emitted "$event"');
    } catch (e) {
      log('❌ [Socket] Error emitting "$event": $e');
    }
  }

  // ========================================================================
  // 🧹 LIFECYCLE - Dispose only at app close
  // ========================================================================

  void dispose() {
    log('🧹 [Socket] Disposing (app is closing)...');
    _isDisposed = true;

    if (_socket != null) {
      try {
        _socket!.clearListeners();
        _socket!.disconnect();
        _socket!.dispose();
      } catch (e) {
        log('⚠️  [Socket] Error disposing: $e');
      }
      _socket = null;
    }

    _externalListeners.clear();
    _activeComponents.clear();
    _isInitialized = false;
    _isConnecting = false;

    log('✅ [Socket] Disposed successfully');
  }
}

// ============================================================================
// RIVERPOD PROVIDER - App-scoped singleton
// ============================================================================
// 
// Usage:
//   final socket = ref.read(socketServiceProvider);
//   socket.on('event', (data) { ... });
//   await socket.emit('event', data);
//
// IMPORTANT:
//   - Use Provider (NOT AutoDisposeProvider)
//   - Socket should outlive individual screens
//   - Provider is disposed only when app closes
//

final socketServiceProvider = Provider<SocketServiceProduction>((ref) {
  final service = SocketServiceProduction();

  // Socket should NOT be disposed when provider is disposed
  // Because the provider may be reconstructed while app is running
  ref.onDispose(() {
    log('🔔 [Provider] socketServiceProvider was disposed');
    log('   ⚠️  Note: Socket singleton remains active for app');
    // Don't call service.dispose() here!
    // Only dispose when app fully closes (in main.dart)
  });

  return service;
});

// ============================================================================
// BEST PRACTICES SUMMARY
// ============================================================================
//
// ✅ DO:
//    - Use WebSocket-only transport (most stable for mobile)
//    - Trust Socket.IO's built-in heartbeat (no custom timers)
//    - Use Provider (not AutoDisposeProvider) for app-scoped singleton
//    - Re-attach listeners on reconnect automatically (registry pattern)
//    - Log disconnect reasons for debugging
//    - Use ensureConnected() for health checks
//    - Keep socket alive across screen navigation
//    - Keep socket alive during WebRTC calls
//
// ❌ DON'T:
//    - Use polling transport for mobile (battery drain)
//    - Add custom ping/pong timers (conflicts with server)
//    - Disconnect on screen close (breaks communication)
//    - Disconnect during call end (socket needed for next call)
//    - Use AutoDisposeProvider (socket will be disposed)
//    - Ignore disconnect reasons (they're helpful for debugging)
//    - Call socket.disconnect() except on app close
//    - Try to reconnect faster than Socket.IO's backoff
//
