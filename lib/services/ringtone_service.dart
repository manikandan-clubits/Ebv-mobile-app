import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'dart:io';

class RingtoneService {
  static final RingtoneService _instance = RingtoneService._internal();
  factory RingtoneService() => _instance;
  RingtoneService._internal();

  AudioPlayer? _audioPlayer;
  bool _isPlaying = false;
  Timer? _stopTimer;
  Timer? _vibrationTimer;

  Future<void> play() async {
    if (_isPlaying) {
      print('🔔 Ringtone already playing, skipping');
      return;
    }

    try {
      print('🔔 Starting ringtone...');
      _audioPlayer ??= AudioPlayer();

      // Set audio mode for calls
      await _audioPlayer!.setReleaseMode(ReleaseMode.loop);
      await _audioPlayer!.setVolume(0.8);
      print('🔔 Audio player configured');

      // Start vibration
      _startVibration();
      print('🔔 Vibration started');

      // Try to play ringtone from assets
      try {
        // AssetSource path should be relative to assets folder
        // Since file is at assets/audio/ringtone.mp3, use 'audio/ringtone.mp3'
        await _audioPlayer!.play(AssetSource('audio/ringtone.mp3'));
        _isPlaying = true;
        print('✅ Ringtone playing from assets');
      } catch (assetError) {
        print('⚠️ Ringtone asset error: $assetError');
        print('🔔 Trying system sound fallback...');
        
        // Fallback to system sound
        for (int i = 0; i < 3; i++) {
          SystemSound.play(SystemSoundType.alert);
          await Future.delayed(const Duration(milliseconds: 500));
        }
        _isPlaying = true;
        print('✅ Using system sound');
      }

      // Auto-stop after 30 seconds to prevent infinite ringing
      _stopTimer = Timer(const Duration(seconds: 30), () {
        print('⏰ Ringtone auto-stop after 30 seconds');
        stop();
      });
    } catch (e) {
      print('❌ Error playing ringtone: $e');
      // Final fallback to system sound
      try {
        SystemSound.play(SystemSoundType.alert);
        _isPlaying = true;
        print('✅ Using system sound fallback');
      } catch (e2) {
        print('❌ Error playing system sound: $e2');
      }
    }
  }

  void _startVibration() {
    _vibrationTimer?.cancel();
    _vibrationTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (_isPlaying) {
        HapticFeedback.vibrate();
      } else {
        timer.cancel();
      }
    });
  }

  Future<void> stop() async {
    if (!_isPlaying) {
      print('🔕 Ringtone not playing, nothing to stop');
      _vibrationTimer?.cancel();
      return;
    }

    try {
      print('🔕 Stopping ringtone...');
      _stopTimer?.cancel();
      _stopTimer = null;
      _vibrationTimer?.cancel();
      _vibrationTimer = null;

      await _audioPlayer?.stop();
      _isPlaying = false;
      print('✅ Ringtone stopped');

      // Small delay to ensure audio stops cleanly
      await Future.delayed(const Duration(milliseconds: 100));
    } catch (e) {
      print('❌ Error stopping ringtone: $e');
      _isPlaying = false; // Ensure flag is reset even on error
    }
  }

  void dispose() {
    _stopTimer?.cancel();
    _vibrationTimer?.cancel();
    _audioPlayer?.dispose();
    _audioPlayer = null;
    _isPlaying = false;
  }

  bool get isPlaying => _isPlaying;
}
