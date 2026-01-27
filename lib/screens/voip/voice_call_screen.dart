import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../provider/voice_call_provider.dart';

class VoiceCallScreen extends ConsumerStatefulWidget {
  const VoiceCallScreen({Key? key}) : super(key: key);

  @override
  ConsumerState<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends ConsumerState<VoiceCallScreen>
    with TickerProviderStateMixin {
  Timer? _micWaveTimer;
  Timer? _callDurationTimer;
  Timer? _autoCloseTimer;
  List<double> _micBars = [6, 10, 14, 18, 14, 10, 6];
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  Duration _callDuration = Duration.zero;
  bool _isClosing = false;
  bool _isDisposed = false; // Track if resources are already disposed

  @override
  void initState() {
    super.initState();

    print('🎨 VoiceCallScreen: initState');

    _pulseController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat();

    _pulseAnimation = Tween<double>(
      begin: 0.8,
      end: 1.2,
    ).animate(CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    ));

    _startMicWaveAnimation();
    _startCallDurationTimer();
    _setupAutoCloseListener();
  }

  @override
  void dispose() {
    print('🎨 VoiceCallScreen: dispose');
    _cleanupResources();
    super.dispose();
  }

  void _cleanupResources() {
    if (_isDisposed) {
      print('🎨 VoiceCallScreen: Resources already disposed, skipping');
      return;
    }
    
    print('🎨 VoiceCallScreen: Cleaning up resources');
    _isDisposed = true;
    
    _micWaveTimer?.cancel();
    _callDurationTimer?.cancel();
    _autoCloseTimer?.cancel();
    _pulseController.dispose();
  }

  void _setupAutoCloseListener() {
    // Listen for call status changes
    _autoCloseTimer = Timer.periodic(Duration(milliseconds: 500), (timer) {
      if (!mounted || _isClosing) return;

      final callState = ref.read(voiceCallProvider);
      if (callState.status == CallStatus.idle) {
        print('📞 Call idle detected, closing screen...');
        _closeScreen();
      }
    });
  }

  void _startMicWaveAnimation() {
    _micWaveTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (mounted && !_isClosing) {
        setState(() {
          final random = Random();
          _micBars = List.generate(7, (index) {
            final baseHeight = 4.0 + (index * 2.0);
            final variation = random.nextDouble() * 20;
            return baseHeight + variation;
          });
        });
      }
    });
  }

  void _startCallDurationTimer() {
    _callDurationTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final callState = ref.read(voiceCallProvider);
      if (callState.status == CallStatus.inCall && mounted && !_isClosing) {
        setState(() {
          _callDuration = Duration(seconds: _callDuration.inSeconds + 1);
        });
      }
    });
  }

  void _closeScreen() {
    if (_isClosing || !mounted) {
      print('⚠️ Already closing or not mounted');
      return;
    }

    _isClosing = true;
    print('🚪 Closing voice call screen...');

    // Cancel all timers
    _cleanupResources();

    // Ensure call is properly ended (only if not already idle)
    try {
      final callNotifier = ref.read(voiceCallProvider.notifier);
      if (callNotifier.state.status != CallStatus.idle) {
        print('📞 Ending call before closing screen');
        callNotifier.endCall();
      } else {
        print('ℹ️ Call already ended, skipping endCall');
      }
    } catch (e) {
      print('⚠️ Error ending call: $e');
    }

    // Use root navigator to pop this screen
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Navigator.of(context, rootNavigator: true).canPop()) {
        Navigator.of(context, rootNavigator: true).pop();
        print('✅ Voice call screen closed successfully');
      } else {
        print('⚠️ Cannot pop, using alternative navigation');
        // Fallback: push to home screen
        Navigator.of(context, rootNavigator: true).pushNamedAndRemoveUntil(
          '/',
              (route) => false,
        );
      }
    });
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);

    if (hours > 0) {
      return '${twoDigits(hours)}:${twoDigits(minutes)}:${twoDigits(seconds)}';
    }
    return '${twoDigits(minutes)}:${twoDigits(seconds)}';
  }

  Widget _buildMicWave() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: _micBars.asMap().entries.map((entry) {
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          width: 6,
          height: entry.value,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.8),
            borderRadius: BorderRadius.circular(3),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildConnectionStatusChip(ConnectionStatus status) {
    Color chipColor;
    String label;
    IconData icon;

    switch (status) {
      case ConnectionStatus.connected:
        chipColor = Colors.green;
        label = 'Connected';
        icon = Icons.signal_cellular_4_bar;
        break;
      case ConnectionStatus.failed:
        chipColor = Colors.red;
        label = 'Connection Failed';
        icon = Icons.signal_cellular_connected_no_internet_0_bar;
        break;
      case ConnectionStatus.reconnecting:
        chipColor = Colors.orange;
        label = 'Reconnecting...';
        icon = Icons.refresh;
        break;
      case ConnectionStatus.connecting:
      default:
        chipColor = Colors.blue;
        label = 'Connecting...';
        icon = Icons.signal_cellular_alt;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: chipColor.withOpacity(0.2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: chipColor, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: chipColor),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: chipColor,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final callState = ref.watch(voiceCallProvider);
    final callNotifier = ref.read(voiceCallProvider.notifier);

    print('🎨 VoiceCallScreen: build - status=${callState.status}');

    // Auto-close when call ends (using WidgetsBinding for safe context access)
    if (callState.status == CallStatus.idle && !_isClosing) {
      print('🎨 VoiceCallScreen: Status is idle, scheduling screen close');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isClosing) {
          _closeScreen();
        }
      });
    }

    // If we're in the process of closing, show empty container
    if (_isClosing) {
      return Container(color: Colors.black);
    }

    return PopScope(
      canPop: false, // Prevent back button during active call
      onPopInvoked: (didPop) {
        if (!didPop) {
          _handleBackButton(callState, callNotifier);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B141A),
        body: SafeArea(
          child: Stack(
            children: [
              // Main content
              Column(
                children: [
                  // Top bar with status
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Back button (only for incoming/calling states)
                        if (callState.status != CallStatus.inCall)
                          IconButton(
                            icon: const Icon(Icons.arrow_back, color: Colors.white),
                            onPressed: () {
                              // Just close screen, it will end call if needed
                              _closeScreen();
                            },
                          )
                        else
                          const SizedBox(width: 48),

                        // Connection status
                        if (callState.status == CallStatus.inCall)
                          _buildConnectionStatusChip(callState.connectionStatus),

                        const SizedBox(width: 48),
                      ],
                    ),
                  ),

                  // Main content
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Avatar with pulse animation for incoming calls
                        if (callState.status == CallStatus.incoming)
                          AnimatedBuilder(
                            animation: _pulseAnimation,
                            builder: (context, child) {
                              return Transform.scale(
                                scale: _pulseAnimation.value,
                                child: child,
                              );
                            },
                            child: _buildAvatar(callState),
                          )
                        else
                          _buildAvatar(callState),

                        const SizedBox(height: 32),

                        // User name
                        Text(
                          callState.isCaller
                              ? (callState.remoteUserName ?? '')
                              : (callState.callerName ?? ''),
                          style: const TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 16),

                        // Call status
                        _buildCallStatus(callState),

                        const SizedBox(height: 32),

                        // Mic wave animation (only during active call if not muted)
                        if (callState.status == CallStatus.inCall && !callState.muted)
                          _buildMicWave(),
                      ],
                    ),
                  ),

                  // Bottom controls
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: _buildControls(callState, callNotifier),
                  ),
                ],
              ),

              // "Call Ended" overlay when call is idle
              if (callState.status == CallStatus.idle)
                Container(
                  color: Colors.black.withOpacity(0.9),
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.call_end,
                          size: 80,
                          color: Colors.white,
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'Call Ended',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Closing in 2 seconds...',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 30),
                        ElevatedButton(
                          onPressed: _closeScreen,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                          ),
                          child: const Text('Close Now'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _handleBackButton(VoiceCallState callState, VoiceCallNotifier callNotifier) {
    if (callState.status == CallStatus.inCall) {
      // Show confirmation dialog for ending call
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('End Call?'),
          content: const Text('Are you sure you want to end the call?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                // Just close screen, it will end call if needed
                _closeScreen();
              },
              child: const Text('End Call'),
            ),
          ],
        ),
      );
    } else {
      // For other states, just close screen (it will end call if needed)
      _closeScreen();
    }
  }

  Widget _buildAvatar(VoiceCallState callState) {
    return Container(
      width: 120,
      height: 120,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [
            Colors.blue.shade400,
            Colors.purple.shade400,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withOpacity(0.3),
            blurRadius: 20,
            spreadRadius: 5,
          ),
        ],
      ),
      child:  Image.asset('assets/images/profile.png')
    );
  }

  Widget _buildCallStatus(VoiceCallState callState) {
    String statusText;
    Color statusColor = Colors.white70;

    switch (callState.status) {
      case CallStatus.incoming:
        statusText = 'Incoming call...';
        break;
      case CallStatus.calling:
        statusText = 'Calling...';
        break;
      case CallStatus.connecting:
        statusText = 'Connecting...';
        break;
      case CallStatus.inCall:
        statusText = _formatDuration(_callDuration);
        statusColor = Colors.green.shade300;
        break;
      case CallStatus.ended:
        statusText = 'Call ended';
        break;
      default:
        statusText = '';
    }

    return Text(
      statusText,
      style: TextStyle(
        fontSize: 18,
        color: statusColor,
        fontWeight: FontWeight.w500,
      ),
    );
  }

  Widget _buildControls(VoiceCallState callState, VoiceCallNotifier callNotifier) {
    if (callState.status == CallStatus.incoming) {
      // Incoming call controls
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // Decline button
          _buildControlButton(
            icon: Icons.call_end,
            label: 'Decline',
            color: Colors.red,
            onPressed: () {
              callNotifier.rejectCall();
            },
          ),
          // Accept button
          _buildControlButton(
            icon: Icons.call,
            label: 'Accept',
            color: Colors.green,
            onPressed: () {
              callNotifier.acceptCall();
            },
          ),
        ],
      );
    } else if (callState.status == CallStatus.calling) {
      // Outgoing call controls
      return _buildControlButton(
        icon: Icons.call_end,
        label: 'Cancel',
        color: Colors.red,
        onPressed: () {
          // Just close screen, it will end call if needed
          _closeScreen();
        },
      );
    } else if (callState.status == CallStatus.inCall) {
      // Active call controls
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // Mute button
          _buildControlButton(
            icon: callState.muted ? Icons.mic_off : Icons.mic,
            label: callState.muted ? 'Unmute' : 'Mute',
            color: callState.muted ? Colors.grey.shade700 : Colors.grey.shade700,
            onPressed: () {
              callNotifier.toggleMute();
            },
          ),
          // End call button
          _buildControlButton(
            icon: Icons.call_end,
            label: 'End',
            color: Colors.red,
            size: 70,
            onPressed: () {
              callNotifier.endCall();
            },
          ),
          // Speaker button
          _buildControlButton(
            icon: callState.speakerOn ? Icons.volume_up : Icons.volume_down,
            label: callState.speakerOn ? 'Speaker' : 'Speaker',
            color: callState.speakerOn ?Colors.grey.shade700 : Colors.grey.shade700,
            onPressed: () {
              callNotifier.toggleSpeaker();
            },
          ),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildControlButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onPressed,
    double size = 60,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              child: Icon(
                icon,
                color: Colors.white,
                size: size * 0.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}