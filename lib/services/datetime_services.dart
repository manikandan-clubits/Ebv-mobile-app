import 'package:intl/intl.dart';

String formatTime(DateTime time) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  final messageDate = DateTime(time.year, time.month, time.day);

  if (messageDate == today) {
    return DateFormat('HH:mm').format(time);
  } else if (messageDate == yesterday) {
    return 'Yesterday';
  } else if (now.difference(time).inDays < 7) {
    return DateFormat('EEE').format(time);
  } else {
    return DateFormat('MMM dd').format(time);
  }
}

String formatTimeWithAll(DateTime? dateTime) {
  if (dateTime == null) return '';

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));
  final messageDate = DateTime(dateTime.year, dateTime.month, dateTime.day);

  final timeFormat = DateFormat('h:mm a');

  if (messageDate == today) {
    return 'Today, ${timeFormat.format(dateTime)}';
  } else if (messageDate == yesterday) {
    return 'Yesterday, ${timeFormat.format(dateTime)}';
  } else {
    final dateFormat = DateFormat('MMM d, yyyy');
    return '${dateFormat.format(dateTime)}, ${timeFormat.format(dateTime)}';
  }
}
