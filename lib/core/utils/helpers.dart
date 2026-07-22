import 'package:intl/intl.dart';
import '../constants/app_constants.dart';

class Helpers {
  Helpers._();

  static String formatTime(DateTime dateTime) => DateFormat(AppConstants.timeFormat).format(dateTime);

  static String formatDate(DateTime dateTime) => DateFormat(AppConstants.dateFormat).format(dateTime);

  static String formatFullDate(DateTime dateTime) => DateFormat(AppConstants.fullDateFormat).format(dateTime);

  static String formatDateTime(DateTime dateTime) => DateFormat(AppConstants.dateTimeFormat).format(dateTime);

  static String getRelativeTime(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inSeconds < 60) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}d ago';
    } else {
      return formatDate(dateTime);
    }
  }

  static String getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) {
      return 'Good morning';
    } else if (hour < 17) {
      return 'Good afternoon';
    } else {
      return 'Good evening';
    }
  }

  static String formatReading(double value, String unit) => '${value.toStringAsFixed(1)} $unit';
}
