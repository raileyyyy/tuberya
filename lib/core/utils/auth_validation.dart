/// Registration checks shared by forms and service entry points.
class AuthValidation {
  AuthValidation._();

  static String? name(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Name is required.';
    if (text.length < 2 || text.length > 80) {
      return 'Name must contain 2–80 characters.';
    }
    if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)) {
      return 'Remove control characters from your name.';
    }
    return null;
  }

  static String? email(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Email is required.';
    if (text.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@.]+(?:\.[^\s@.]+)+$').hasMatch(text)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  static String? password(String? value) {
    final text = value ?? '';
    if (text.length < 8 ||
        text.length > 128 ||
        !RegExp(r'[A-Za-z]').hasMatch(text) ||
        !RegExp(r'\d').hasMatch(text)) {
      return 'Use 8–128 characters with at least one letter and one number.';
    }
    return null;
  }

  static String? phone(String? value) {
    if (!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(value?.trim() ?? '')) {
      return 'Use the international format, e.g. +639171234567.';
    }
    return null;
  }

  static String? smsCode(String? value) =>
      RegExp(r'^\d{6}$').hasMatch(value?.trim() ?? '')
      ? null
      : 'Enter the six-digit verification code.';
}
