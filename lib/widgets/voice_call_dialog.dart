// import 'dart:async';
// import 'dart:math';
// import 'package:flutter/material.dart';
// import 'package:flutter_riverpod/flutter_riverpod.dart';
// import '../provider/voice_call_provider.dart';
//
// class VoiceCallDialog extends ConsumerStatefulWidget {
//   const VoiceCallDialog({Key? key}) : super(key: key);
//
//   @override
//   ConsumerState<VoiceCallDialog> createState() => _VoiceCallDialogState();
// }
//
// class _VoiceCallDialogState extends ConsumerState<VoiceCallDialog>
//     with TickerProviderStateMixin {
//   Timer? _micWaveTimer;
//   List<double> _micBars = [6, 10, 14, 18, 14, 10, 6];
//   late AnimationController _pulseController;
//   late Animation<double> _pulseAnimation;
//
//   @override
//   void initState() {
//     super.initState();
//     _pulseController = AnimationController(
//       duration: const Duration(seconds: 2),
//       vsync: this,
//     )..repeat();
//
//     _pulseAnimation = Tween<double>(
//       begin: 0.8,
//       end: 1.2,
//     ).animate(CurvedAnimation(
//       parent: _pulseController,
//       curve: Curves.easeInOut,
//     ));
//
//     _startMicWaveAnimation();
//   }
//
//   @override
//   void dispose() {
//     _micWaveTimer?.cancel();
//     _pulseController.dispose();
//     super.dispose();
//   }
//
//   void _startMicWaveAnimation() {
//     _micWaveTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
//       if (mounted) {
//         setState(() {
//           final random = Random();
//           _micBars = List.generate(7, (index) {
//             final baseHeight = 4.0 + (index * 2.0);
//             final variation = random.nextDouble() * 20;
//             return baseHeight + variation;
//           });
//         });
//       }
//     });
//   }
//
//   Widget _buildMicWave() {
//     return Row(
//       mainAxisAlignment: MainAxisAlignment.center,
//       children: _micBars.asMap().entries.map((entry) {
//         return Container(
//           margin: const EdgeInsets.symmetric(horizontal: 2),
//           width: 6,
//           height: entry.value,
//           decoration: BoxDecoration(
//             color: const Color(0xFF4CAD61),
//             borderRadius: BorderRadius.circular(3),
//           ),
//         );
//       }).toList(),
//     );
//   }
//
//   Widget _buildConnectionStatusChip(ConnectionStatus status) {
//     Color chipColor;
//     String label;
//     IconData icon;
//
//     switch (status) {
//       case ConnectionStatus.connected:
//         chipColor = Colors.green;
//         label = 'Connected';
//         icon = Icons.signal_cellular_4_bar;
//         break;
//       case ConnectionStatus.failed:
//         chipColor = Colors.red;
//         label = 'Connection Failed';
//         icon = Icons.signal_cellular_connected_no_internet_0_bar;
//         break;
//       case ConnectionStatus.reconnecting:
//         chipColor = Colors.orange;
//         label = 'Reconnecting...';
//         icon = Icons.refresh;
//         break;
//       case ConnectionStatus.connecting:
//       default:
//         chipColor = Colors.blue;
//         label = 'Connecting...';
//         icon = Icons.signal_cellular_alt;
//         break;
//     }
//
//     final callState = ref.watch(voiceCallProvider);
//
//     return Chip(
//       avatar: Icon(icon, size: 16, color: Colors.white),
//       label: Text(
//         callState.connectionNote ?? label,
//         style: const TextStyle(
//           color: Colors.white,
//           fontWeight: FontWeight.bold,
//           fontSize: 12,
//         ),
//       ),
//       backgroundColor: chipColor,
//     );
//   }
//
//   @override
//   Widget build(BuildContext context) {
//     final callState = ref.watch(voiceCallProvider);
//     final callNotifier = ref.read(voiceCallProvider.notifier);
//
//     print('🎨 Dialog build: status=${callState.status}, remoteUser=${callState.remoteUserName}');
//
//     if (callState.status == CallStatus.idle) {
//       print('🎨 Dialog: Status is idle, returning SizedBox.shrink()');
//       return const SizedBox.shrink();
//     }
//
//     print('🎨 Dialog: Status is ${callState.status}, SHOWING DIALOG NOW');
//     print('🎨 Dialog: Building Dialog widget with ${callState.remoteUserName}');
//
//     return Dialog(
//       backgroundColor: Colors.transparent,
//       shape: RoundedRectangleBorder(
//         borderRadius: BorderRadius.circular(20),
//       ),
//       child: Container(
//         padding: const EdgeInsets.all(24),
//         decoration: BoxDecoration(
//           borderRadius: BorderRadius.circular(28),
//           color: const Color(0xFF0B141A), // WhatsApp Deep Dark
//           border: Border.all(color: Colors.white, width: 3), // DEBUG: Red border to make it visible
//           boxShadow: [
//             BoxShadow(
//               color: Colors.black.withOpacity(0.5),
//               blurRadius: 20,
//               spreadRadius: 5,
//             ),
//           ],
//         ),
//         child: Column(
//           mainAxisSize: MainAxisSize.min,
//           children: [
//             // Avatar with pulse animation for incoming calls
//             AnimatedBuilder(
//               animation: _pulseAnimation,
//               builder: (context, child) {
//                 return Stack(
//                   alignment: Alignment.center,
//                   children: [
//                     if (callState.status == CallStatus.incoming)
//                       Container(
//                         width: 120 * _pulseAnimation.value,
//                         height: 120 * _pulseAnimation.value,
//                         decoration: BoxDecoration(
//                           shape: BoxShape.circle,
//                           color: const Color(0xFF25D366).withOpacity(0.1),
//                         ),
//                       ),
//                     Container(
//                       width: 90,
//                       height: 90,
//                       decoration: BoxDecoration(
//                         shape: BoxShape.circle,
//                         color: const Color(0xFF232D36),
//                         border: Border.all(
//                           color: const Color(0xFF25D366).withOpacity(0.5),
//                           width: 2,
//                         ),
//                         image: const DecorationImage(
//                           image: AssetImage(
//                               'assets/images/profile.png'), // Fallback
//                           fit: BoxFit.cover,
//                           opacity: 0.5,
//                         ),
//                       ),
//                       child: const Icon(
//                         Icons.person,
//                         size: 50,
//                         color: Colors.white70,
//                       ),
//                     ),
//                   ],
//                 );
//               },
//             ),
//
//             const SizedBox(height: 16),
//
//             // User name
//             Text(
//               callState.isCaller
//                   ? (callState.remoteUserName ?? 'User')
//                   : (callState.callerName ?? 'User'),
//               style: const TextStyle(
//                 fontSize: 20,
//                 fontWeight: FontWeight.bold,
//                 color: Colors.white,
//               ),
//               textAlign: TextAlign.center,
//             ),
//
//             const SizedBox(height: 8),
//
//             // Call status text
//             Text(
//               _getStatusText(callState.status, callState.isCaller),
//               style: TextStyle(
//                 fontSize: 14,
//                 color: Colors.white.withOpacity(0.8),
//               ),
//               textAlign: TextAlign.center,
//             ),
//
//             const SizedBox(height: 16),
//
//             // Connection status chip (only during call)
//             if (callState.status == CallStatus.inCall) ...[
//               _buildConnectionStatusChip(callState.connectionStatus),
//             ],
//
//             const SizedBox(height: 12),
//
//             // Encryption notice
//             // Row(
//             //   mainAxisAlignment: MainAxisAlignment.center,
//             //   children: [
//             //     Icon(Icons.lock,
//             //         size: 10, color: Colors.white.withOpacity(0.5)),
//             //     const SizedBox(width: 4),
//             //     Text(
//             //       'End-to-end encrypted',
//             //       style: TextStyle(
//             //         fontSize: 10,
//             //         color: Colors.white.withOpacity(0.5),
//             //         letterSpacing: 0.5,
//             //       ),
//             //     ),
//             //   ],
//             // ),
//
//             const SizedBox(height: 24),
//
//             // Mic wave animation (only during call)
//             if (callState.status == CallStatus.inCall && !callState.muted) ...[
//               Container(
//                 height: 40,
//                 child: _buildMicWave(),
//               ),
//               const SizedBox(height: 16),
//             ],
//
//             // Muted indicator
//             if (callState.status == CallStatus.inCall && callState.muted) ...[
//               Container(
//                 padding:
//                     const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
//                 decoration: BoxDecoration(
//                   color: Colors.red.withOpacity(0.2),
//                   borderRadius: BorderRadius.circular(20),
//                   border: Border.all(color: Colors.red, width: 1),
//                 ),
//                 child: const Row(
//                   mainAxisSize: MainAxisSize.min,
//                   children: [
//                     Icon(Icons.mic_off, color: Colors.red, size: 16),
//                     SizedBox(width: 4),
//                     Text(
//                       'Muted',
//                       style: TextStyle(color: Colors.red, fontSize: 12),
//                     ),
//                   ],
//                 ),
//               ),
//               const SizedBox(height: 16),
//             ],
//
//             // Action buttons
//             _buildActionButtons(callState, callNotifier),
//           ],
//         ),
//       ),
//     );
//   }
//
//   String _getStatusText(CallStatus status, bool isCaller) {
//     switch (status) {
//       case CallStatus.incoming:
//         return 'VOICE CALL';
//       case CallStatus.calling:
//         return 'CALLING...';
//       case CallStatus.connecting:
//         return 'CONNECTING...';
//       case CallStatus.inCall:
//         return 'ACTIVE CALL';
//       case CallStatus.ended:
//         return 'CALL ENDED';
//       case CallStatus.idle:
//       default:
//         return '';
//     }
//   }
//
//   Widget _buildActionButtons(
//       VoiceCallState callState, VoiceCallNotifier callNotifier) {
//     if (callState.status == CallStatus.incoming) {
//       return Row(
//         mainAxisAlignment: MainAxisAlignment.spaceEvenly,
//         children: [
//           _buildOverlayControlButton(
//             onPressed: () => callNotifier.acceptCall(),
//             icon: Icons.call,
//             isActive: false,
//             activeColor: const Color(0xFF25D366),
//             isAcceptButton: true,
//             label: 'Accept',
//           ),
//           _buildOverlayControlButton(
//             onPressed: () => callNotifier.rejectCall(),
//             icon: Icons.call_end,
//             isActive: false,
//             activeColor: const Color(0xFFFF3B30),
//             isEndButton: true,
//             label: 'Decline',
//           ),
//         ],
//       );
//     } else if (callState.status == CallStatus.inCall) {
//       return Row(
//         mainAxisAlignment: MainAxisAlignment.spaceEvenly,
//         children: [
//           _buildOverlayControlButton(
//             onPressed: () => callNotifier.toggleMute(),
//             icon: callState.muted ? Icons.mic_off : Icons.mic,
//             isActive: callState.muted,
//             activeColor: Colors.white,
//             label: 'Mute',
//           ),
//           _buildOverlayControlButton(
//             onPressed: () => callNotifier.endCall(),
//             icon: Icons.call_end,
//             isActive: false,
//             activeColor: const Color(0xFFFF3B30),
//             isEndButton: true,
//             label: 'End',
//           ),
//           _buildOverlayControlButton(
//             onPressed: () => callNotifier.toggleSpeaker(),
//             icon: callState.speakerOn ? Icons.volume_up : Icons.volume_down,
//             isActive: callState.speakerOn,
//             activeColor: Colors.white,
//             label: 'Speaker',
//           ),
//         ],
//       );
//     } else {
//       return Center(
//         child: _buildOverlayControlButton(
//           onPressed: () => callNotifier.endCall(),
//           icon: Icons.call_end,
//           isActive: false,
//           activeColor: const Color(0xFFFF3B30),
//           isEndButton: true,
//           label: 'Cancel',
//         ),
//       );
//     }
//   }
//
//   Widget _buildOverlayControlButton({
//     required VoidCallback onPressed,
//     required IconData icon,
//     required bool isActive,
//     required Color activeColor,
//     bool isEndButton = false,
//     bool isAcceptButton = false,
//     required String label,
//   }) {
//     Color btnColor;
//     Color iconColor;
//
//     if (isEndButton) {
//       btnColor = const Color(0xFFFF3B30);
//       iconColor = Colors.white;
//     } else if (isAcceptButton) {
//       btnColor = const Color(0xFF25D366);
//       iconColor = Colors.white;
//     } else {
//       btnColor = isActive ? Colors.white : Colors.white.withOpacity(0.1);
//       iconColor = isActive ? Colors.black : Colors.white;
//     }
//
//     return Column(
//       mainAxisSize: MainAxisSize.min,
//       children: [
//         Container(
//           width: 56,
//           height: 56,
//           decoration: BoxDecoration(
//             shape: BoxShape.circle,
//             color: btnColor,
//           ),
//           child: IconButton(
//             onPressed: onPressed,
//             icon: Icon(icon, color: iconColor, size: 28),
//           ),
//         ),
//         const SizedBox(height: 8),
//         Text(
//           label,
//           style: TextStyle(
//             color: Colors.white.withOpacity(0.7),
//             fontSize: 11,
//           ),
//         ),
//       ],
//     );
//   }
// }
