import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../screens/auth/email_login.dart';
import '../services/api_service.dart';
import '../services/storage_services.dart';

class ShoeAlert extends StatefulWidget {
  final String message;

  const ShoeAlert({super.key, required this.message});

  @override
  State<ShoeAlert> createState() => _ShoeAlertState();
}

class _ShoeAlertState extends State<ShoeAlert> {
  bool _isLoading = false;

  @override
  Widget build(BuildContext context) {
    return CupertinoAlertDialog(
      title: Text(
        'Are you sure you want to Logout?',
        style: TextStyle(fontSize: 18),
      ),
      content: Padding(
        padding: const EdgeInsets.only(top: 8.0),
        child: _isLoading
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 16),
                  const CupertinoActivityIndicator(
                    radius: 12,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Logging out...',
                    style: TextStyle(fontSize: 14),
                  ),
                ],
              )
            : Text('You will be returned to the login screen'),
      ),
      actions: [
        if (!_isLoading)
          CupertinoDialogAction(
            onPressed: () {
              Navigator.pop(context);
            },
            isDestructiveAction: true, // Red color for cancel
            child: Text('Cancel'),
          ),
        if (!_isLoading)
          CupertinoDialogAction(
            onPressed: () async {
              setState(() => _isLoading = true);
              await logoutUser(context);
            },
            isDefaultAction: true, // Green color for logout
            child: Text('Logout'),
          ),
      ],
    );
  }
}

// Function to show the exit confirmation dialog
Future<bool?> showExitConfirmationDialog(BuildContext context) {
  return showCupertinoDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return _ExitConfirmationDialog();
    },
  );
}

class _ExitConfirmationDialog extends StatefulWidget {
  @override
  State<_ExitConfirmationDialog> createState() => _ExitConfirmationDialogState();
}

class _ExitConfirmationDialogState extends State<_ExitConfirmationDialog> {
  bool _isLoading = false;

  @override
  Widget build(BuildContext context) {
    return CupertinoAlertDialog(
      title: const Text('Exit App'),
      content: Padding(
        padding: const EdgeInsets.only(top: 8.0),
        child: _isLoading
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 16),
                  const CupertinoActivityIndicator(
                    radius: 12,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Logging out...',
                    style: TextStyle(fontSize: 14),
                  ),
                ],
              )
            : const Text('Are you sure you want to exit the app?'),
      ),
      actions: [
        if (!_isLoading)
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.of(context).pop(false);
            },
            child: const Text('Cancel'),
          ),
        if (!_isLoading)
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              setState(() => _isLoading = true);
              await logoutUser(context);
            },
            child: const Text('Exit'),
          ),
      ],
    );
  }
}


Future<void> logoutUser(BuildContext context) async {
  debugPrint("🚪 logoutUser called");

  try {
    debugPrint("📡 Sending logout request to server...");
    final response = await ApiService().get('/user/logout', {});

    if (response.data == null) {
      debugPrint("⚠️ Empty response from logout API");
    } else {
      final encryptedData = response.data['encryptedData'];
      final iv = response.data['iv'];

      if (encryptedData == null || iv == null) {
        debugPrint("⚠️ Missing encryptedData or iv in response");
      } else {
        final decryptedResult = ApiService().decryptData(encryptedData, iv);
        debugPrint("✅ Server logout confirmed: $decryptedResult");
      }
    }

    // ✅ Clear all auth data
    debugPrint("🗑️ Clearing authentication data...");
    await _clearInvalidAuthData();
    debugPrint("✅ Authentication data cleared");

    // ✅ Navigate to SignIn & clear stack
    if (context.mounted) {
      debugPrint("📲 Navigating to login screen...");
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const SignIn()),
        (route) => false,
      );
      debugPrint("✅ Navigation complete");
    }
  } catch (e, stack) {
    debugPrint('❌ Logout error: $e');
    debugPrintStack(stackTrace: stack);

    // Still clear local data and navigate even if API call fails
    try {
      await _clearInvalidAuthData();
      if (context.mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const SignIn()),
          (route) => false,
        );
      }
    } catch (finalError) {
      debugPrint('❌ Error during fallback logout: $finalError');
    }
  }
}

Future<void> _clearInvalidAuthData() async {
  try {
    await StorageServices.delete("userInfo");
    await StorageServices.delete('accessToken');
  } catch (e) {}
}

