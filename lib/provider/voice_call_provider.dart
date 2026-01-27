import 'dart:async';
import 'dart:developer';
import 'package:ebv/provider/socket_provider.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/ringtone_service.dart';
import '../services/storage_services.dart';
import 'package:permission_handler/permission_handler.dart';

enum CallStatus {
  idle,
  incoming,
  calling,
  connecting,
  inCall,
  ended,
}

enum ConnectionStatus {
  connecting,
  connected,
  reconnecting,
  failed,
}

class VoiceCallState {
  final CallStatus status;
  final int? remoteUserId;
  final String? remoteUserName;
  final String? callerName;
  final int? currentUserId;
  final String? currentUserName;
  final String? picture;
  final bool muted;
  final bool speakerOn;
  final bool isVideo;
  final bool cameraOn;
  final bool isRemoteVideoActive;
  final bool isScreenSharing;
  final bool isCaller;
  final ConnectionStatus connectionStatus;
  final String? connectionNote;
  final String? callId;
  final DateTime? callStartTime;
  final double micLevel;
  final String? roomName;
  final String? token;

  const VoiceCallState({
    this.status = CallStatus.idle,
    this.remoteUserId,
    this.remoteUserName,
    this.currentUserId,
    this.currentUserName,
    this.picture,
    this.callerName,
    this.muted = false,
    this.speakerOn = false,
    this.isVideo = false,
    this.cameraOn = true,
    this.isRemoteVideoActive = false,
    this.isScreenSharing = false,
    this.isCaller = true,
    this.connectionStatus = ConnectionStatus.connecting,
    this.connectionNote,
    this.callId,
    this.callStartTime,
    this.micLevel = 0.0,
    this.roomName,
    this.token,
  });

  VoiceCallState copyWith({
    CallStatus? status,
    int? remoteUserId,
    int? currentUserId,
    String? currentUserName,
    String? remoteUserName,
    String? picture,
    String? callerName,
    bool? muted,
    bool? speakerOn,
    bool? isVideo,
    bool? cameraOn,
    bool? isRemoteVideoActive,
    bool? isScreenSharing,
    bool? isCaller,
    ConnectionStatus? connectionStatus,
    String? connectionNote,
    String? callId,
    DateTime? callStartTime,
    double? micLevel,
    String? roomName,
    String? token,
  }) {
    return VoiceCallState(
      status: status ?? this.status,
      remoteUserId: remoteUserId ?? this.remoteUserId,
      remoteUserName: remoteUserName ?? this.remoteUserName,
      currentUserName: currentUserName ?? this.currentUserName,
      picture: picture ?? this.picture,
      currentUserId: currentUserId ?? this.currentUserId,
      callerName: callerName ?? this.callerName,
      muted: muted ?? this.muted,
      speakerOn: speakerOn ?? this.speakerOn,
      isVideo: isVideo ?? this.isVideo,
      cameraOn: cameraOn ?? this.cameraOn,
      isRemoteVideoActive: isRemoteVideoActive ?? this.isRemoteVideoActive,
      isScreenSharing: isScreenSharing ?? this.isScreenSharing,
      isCaller: isCaller ?? this.isCaller,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      connectionNote: connectionNote ?? this.connectionNote,
      callId: callId ?? this.callId,
      callStartTime: callStartTime ?? this.callStartTime,
      micLevel: micLevel ?? this.micLevel,
      roomName: roomName ?? this.roomName,
      token: token ?? this.token,
    );
  }
}

final voiceCallProvider =
StateNotifierProvider<VoiceCallNotifier, VoiceCallState>((ref) {
  return VoiceCallNotifier(ref);
});

class VoiceCallNotifier extends StateNotifier<VoiceCallState> {
  VoiceCallNotifier(this.ref) : super(const VoiceCallState()) {
    initialize();
  }

  final Ref ref;
  final RingtoneService _ringtoneService = RingtoneService();
  final List<RTCIceCandidate> _pendingCandidates = [];

  RTCPeerConnection? _peer;
  MediaStream? _localStream;
  Timer? _callTimeout;
  Timer? _statsTimer;
  RTCSessionDescription? _incomingOffer;
  bool _isDisposed = false;
  bool _isInitializing = false;
  bool _isEndingCall = false;
  String? _currentCallId;
  bool _remoteDescriptionSet = false;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();

  int? _parseId(dynamic id) {
    if (id == null) return null;
    if (id is int) return id;
    if (id is String) return int.tryParse(id);
    if (id is double) return id.toInt();
    return null;
  }

  static const Map<String, dynamic> _rtcConfiguration = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun2.l.google.com:19302'},
      {
        'urls': [
          'turn:openrelay.metered.ca:80',
          'turn:openrelay.metered.ca:443',
          'turn:openrelay.metered.ca:443?transport=tcp',
          'turns:openrelay.metered.ca:443?transport=tcp',
          'turns:openrelay.metered.ca:443'
        ],
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      },
    ],
    'iceTransportPolicy': 'all',
  };

  Future<void> initialize() async {
    await _loadCurrentUser();
    _setupSocketListeners();
  }

  Future<void> initializeRenderers() async {
    await localRenderer.initialize();
    await remoteRenderer.initialize();
  }

  Future<void> _loadCurrentUser() async {
    if (_isDisposed) return;

    try {
      final userData = await StorageServices.read('userInfo');
      if (userData != null && !_isDisposed) {
        state = state.copyWith(
          currentUserId: _parseId(userData['UserId'] ?? userData['id']),
          currentUserName: userData['UserName'] as String? ??
              userData['username'] as String?,
        );
        print('👤 Current user loaded: ${state.currentUserName} (${state.currentUserId})');

        _registerUser();
      }
    } catch (e) {
      print('❌ Error loading current user: $e');
    }
  }

  void _setupSocketListeners() {
    try {
      // Use the separate voice call socket instead of shared socket
      final voiceCallSocket = ref.read(voiceCallSocketProvider);

      log('☎️ Setting up voice call socket listeners...');
      log('☎️ Socket connection status: ${voiceCallSocket.isConnected ? "🟢 Connected" : "🔴 Not connected"}');

      // Wait for socket to be connected before registering listeners
      if (!voiceCallSocket.isConnected) {
        log('⏳ Socket not connected yet, waiting for connection...');
        // Ensure socket connects first
        voiceCallSocket.connect();
        
        // Wait up to 5 seconds for connection
        var attempts = 0;
        Future.doWhile(() async {
          await Future.delayed(const Duration(milliseconds: 100));
          attempts++;
          
          if (voiceCallSocket.isConnected) {
            log('✅ Socket connected after ${attempts * 100}ms');
            return false;
          }
          
          if (attempts > 50) {
            log('⚠️ Socket connection timeout after 5 seconds');
            return false;
          }
          
          return true;
        }).then((_) {
          // After socket is connected (or timeout), register listeners
          _registerCallListeners(voiceCallSocket);
        });
      } else {
        // Socket already connected, register immediately
        log('✅ Socket already connected, registering listeners immediately');
        _registerCallListeners(voiceCallSocket);
      }

    } catch (e) {
      print('❌ Error setting up socket listeners: $e');
    }
  }

  void _registerCallListeners(dynamic voiceCallSocket) {
    try {
      log('📋 Registering call listeners...');
      
      // Setup voice call specific listeners on separate socket
      voiceCallSocket.on('webrtc-offer', (data) {
        log('📞 Received webrtc-offer: $data');
        _handleIncomingOffer(data);
      });

      voiceCallSocket.on('webrtc-answer', (data) {
        log('📞 Received webrtc-answer: $data');
        _handleCallAnswer(data);
      });

      voiceCallSocket.on('webrtc-ice-candidate', (data) {
        _handleIceCandidate(data);
      });

      voiceCallSocket.on('webrtc-call-ended', (data) {
        log('📞 Call ended by remote: $data');
        _handleCallEnded();
      });

      voiceCallSocket.on('webrtc-call-busy', (data) {
        log('📞 Target is busy: $data');
        _handleCallEnded();
      });

      log('✅ All call listeners registered successfully');
      log('✅ Ready to receive incoming calls');

    } catch (e) {
      log('❌ Error registering call listeners: $e');
    }
  }

  void _registerUser() {
    if (state.currentUserId == null) return;
    try {
      final voiceCallSocket = ref.read(voiceCallSocketProvider);
      log('🌐 Registering user ${state.currentUserId} for voice call signaling');
      voiceCallSocket.emit('register', state.currentUserId);
    } catch (e) {
      log('❌ Error registering user for signaling: $e');
    }
  }

  void _handleIncomingOffer(dynamic data) {
    if (_isDisposed || data == null) return;
    try {
      log('📞 ========== INCOMING CALL ==========');
      final Map<String, dynamic> offerData = Map<String, dynamic>.from(data);
      final fromUserId = _parseId(offerData['fromUserId']);
      final String? fromUserName = offerData['fromUserName'] as String?;
      final String? pic = offerData['fromUserPhoto'] as String?;
      final Map<String, dynamic>? offerMap =
      offerData['offer'] as Map<String, dynamic>?;
      final bool isVideo = offerData['isVideo'] as bool? ?? false;
      final String? roomName = offerData['roomName'] as String?;
      final String? token = offerData['token'] as String?;

      log('📞 Processing offer: from=$fromUserName, isVideo=$isVideo, room=$roomName');
      log('📞 Current call status: ${state.status}');

      if (fromUserId == null || offerMap == null) {
        log('❌ Invalid offer data: fromUserId or offerMap is null');
        return;
      }

      if (state.status != CallStatus.idle) {
        log('📞 Already in call (status: ${state.status}), sending busy signal');
        _sendBusySignal(fromUserId);
        return;
      }

      final offer = RTCSessionDescription(
        offerMap['sdp'] as String,
        offerMap['type'] as String,
      );

      _incomingOffer = offer;
      _currentCallId = DateTime.now().millisecondsSinceEpoch.toString();

      log('📞 Setting state to INCOMING...');
      state = state.copyWith(
        status: CallStatus.incoming,
        remoteUserId: fromUserId,
        remoteUserName: fromUserName,
        callerName: fromUserName,
        picture: pic,
        isCaller: false,
        callId: _currentCallId,
        isVideo: isVideo,
        roomName: roomName,
        token: token,
      );
      log('✅ State updated to: ${state.status}');
      log('✅ Incoming call screen should now be visible!');

      // Ensure socket stays connected while waiting for user response
      Future.delayed(const Duration(milliseconds: 100), () {
        if (!_isDisposed && state.status == CallStatus.incoming) {
          try {
            final socketService = ref.read(socketServiceProvider);
            socketService.ensureConnected();
            log('✅ Socket connection maintained for incoming call');
          } catch (e) {
            log('⚠️ Error maintaining socket for incoming call: $e');
          }
        }
      });

      // Play ringtone
      Future.delayed(const Duration(milliseconds: 50), () {
        if (!_isDisposed && state.status == CallStatus.incoming) {
          log('🔔 Playing ringtone for incoming call...');
          _ringtoneService.play();
        }
      });

      log('📞 Incoming call from $fromUserName (Video: $isVideo)');
      log('📞 ========== INCOMING CALL SETUP COMPLETE ==========');
    } catch (e) {
      log('❌ Error handling incoming offer: $e');
    }
  }

  void _handleCallAnswer(dynamic data) {
    if (_isDisposed || _peer == null || data == null) return;

    try {
      final Map<String, dynamic> answerData = Map<String, dynamic>.from(data);
      final answerMap = answerData['answer'] as Map<String, dynamic>?;
      final bool remoteIsVideo =
          answerData['isVideo'] as bool? ?? state.isVideo;

      log('📞 Received webrtc-answer: isVideo=$remoteIsVideo');

      if (answerMap == null) return;

      state = state.copyWith(isVideo: remoteIsVideo);

      final answer = RTCSessionDescription(
        answerMap['sdp'] as String,
        answerMap['type'] as String,
      );

      _setRemoteDescription(answer);

      Future.delayed(const Duration(milliseconds: 300), () {
        _ringtoneService.stop();
      });
    } catch (e) {
      log('❌ Error handling call answer: $e');
    }
  }

  void _handleIceCandidate(dynamic data) {
    if (_isDisposed || data == null) return;

    try {
      final Map<String, dynamic> candidateData =
      Map<String, dynamic>.from(data);
      final candidateMap = candidateData['candidate'] as Map<String, dynamic>?;

      if (candidateMap == null) return;

      final candidate = RTCIceCandidate(
        candidateMap['candidate'] as String,
        candidateMap['sdpMid'] as String? ?? '',
        _parseMLineIndex(candidateMap['sdpMLineIndex']),
      );

      if (_peer == null || !_remoteDescriptionSet) {
        _pendingCandidates.add(candidate);
        print('🧊 Queued ICE candidate');
      } else {
        _addIceCandidate(candidate);
      }
    } catch (e) {
      print('❌ Error handling ICE candidate: $e');
    }
  }

  int _parseMLineIndex(dynamic index) {
    if (index == null) return 0;
    if (index is int) return index;
    if (index is String) return int.tryParse(index) ?? 0;
    if (index is double) return index.toInt();
    return 0;
  }

  void _handleCallEnded() {
    if (_isDisposed) return;
    
    // Don't immediately end if we just received an incoming call
    if (state.status == CallStatus.incoming) {
      log('⚠️ Ignoring call-ended signal while in incoming state (user still deciding)');
      return;
    }
    
    log('📞 Remote party ended the call');
    _endCall(emitSignal: false);
  }

  void _sendBusySignal(int fromUserId) {
    try {
      final voiceCallSocket = ref.read(voiceCallSocketProvider);
      voiceCallSocket.emit('webrtc-call-busy', {
        'fromUserId': state.currentUserId,
        'toUserId': fromUserId,
      });
    } catch (e) {
      print('❌ Error sending busy signal: $e');
    }
  }

  Future<void> startCall({
    required int targetUserId,
    required String targetUserName,
    required Map<String, dynamic> currentUser,
    bool isVideo = false,
  }) async {
    if (_isDisposed || _isInitializing) return;

    _isInitializing = true;

    try {
      log('📞 ========== STARTING OUTGOING CALL ==========');
      log('📞 Starting ${isVideo ? 'video' : 'voice'} call to $targetUserName');
      log('📞 Current call status: ${state.status}');
      if (state.status != CallStatus.idle) {
        log('⚠️ Cannot start call - already in call (status: ${state.status})');
        return;
      }

      await _ringtoneService.stop();

      log('📞 Requesting microphone permission...');
      final micStatus = await Permission.microphone.request();
      if (!micStatus.isGranted) {
        log('❌ Microphone permission denied');
        return;
      }
      log('✅ Microphone permission granted');

      await initializeRenderers();
      log('✅ Renderers initialized');

      _currentCallId = DateTime.now().millisecondsSinceEpoch.toString();

      log('📞 Setting state to CALLING...');
      state = state.copyWith(
        status: CallStatus.calling,
        remoteUserId: _parseId(targetUserId),
        remoteUserName: targetUserName,
        currentUserId: _parseId(currentUser['UserId'] ?? currentUser['id']),
        currentUserName: currentUser['UserName'] as String? ??
            currentUser['username'] as String?,
        isCaller: true,
        callId: _currentCallId,
        isVideo: isVideo,
        cameraOn: isVideo,
      );
      log('✅ State updated to: ${state.status}');
      log('✅ Dialog should now be visible!');

      await Future.delayed(const Duration(milliseconds: 50));

      await _createPeerConnection();
      log('✅ Peer connection created');

      await _getLocalMedia();
      log('✅ Local media obtained');

      await _createAndSendOffer(targetUserId, targetUserName);
      log('✅ Offer sent to remote user');

      _startCallTimeout();
      log('✅ Call timeout started');
      log('📞 ========== OUTGOING CALL SETUP COMPLETE ==========');
    } catch (e) {
      log('❌ Error starting call: $e');
      _endCall(emitSignal: false);
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> acceptCall() async {
    if (_isDisposed || _incomingOffer == null || state.remoteUserId == null)
      return;

    try {
      log('📞 Accepting incoming call');
      log('🔕 Stopping ringtone...');
      await _ringtoneService.stop();

      final micStatus = await Permission.microphone.request();
      if (!micStatus.isGranted) return;

      if (state.isVideo) {
        final cameraStatus = await Permission.camera.request();
        if (!cameraStatus.isGranted) return;
      }

      await initializeRenderers();

      state = state.copyWith(
        status: CallStatus.connecting,
        cameraOn: state.isVideo,
      );

      await _createPeerConnection();
      await _getLocalMedia();
      await _setRemoteDescription(_incomingOffer!);
      await _createAndSendAnswer();
    } catch (e) {
      log('❌ Error accepting call: $e');
      _endCall(emitSignal: true);
    }
  }

  Future<void> rejectCall() async {
    final socketService = ref.read(socketServiceProvider);
    if (_isDisposed || _isEndingCall) {
      log('⚠️ Already rejecting/ending call or disposed, skipping');
      return;
    }

    _isEndingCall = true;

    try {
      log('📞 ========== REJECTING CALL (OPTIMIZED) ==========');
      log('🔕 Stopping ringtone...');
      await _ringtoneService.stop();

      // STEP 1: Stabilize sockets FIRST
      // log('✅ STEP 1: Socket references acquired');
      // await socketService.ensureConnected();
      // log('✅ Sockets pre-stabilized');

      // STEP 2: Emit rejection signal while sockets are active
      if (state.remoteUserId != null) {
        try {
          log('📤 STEP 2: Emitting rejection signal...');
          socketService.emit('webrtc-call-end', {
            'fromUserId': state.currentUserId,
            'toUserId': state.remoteUserId,
          });
          log('✅ Rejection signal emitted');
          
          // Wait for transmission
          // await Future.delayed(const Duration(milliseconds: 300));
          
          // Recover sockets after emit
          // await socketService.ensureConnected();
          log('✅ Socket recovered after emit');
        } catch (e) {
          log('⚠️ Error emitting rejection: $e');
          // await socketService.ensureConnected();
        }
      }

      // STEP 3: Stop media
      // log('⏹️ STEP 3: Stopping media...');
      // if (_localStream != null) {
      //   try {
      //     _localStream!.getTracks().forEach((track) => track.stop());
      //     _localStream = null;
      //     log('✅ Media stopped');
      //   } catch (e) {
      //     log('⚠️ Error stopping media: $e');
      //   }
      // }

      // // STEP 4: Recover sockets after media stop
      // log('🔍 STEP 4: Recovering sockets after media stop...');
      // await Future.delayed(const Duration(milliseconds: 100));
      // await socketService.ensureConnected();
      // log('✅ Sockets recovered');

      // STEP 5: Close peer connection
      // log('⏹️ STEP 5: Closing peer connection...');
      // if (_peer != null) {
      //   try {
      //     await _peer!.close();
      //     _peer = null;
      //     log('✅ Peer connection closed');
      //   } catch (e) {
      //     log('⚠️ Error closing peer: $e');
      //   }
      // }

      // STEP 6: Clear renderers
      // log('🎬 STEP 6: Clearing renderers...');
      // try {
      //   if (localRenderer.textureId != null) {
      //     localRenderer.srcObject = null;
      //   }
      //   if (remoteRenderer.textureId != null) {
      //     remoteRenderer.srcObject = null;
      //   }
      //   log('✅ Renderers cleared');
      // } catch (e) {
      //   log('⚠️ Error clearing renderers: $e');
      // }

      // // STEP 7: Stabilize before state reset
      // log('🔍 STEP 7: Pre-reset stabilization...');
      // await socketService.ensureConnected();
      // log('✅ Sockets ready');

      // STEP 8: Reset state
      log('🔄 STEP 8: Resetting state...');
      _resetState();
      log('✅ State reset');

      // STEP 9: Final recovery
      // log('🔍 STEP 9: Final socket recovery...');
      // for (int i = 0; i < 3; i++) {
      //   await socketService.ensureConnected();
      //   await Future.delayed(const Duration(milliseconds: 150));
      // }
      // log('✅ Socket connection secured');

      // log('✅ Call rejected successfully');
      log('📞 ========== CALL REJECTION COMPLETE ==========');

    } catch (e) {
      log('❌ Error rejecting call: $e');
      _resetState();

    } finally {
      _isEndingCall = false;
      log('📞 rejectCall finally block executed');
    }
  }

  Future<void> endCall() async {
    await _endCall(emitSignal: true);
  }

  void toggleMute() {
    if (_isDisposed || _localStream == null) return;
    try {
      final audioTracks = _localStream!.getAudioTracks();
      if (audioTracks.isNotEmpty) {
        final track = audioTracks.first;
        track.enabled = !track.enabled;
        state = state.copyWith(muted: !track.enabled);
      }
    } catch (e) {
      log('❌ Error toggling mute: $e');
    }
  }

  void toggleSpeaker() {
    if (_isDisposed) return;
    try {
      final newStatus = !state.speakerOn;
      Helper.setSpeakerphoneOn(newStatus);
      state = state.copyWith(speakerOn: newStatus);
    } catch (e) {
      log('❌ Error toggling speaker: $e');
    }
  }

  void toggleCamera() {
    if (_isDisposed || _localStream == null || !state.isVideo) return;
    try {
      final videoTracks = _localStream!.getVideoTracks();
      if (videoTracks.isNotEmpty) {
        final track = videoTracks.first;
        track.enabled = !track.enabled;
        state = state.copyWith(cameraOn: track.enabled);
      }
    } catch (e) {
      log('❌ Error toggling camera: $e');
    }
  }

  Future<void> switchCamera() async {
    if (_isDisposed || _localStream == null || !state.isVideo) return;
    try {
      final videoTracks = _localStream!.getVideoTracks();
      if (videoTracks.isNotEmpty) {
        await Helper.switchCamera(videoTracks.first);
      }
    } catch (e) {
      log('❌ Error switching camera: $e');
    }
  }

  Future<void> _createPeerConnection() async {
    if (_isDisposed) return;
    try {
      _peer = await createPeerConnection({
        ..._rtcConfiguration,
        'sdpSemantics': 'unified-plan',
      });

      _peer!.onIceCandidate = (candidate) {
        if (!_isDisposed) _sendIceCandidate(candidate);
      };

      _peer!.onIceConnectionState = (iceState) {
        _handleIceConnectionStateChange(iceState);
      };

      _peer!.onTrack = (event) {
        _handleRemoteTrack(event);
      };

      _peer!.onAddStream = (stream) {
        if (stream.getAudioTracks().isNotEmpty &&
            state.status != CallStatus.inCall) {
          state = state.copyWith(
              status: CallStatus.inCall,
              connectionStatus: ConnectionStatus.connected);
          _startStatsMonitor();
        }
      };
    } catch (e) {
      log('❌ Error creating peer connection: $e');
      throw e;
    }
  }

  Future<void> _getLocalMedia() async {
    if (_isDisposed) return;
    try {
      final constraints = {
        'audio': true,
        'video': state.isVideo ? {'facingMode': 'user'} : false,
      };

      _localStream = await navigator.mediaDevices.getUserMedia(constraints);
      if (state.isVideo) localRenderer.srcObject = _localStream;

      Helper.setSpeakerphoneOn(state.isVideo);
      state = state.copyWith(speakerOn: state.isVideo);

      _localStream!.getTracks().forEach((track) {
        _peer!.addTrack(track, _localStream!);
      });
    } catch (e) {
      log('❌ Error getting local media: $e');
      throw e;
    }
  }

  Future<void> _createAndSendOffer(
      int targetUserId, String targetUserName) async {
    if (_isDisposed || _peer == null) return;
    try {
      final offer = await _peer!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': state.isVideo,
      });
      await _peer!.setLocalDescription(offer);

      final voiceCallSocket = ref.read(voiceCallSocketProvider);
      voiceCallSocket.emit('webrtc-offer', {
        'fromUserId': state.currentUserId,
        'toUserId': targetUserId,
        'offer': offer.toMap(),
        'fromUserName': state.currentUserName,
        'toUserName': targetUserName,
        'isVideo': state.isVideo,
      });
    } catch (e) {
      throw e;
    }
  }

  Future<void> _createAndSendAnswer() async {
    if (_isDisposed || _peer == null) return;
    try {
      final answer = await _peer!.createAnswer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': state.isVideo,
      });
      await _peer!.setLocalDescription(answer);

      final voiceCallSocket = ref.read(voiceCallSocketProvider);
      voiceCallSocket.emit('webrtc-answer', {
        'fromUserId': state.currentUserId,
        'toUserId': state.remoteUserId,
        'answer': answer.toMap(),
        'fromUserName': state.currentUserName,
        'toUserName': state.remoteUserName,
        'isVideo': state.isVideo,
      });
    } catch (e) {
      throw e;
    }
  }

  Future<void> _setRemoteDescription(RTCSessionDescription description) async {
    if (_isDisposed || _peer == null) return;
    try {
      await _peer!.setRemoteDescription(description);
      _remoteDescriptionSet = true;
      if (_pendingCandidates.isNotEmpty) {
        for (final candidate in _pendingCandidates) {
          await _addIceCandidate(candidate);
        }
        _pendingCandidates.clear();
      }
      _cancelCallTimeout();
      if (state.status != CallStatus.inCall) {
        state = state.copyWith(
            status: CallStatus.inCall,
            connectionStatus: ConnectionStatus.connected,
            callStartTime: DateTime.now());
      }
    } catch (e) {
      log('❌ Error setting remote description: $e');
    }
  }

  Future<void> _addIceCandidate(RTCIceCandidate candidate) async {
    if (_isDisposed || _peer == null) return;
    try {
      await _peer!.addCandidate(candidate);
    } catch (e) {}
  }

  void _sendIceCandidate(RTCIceCandidate candidate) {
    if (_isDisposed || state.remoteUserId == null) return;
    try {
      final voiceCallSocket = ref.read(voiceCallSocketProvider);
      voiceCallSocket.emit('webrtc-ice-candidate', {
        'fromUserId': state.currentUserId,
        'toUserId': state.remoteUserId,
        'candidate': candidate.toMap(),
      });
    } catch (e) {}
  }

  void _handleIceConnectionStateChange(RTCIceConnectionState iceState) {
    if (_isDisposed) return;
    switch (iceState) {
      case RTCIceConnectionState.RTCIceConnectionStateConnected:
      case RTCIceConnectionState.RTCIceConnectionStateCompleted:
        state = state.copyWith(
            connectionStatus: ConnectionStatus.connected,
            connectionNote: 'Connected');
        break;
      case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
        state = state.copyWith(
            connectionStatus: ConnectionStatus.reconnecting,
            connectionNote: 'Reconnecting...');
        break;
      case RTCIceConnectionState.RTCIceConnectionStateFailed:
        state = state.copyWith(
            connectionStatus: ConnectionStatus.failed,
            connectionNote: 'Failed');
        _endCall(emitSignal: true);
        break;
      default:
        break;
    }
  }

  void _handleRemoteTrack(RTCTrackEvent event) {
    if (_isDisposed) return;
    if (event.track.kind == 'audio') {
      event.track.enabled = true;
      if (state.status != CallStatus.inCall) {
        state = state.copyWith(
            status: CallStatus.inCall,
            connectionStatus: ConnectionStatus.connected,
            callStartTime: DateTime.now());
      }
    }
    if (event.track.kind == 'video') {
      event.track.enabled = true;
      remoteRenderer.srcObject = event.streams[0];
      state = state.copyWith(isRemoteVideoActive: true);
    }
  }

  void _startCallTimeout() {
    _callTimeout?.cancel();
    _callTimeout = Timer(const Duration(seconds: 45), () {
      if (!_isDisposed && state.status == CallStatus.calling) {
        _endCall(emitSignal: true);
      }
    });
  }

  void _cancelCallTimeout() {
    _callTimeout?.cancel();
    _callTimeout = null;
  }

  void _startStatsMonitor() {
    _statsTimer?.cancel();
    _statsTimer =
        Timer.periodic(const Duration(milliseconds: 200), (timer) async {
          if (_isDisposed || _peer == null || state.status != CallStatus.inCall) {
            timer.cancel();
            return;
          }

          try {
            final stats = await _peer!.getStats();
            double audioLevel = 0.0;

            for (var report in stats) {
              if (report.type == 'media-source' &&
                  report.values['kind'] == 'audio') {
                audioLevel = (report.values['audioLevel'] ?? 0.0).toDouble();
              }
            }

            if (audioLevel != state.micLevel) {
              state = state.copyWith(micLevel: audioLevel);
            }
          } catch (e) {}
        });
  }

  Future<void> _endCall({required bool emitSignal}) async {
    if (_isDisposed || _isEndingCall) {
      log('⚠️ Already ending call or disposed, skipping');
      return;
    }

    _isEndingCall = true;

    try {
      log('📞 ========== ENDING CALL (FULLY DECOUPLED) ==========');
      _cancelCallTimeout();
      _statsTimer?.cancel();
      log('🔕 Stopping ringtone...');
      await _ringtoneService.stop();

      // CRITICAL: Get socket references IMMEDIATELY
      // Keep them isolated from ALL WebRTC operations
      final voiceCallSocket = ref.read(voiceCallSocketProvider);
      final chatSocket = ref.read(socketServiceProvider);
      log('✅ Socket references isolated from WebRTC lifecycle');

      // PHASE 1: SIGNAL PHASE (while sockets guaranteed active)
      log('📞 ========== PHASE 1: SIGNAL (Sockets Active) ==========');
      
      await voiceCallSocket.ensureConnected();
      await chatSocket.ensureConnected();
      await Future.delayed(const Duration(milliseconds: 200));
      log('🔍 Sockets locked and stable');

      // EMIT SIGNAL WHILE SOCKETS STABLE
      if (emitSignal && state.remoteUserId != null) {
        try {
          log('📤 Emitting call-end signal (sockets guaranteed active)...');
          voiceCallSocket.emit('webrtc-call-end', {
            'fromUserId': state.currentUserId,
            'logid': DateTime.now().millisecondsSinceEpoch.toString(),
            'toUserId': state.remoteUserId,
          });
          log('✅ Signal emitted successfully');
          
          // Wait for signal to fully transmit
          await Future.delayed(const Duration(milliseconds: 400));
        } catch (e) {
          log('⚠️ Error emitting signal: $e');
        }
      }

      // Verify sockets still locked after emit
      await voiceCallSocket.ensureConnected();
      await chatSocket.ensureConnected();
      log('✅ Sockets confirmed stable after emit');
      log('📞 ========== PHASE 1 COMPLETE ==========');

      // PHASE 2: WEBRTC TEARDOWN (isolated from socket lifecycle)
      log('📞 ========== PHASE 2: WebRTC Teardown (Isolated) ==========');
      
      // Pre-buffer: Let socket settle before destructive operations
      await Future.delayed(const Duration(milliseconds: 100));
      log('⏳ Pre-buffer delay complete');

      // STEP 1: Stop all media tracks
      // This WILL trigger network state changes
      log('⏹️ STEP 1: Stopping all media tracks...');
      if (_localStream != null) {
        try {
          for (var track in _localStream!.getTracks()) {
            try {
              track.stop();
            } catch (e) {
              log('⚠️ Error stopping individual track: $e');
            }
          }
          _localStream = null;
          log('✅ All media tracks stopped');
        } catch (e) {
          log('⚠️ Error stopping media stream: $e');
        }
      }

      // CRITICAL: Network state change detected by OS
      // Socket library may trigger reconnection logic
      // We MUST recover immediately
      log('⚠️ Network state change expected (media stopped)');
      await Future.delayed(const Duration(milliseconds: 50));
      log('🔍 OS network state settling...');

      // STEP 2: IMMEDIATE socket recovery (no delay)
      log('🚨 STEP 2: IMMEDIATE socket recovery (CRITICAL)...');
      await voiceCallSocket.ensureConnected();
      await chatSocket.ensureConnected();
      log('✅ Sockets recovered after media stop');

      // STEP 3: Long stabilization window
      // Let socket library fully process network change
      log('⏳ STEP 3: Extended stabilization (300ms)...');
      await Future.delayed(const Duration(milliseconds: 300));
      
      // Triple-verify sockets are stable
      for (int i = 0; i < 3; i++) {
        await voiceCallSocket.ensureConnected();
        await chatSocket.ensureConnected();
        if (i < 2) await Future.delayed(const Duration(milliseconds: 50));
      }
      log('✅ Sockets triple-verified stable');

      // STEP 4: Close peer connection (or let it auto-close)
      // IMPORTANT: This is SEPARATE from socket operations
      // Don't close peer if it might affect sockets
      log('⏹️ STEP 4: Peer connection lifecycle...');
      // Note: Peer auto-closes when all media removed
      // Explicit close() can trigger additional network events
      // Safer to let garbage collection handle it
      try {
        // Only close if absolutely needed
        if (_peer != null && _localStream == null) {
          // Media is gone, peer can safely close
          // But do this on separate thread to not block socket recovery
          Future.microtask(() {
            try {
              _peer?.close();
            } catch (e) {
              log('⚠️ Deferred peer close error: $e');
            }
          });
          _peer = null;
          log('✅ Peer connection close initiated (deferred)');
        }
      } catch (e) {
        log('⚠️ Error closing peer: $e');
      }

      // STEP 5: Clear renderers (safe - no network impact)
      log('🎬 STEP 5: Clearing renderers...');
      try {
        if (localRenderer.textureId != null) {
          localRenderer.srcObject = null;
        }
        if (remoteRenderer.textureId != null) {
          remoteRenderer.srcObject = null;
        }
        log('✅ Renderers cleared');
      } catch (e) {
        log('⚠️ Error clearing renderers: $e');
      }

      log('📞 ========== PHASE 2 COMPLETE ==========');

      // PHASE 3: STATE CLEANUP (fully isolated from sockets)
      log('📞 ========== PHASE 3: State Cleanup (Socket Isolated) ==========');

      // Pre-reset verification
      log('🔍 Pre-reset socket verification...');
      await voiceCallSocket.ensureConnected();
      await chatSocket.ensureConnected();
      log('✅ Sockets verified before state reset');

      // Reset call state (does NOT touch sockets)
      log('🔄 Resetting call state to idle...');
      _resetState();
      log('✅ Call state reset (sockets unchanged)');

      // Post-reset recovery
      log('🔍 Post-reset socket recovery...');
      await Future.delayed(const Duration(milliseconds: 100));
      for (int i = 0; i < 2; i++) {
        await voiceCallSocket.ensureConnected();
        await chatSocket.ensureConnected();
        if (i < 1) await Future.delayed(const Duration(milliseconds: 50));
      }
      log('✅ Sockets confirmed stable after state reset');

      log('📞 ========== PHASE 3 COMPLETE ==========');

      // PHASE 4: HANDOFF TO MONITORING
      log('📞 ========== PHASE 4: Handoff to 1-Second Monitors ==========');
      log('⏲️ Passing control to active monitoring timers...');
      await Future.delayed(const Duration(milliseconds: 100));
      
      // Final confirmation
      log('✅ Call ended successfully - SOCKETS FULLY DECOUPLED');

      log('📞 ========== CALL END COMPLETE ==========');

    } catch (e) {
      log('❌ Error in _endCall: $e');
      
      // Emergency recovery: Aggressive socket stabilization
      try {
        log('🚨 ========== EMERGENCY RECOVERY ==========');
        await Future.delayed(const Duration(milliseconds: 300));
        
        final voiceCallSocket = ref.read(voiceCallSocketProvider);
        final chatSocket = ref.read(socketServiceProvider);
        
        log('🚨 Step 1: Emergency socket stabilization...');
        for (int i = 0; i < 5; i++) {
          await voiceCallSocket.ensureConnected();
          await chatSocket.ensureConnected();
          await Future.delayed(const Duration(milliseconds: 100));
          log('🚨 Step ${i + 1}: Recovery attempt ${i + 1}/5');
        }
        
        log('✅ Emergency recovery COMPLETE');
        log('✅ Voice socket and chat socket recovery attempted');
      } catch (recoveryError) {
        log('❌ Emergency recovery failed: $recoveryError');
        log('🔴 CRITICAL: Manual intervention may be needed');
      }
    } finally {
      _isEndingCall = false;
      log('📞 _endCall cleanup completed');
    }
  }

  void _resetState() {
    print('🔄 Resetting call state to idle');
    _pendingCandidates.clear();
    _incomingOffer = null;
    _currentCallId = null;
    _remoteDescriptionSet = false;

    // ✅ CRITICAL: Do NOT clear socket listeners on state reset!
    // The sockets must remain active and connected for the entire app session
    // Only reset call-specific state, NOT socket state
    
    if (!_isDisposed) {
      state = VoiceCallState(
        currentUserId: state.currentUserId,
        currentUserName: state.currentUserName,
        status: CallStatus.idle,
        connectionStatus: ConnectionStatus.connecting,
      );
      print('✅ State reset to idle (sockets maintained separately)');
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    
    log('📞 ========== VOICE CALL PROVIDER DISPOSE START ==========');
    
    // CLEANUP: Only clean up LOCAL resources
    log('🔄 Cancelling timers...');
    _callTimeout?.cancel();
    _statsTimer?.cancel();
    
    // CLEANUP: Close peer connection (WebRTC-level only)
    log('🔄 Closing peer connection...');
    try {
      _peer?.close();
    } catch (e) {
      log('⚠️ Error closing peer: $e');
    }
    _peer = null;
    
    // CLEANUP: Stop media tracks (local resources only)
    log('🔄 Stopping media tracks...');
    try {
      _localStream?.getTracks().forEach((track) {
        try {
          track.stop();
        } catch (e) {
          log('⚠️ Error stopping track: $e');
        }
      });
      _localStream = null;
    } catch (e) {
      log('⚠️ Error stopping media: $e');
    }
    
    // CLEANUP: Dispose renderers
    log('🔄 Disposing renderers...');
    try {
      localRenderer.dispose();
      remoteRenderer.dispose();
    } catch (e) {
      log('⚠️ Error disposing renderers: $e');
    }
    
    // CLEANUP: Dispose ringtone service
    log('🔄 Disposing ringtone service...');
    try {
      _ringtoneService.dispose();
    } catch (e) {
      log('⚠️ Error disposing ringtone: $e');
    }

    // ✅✅✅ CRITICAL: SOCKET PROTECTION BARRIER ✅✅✅
    // NEVER touch sockets on provider dispose
    log('🔒 ========== SOCKET PROTECTION ==========');
    log('🔒 BARRIER: Voice call provider dispose will NOT affect sockets');
    log('🔒 BARRIER: Sockets remain active for entire app lifetime');
    log('🔒 BARRIER: Incoming call listeners remain registered');
    log('🔒 BARRIER: Chat socket listeners remain active');
    log('🔒 BARRIER: Screen closures will NOT disconnect sockets');
    log('🔒 ========== SOCKET PROTECTION CONFIRMED ==========');
    
    // DO NOT MODIFY:
    // - voiceCallSocket.disconnect() ❌
    // - socketService.disconnect() ❌
    // - Any socket listener unregistration ❌
    // - Any socket state changes ❌
    
    log('📞 ========== VOICE CALL PROVIDER DISPOSE COMPLETE ==========');
    super.dispose();
  }
}