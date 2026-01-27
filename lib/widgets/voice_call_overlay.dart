import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../provider/voice_call_provider.dart';
import '../screens/voip/voice_call_screen.dart';

// Global manager for voice call navigation
class VoiceCallManager {
  static bool _isNavigating = false;
  static bool _hasActiveScreen = false;

  static void showCallScreen(BuildContext context) {
    if (_isNavigating || _hasActiveScreen) {
      return;
    }

    try {
      _isNavigating = true;
      _hasActiveScreen = true;

      // Use root navigator to ensure call screen is on top of everything
      Navigator.of(context, rootNavigator: true).pushNamed(
          '/voice-call'
      ).then((_) {
        _isNavigating = false;
        _hasActiveScreen = false;
      }).catchError((error) {
        _isNavigating = false;
        _hasActiveScreen = false;
      });

    } catch (e, stackTrace) {
      _isNavigating = false;
      _hasActiveScreen = false;
    }
  }

  static bool get isNavigating => _isNavigating;
  static bool get hasActiveScreen => _hasActiveScreen;
  
  static void reset() {
    _isNavigating = false;
    _hasActiveScreen = false;
  }
}

// Consumer widget to automatically manage call screen navigation
class VoiceCallOverlayManager extends ConsumerStatefulWidget {
  final Widget child;

  const VoiceCallOverlayManager({
    Key? key,
    required this.child,
  }) : super(key: key);

  @override
  ConsumerState<VoiceCallOverlayManager> createState() => _VoiceCallOverlayManagerState();
}

class _VoiceCallOverlayManagerState extends ConsumerState<VoiceCallOverlayManager> {
  CallStatus? _lastCallStatus;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    VoiceCallManager.reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final callState = ref.watch(voiceCallProvider);

    // Manage call screen navigation based on call status
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        print('🎭 Call Manager: Not mounted, skipping');
        return;
      }

      if (_lastCallStatus != callState.status) {

        if (callState.status != CallStatus.idle && !VoiceCallManager.hasActiveScreen) {
          try {
            VoiceCallManager.showCallScreen(context);
          } catch (e) {
          }
        } else {
          print('🎭 Call Manager: No action needed (status=${callState.status}, hasActiveScreen=${VoiceCallManager.hasActiveScreen})');
        }
        _lastCallStatus = callState.status;
      } else {}
    });

    return widget.child;
  }
}