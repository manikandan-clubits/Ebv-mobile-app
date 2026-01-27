import 'dart:async';
import 'dart:developer';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Production-ready SocketService following best practices:
/// - Socket lifecycle is app-scoped (never disposed)
/// - No custom watchdog timers or health checks
/// - Reconnection handled entirely by socket.io
/// - Event listeners registered once and persisted across reconnections
/// - NO socket.disconnect() or clearListeners() during app lifecycle
class SocketService {
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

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

    log('🔌 [SocketService] Initializing connection to $_baseUrl');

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
      
      log('✅ [SocketService] Initialization complete - ready to connect');
    } catch (e) {
      log('❌ [SocketService] Initialization error: $e');
      rethrow;
    }
  }

  /// Setup core socket.io event listeners
  void _setupEventListeners() {
    if (_socket == null) return;

    // Connection established
    _socket!.onConnect((_) {
      log('✅ [SocketService] Connected (ID: ${_socket!.id})');
      _isInitialized = true;
      _emitAuthentication();
    });

    // Disconnected
    _socket!.onDisconnect((reason) {
      log('⚠️ [SocketService] Disconnected: $reason');
      _isInitialized = false;
      // socket.io will automatically reconnect - no manual intervention needed
    });

    // Connection error
    _socket!.onConnectError((error) {
      log('❌ [SocketService] Connection error: $error');
      // socket.io will retry - no manual intervention needed
    });

    // General error
    _socket!.onError((error) {
      log('❌ [SocketService] Error: $error');
    });
  }

  /// Re-attach persisted listeners to the socket
  /// Called after socket.io reconnects
  void _attachPersistentListeners() {
    if (_socket == null || _listenerRegistry.isEmpty) return;

    log('🔄 [SocketService] Attaching ${_listenerRegistry.length} persisted listeners');
    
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
    log('🔐 [SocketService] Ready for authenticated operations');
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
    
    log('📌 [SocketService] Listener registered for "$event"');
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
    
    log('🗑️ [SocketService] Listener unregistered for "$event"');
  }

  /// Emit an event (fire-and-forget)
  void emit(String event, [dynamic data]) {
    if (_socket == null) {
      log('⚠️ [SocketService] Socket not initialized for emit: $event');
      return;
    }
    
    if (!_socket!.connected) {
      log('⚠️ [SocketService] Socket not connected for emit: $event');
      return;
    }
    
    try {
      _socket!.emit(event, data);
      log('📤 [SocketService] Emitted: $event');
    } catch (e) {
      log('❌ [SocketService] Emit error for "$event": $e');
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
      log('📤 [SocketService] Emitted (waiting for ack): $event');
    } catch (e) {
      completer.completeError(e);
      log('❌ [SocketService] Emit error for "$event": $e');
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
      log('❌ [SocketService] Socket is null, cannot connect');
      return;
    }
    
    if (_socket!.connected) {
      log('ℹ️ [SocketService] Already connected');
      return;
    }
    
    log('🔗 [SocketService] Connecting...');
    _socket!.connect();
  }

  /// DO NOT call disconnect() during app lifecycle
  /// This is protected to prevent accidental socket termination
  void disconnect() {
    log('🛑 [SocketService] disconnect() called - BLOCKED');
    log('🛑 Socket must remain connected for entire app lifecycle');
    log('🛑 This is a no-op for safety');
    // Intentionally do nothing
  }

  /// Lifecycle cleanup (called when app terminates)
  /// Do NOT call this during normal app execution
  void dispose() {
    log('🔌 [SocketService] dispose() called - cleaning up');
    _isInitialized = false;
    
    try {
      _socket?.disconnect();
      _socket?.dispose();
    } catch (e) {
      log('⚠️ [SocketService] Error during dispose: $e');
    }
    
    _socket = null;
    _listenerRegistry.clear();
  }
}

/// Riverpod provider - app-scoped singleton
/// NOT auto-dispose (stays alive for entire app)
final socketServiceProvider = Provider<SocketService>((ref) {
  final service = SocketService();
  service.connect(); // Start connecting immediately
  
  // Note: We do NOT dispose the service when provider is disposed
  // The socket must remain active for the app lifetime
  ref.onDispose(() {
    // Optional: log when provider is disposed (for debugging)
    log('📊 [Riverpod] socketServiceProvider provider scope ended');
    // But DO NOT call service.dispose() here!
  });
  
  return service;
});
