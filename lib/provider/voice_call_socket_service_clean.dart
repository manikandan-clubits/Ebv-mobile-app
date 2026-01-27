import 'dart:async';
import 'dart:developer';
import 'package:socket_io_client/socket_io_client.dart' as IO;

/// Production-ready VoiceCallSocketService for WebRTC signaling
/// Separate from chat socket to prevent cross-talk
/// - Socket lifecycle is app-scoped (never disposed)
/// - Dedicated for voice/video call signaling only
/// - No custom watchdog timers or health checks
/// - Reconnection handled entirely by socket.io
/// - Event listeners registered once and persisted across reconnections
class VoiceCallSocketService {
  static final VoiceCallSocketService _instance = VoiceCallSocketService._internal();
  factory VoiceCallSocketService() => _instance;
  VoiceCallSocketService._internal();

  IO.Socket? _socket;
  bool _isInitialized = false;
  
  // Registry: persists listeners across socket.io reconnections
  final Map<String, List<Function(dynamic)>> _listenerRegistry = {};
  
  static const String _baseUrl = 
    "https://ebv-backend-prod-djd7ehhue7fbc7ff.centralus-01.azurewebsites.net";
  static const String _socketPath = "/socket.io";

  /// Get the underlying socket.io instance
  IO.Socket get socket {
    if (_socket == null) {
      _initialize();
    }
    return _socket!;
  }

  /// Check if socket is currently connected
  bool get isConnected => _socket?.connected ?? false;

  /// Initialize socket with production configuration
  void _initialize() {
    if (_isInitialized && _socket != null) {
      return; // Already initialized
    }

    log('☎️ [VoiceCallSocketService] Initializing connection to $_baseUrl');

    try {
      _socket = IO.io(
        _baseUrl,
        IO.OptionBuilder()
            // Transport configuration
            .setTransports(['websocket', 'polling'])
            .setPath(_socketPath)
            
            // Reconnection configuration - let socket.io handle it entirely
            .setReconnectionAttempts(double.infinity)
            .setReconnectionDelay(1000)        // Start at 1 second
            .setReconnectionDelayMax(5000)     // Max 5 seconds
            .setRandomizationFactor(0.5)       // Avoid thundering herd
            
            // Connection timeout
            .setTimeout(10000)
            
            // Disable auto-connect - we'll call connect() explicitly
            .disableAutoConnect()
            
            .build(),
      );

      _setupEventListeners();
      _attachPersistentListeners();
      
      log('✅ [VoiceCallSocketService] Initialization complete - ready to connect');
    } catch (e) {
      log('❌ [VoiceCallSocketService] Initialization error: $e');
      rethrow;
    }
  }

  /// Setup core socket.io event listeners
  void _setupEventListeners() {
    if (_socket == null) return;

    // Connection established
    _socket!.onConnect((_) {
      log('✅ [VoiceCallSocketService] Connected (ID: ${_socket!.id})');
      _isInitialized = true;
      _emitAuthentication();
    });

    // Disconnected
    _socket!.onDisconnect((reason) {
      log('⚠️ [VoiceCallSocketService] Disconnected: $reason');
      _isInitialized = false;
      // socket.io will automatically reconnect - no manual intervention needed
    });

    // Connection error
    _socket!.onConnectError((error) {
      log('❌ [VoiceCallSocketService] Connection error: $error');
      // socket.io will retry - no manual intervention needed
    });

    // General error
    _socket!.onError((error) {
      log('❌ [VoiceCallSocketService] Error: $error');
    });
  }

  /// Re-attach persisted listeners to the socket
  /// Called after socket.io reconnects
  void _attachPersistentListeners() {
    if (_socket == null || _listenerRegistry.isEmpty) return;

    log('🔄 [VoiceCallSocketService] Attaching ${_listenerRegistry.length} persisted listeners');
    
    _listenerRegistry.forEach((event, handlers) {
      for (var handler in handlers) {
        _socket!.on(event, handler);
      }
      log('   📌 Re-attached ${handlers.length} listeners for "$event"');
    });
  }

  /// Emit authentication/registration to server
  void _emitAuthentication() {
    // Override this or add authentication logic as needed
    log('🔐 [VoiceCallSocketService] Ready for WebRTC signaling');
  }

  /// Register an event listener
  /// Listeners are persisted and automatically re-attached on reconnections
  void on(String event, Function(dynamic) handler) {
    // Store in registry (persisted across reconnections)
    _listenerRegistry.putIfAbsent(event, () => []).add(handler);
    
    // Attach to current socket if connected
    if (_socket != null) {
      _socket!.on(event, handler);
    }
    
    log('📌 [VoiceCallSocketService] Listener registered for "$event"');
  }

  /// Unregister an event listener
  void off(String event, [Function(dynamic)? handler]) {
    // Remove from registry
    if (handler != null) {
      _listenerRegistry[event]?.remove(handler);
    } else {
      _listenerRegistry.remove(event);
    }
    
    // Remove from current socket if connected
    if (_socket != null) {
      _socket!.off(event, handler);
    }
    
    log('🗑️ [VoiceCallSocketService] Listener unregistered for "$event"');
  }

  /// Emit an event (fire-and-forget)
  void emit(String event, [dynamic data]) {
    if (_socket == null) {
      log('⚠️ [VoiceCallSocketService] Socket not initialized for emit: $event');
      return;
    }
    
    if (!_socket!.connected) {
      log('⚠️ [VoiceCallSocketService] Socket not connected for emit: $event');
      return;
    }
    
    try {
      _socket!.emit(event, data);
      log('📤 [VoiceCallSocketService] Emitted: $event');
    } catch (e) {
      log('❌ [VoiceCallSocketService] Emit error for "$event": $e');
    }
  }

  /// Emit with acknowledgment callback
  Future<dynamic> emitWithAck(String event, [dynamic data]) {
    if (_socket == null || !_socket!.connected) {
      return Future.error('Socket not connected');
    }
    
    final completer = Completer<dynamic>();
    
    try {
      _socket!.emitWithAck(event, data, ack: (response) {
        completer.complete(response);
      });
      log('📤 [VoiceCallSocketService] Emitted (waiting for ack): $event');
    } catch (e) {
      completer.completeError(e);
      log('❌ [VoiceCallSocketService] Emit error for "$event": $e');
    }
    
    return completer.future;
  }

  /// Connect to the server
  /// Safe to call multiple times
  void connect() {
    if (!_isInitialized) {
      _initialize();
    }
    
    if (_socket == null) {
      log('❌ [VoiceCallSocketService] Socket is null, cannot connect');
      return;
    }
    
    if (_socket!.connected) {
      log('ℹ️ [VoiceCallSocketService] Already connected');
      return;
    }
    
    log('🔗 [VoiceCallSocketService] Connecting...');
    _socket!.connect();
  }

  /// DO NOT call disconnect() during app lifecycle
  /// This is protected to prevent accidental socket termination
  void disconnect() {
    log('🛑 [VoiceCallSocketService] disconnect() called - BLOCKED');
    log('🛑 Socket must remain connected for entire app lifecycle');
    log('🛑 This is a no-op for safety');
    // Intentionally do nothing
  }

  /// Lifecycle cleanup (called when app terminates)
  /// Do NOT call this during normal app execution
  void dispose() {
    log('☎️ [VoiceCallSocketService] dispose() called - cleaning up');
    _isInitialized = false;
    
    try {
      _socket?.disconnect();
      _socket?.dispose();
    } catch (e) {
      log('⚠️ [VoiceCallSocketService] Error during dispose: $e');
    }
    
    _socket = null;
    _listenerRegistry.clear();
  }
}
