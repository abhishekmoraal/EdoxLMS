/// VALIDATION CLASS
class XValidator {
  /// Empty Text Validation
  static String? validateEmptyText(String? fieldName, String? value) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName is required.';
    }
    return null;
  }

  static String? validateMinLength(String fieldName, String? value, int min) {
    if (value == null || value.trim().isEmpty) return '$fieldName is required.';
    if (value.trim().length < min) return '$fieldName must be at least $min characters.';
    return null;
  }

  /// Indian mobile number: 10 digits starting with 6, 7, 8 or 9
  static String? validatePhoneNumber(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Mobile number is required.';
    }
    final phoneRegExp = RegExp(r'^[6-9]\d{9}$');
    if (!phoneRegExp.hasMatch(value.trim())) {
      return 'Enter a valid 10-digit mobile number.';
    }
    return null;
  }

  /// Optional mobile number
  static String? validateOptionalPhone(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return validatePhoneNumber(value);
  }

  /// Required email (a member's email is their ID in the EDOX student app).
  static String? validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) return 'Email is required.';
    return validateOptionalEmail(value);
  }

  /// Password strength: at least 8 characters with an upper case letter, a lower case letter and a number.
  static String? validatePassword(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Password is required.';
    final missing = passwordRules.entries.where((e) => !e.value.hasMatch(v)).map((e) => e.key).toList();
    return missing.isEmpty ? null : 'Password needs ${missing.join(', ')}.';
  }

  /// The rules of [validatePassword], in the words shown to the user.
  static final passwordRules = {
    'at least 8 characters': RegExp(r'^.{8,}$'),
    'an upper case letter': RegExp(r'[A-Z]'),
    'a lower case letter': RegExp(r'[a-z]'),
    'a number': RegExp(r'[0-9]'),
  };

  /// 0 = empty, 1 = weak, 2 = fair, 3 = good, 4 = strong. Strong needs every rule plus a symbol or 12+ characters.
  static int passwordStrength(String value) {
    if (value.isEmpty) return 0;
    final met = passwordRules.values.where((r) => r.hasMatch(value)).length;
    if (met < 4) return met <= 2 ? 1 : 2;
    return RegExp(r'[^A-Za-z0-9]').hasMatch(value) || value.length >= 12 ? 4 : 3;
  }

  /// "Confirm password" must match.
  static String? validateConfirmPassword(String? value, String password) {
    if ((value ?? '').isEmpty) return 'Confirm your password.';
    return value == password ? null : 'Passwords do not match.';
  }

  /// Optional email
  static String? validateOptionalEmail(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim())) return 'Invalid email address.';
    return null;
  }

  /// Optional Aadhaar: 12 digits, not starting with 0 or 1, with a valid Verhoeff check digit.
  static String? validateOptionalAadhaar(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final digits = value.replaceAll(' ', '');
    if (!RegExp(r'^[2-9]\d{11}$').hasMatch(digits) || !_verhoeffValid(digits)) {
      return 'Enter a valid 12-digit Aadhaar number.';
    }
    return null;
  }

  /// Amount in rupees (0 allowed when [allowZero]).
  static String? validateAmount(String? fieldName, String? value, {bool allowZero = false}) {
    if (value == null || value.trim().isEmpty) return '$fieldName is required.';
    final number = double.tryParse(value.trim());
    if (number == null || number < 0 || (!allowZero && number == 0)) return 'Enter a valid $fieldName.';
    return null;
  }

  /// Whole number between [min] and [max].
  static String? validateInt(String fieldName, String? value, int min, int max) {
    final number = int.tryParse((value ?? '').trim());
    if (number == null || number < min || number > max) return '$fieldName must be between $min and $max.';
    return null;
  }

  /// An IPv4 address like 192.168.1.201 (empty is allowed when [required] is false).
  static String? validateIpv4(String? value, {bool required = false}) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return required ? 'Enter the device IP address.' : null;
    final parts = text.split('.');
    final valid =
        parts.length == 4 && parts.every((p) => RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(p) && int.parse(p) <= 255);
    return valid ? null : 'Enter a valid IP address, like 192.168.1.201.';
  }

  /// A port number from 1 to 65535 (empty is allowed).
  static String? validatePort(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return null;
    final port = int.tryParse(text);
    return port == null || port < 1 || port > 65535 ? 'The port must be a number from 1 to 65535.' : null;
  }

  static const _d = [
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
    [1, 2, 3, 4, 0, 6, 7, 8, 9, 5],
    [2, 3, 4, 0, 1, 7, 8, 9, 5, 6],
    [3, 4, 0, 1, 2, 8, 9, 5, 6, 7],
    [4, 0, 1, 2, 3, 9, 5, 6, 7, 8],
    [5, 9, 8, 7, 6, 0, 4, 3, 2, 1],
    [6, 5, 9, 8, 7, 1, 0, 4, 3, 2],
    [7, 6, 5, 9, 8, 2, 1, 0, 4, 3],
    [8, 7, 6, 5, 9, 3, 2, 1, 0, 4],
    [9, 8, 7, 6, 5, 4, 3, 2, 1, 0],
  ];
  static const _p = [
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
    [1, 5, 7, 6, 2, 8, 3, 0, 9, 4],
    [5, 8, 0, 3, 7, 9, 6, 1, 4, 2],
    [8, 9, 1, 6, 0, 4, 3, 5, 2, 7],
    [9, 4, 5, 3, 1, 2, 6, 8, 7, 0],
    [4, 2, 8, 6, 5, 7, 3, 9, 0, 1],
    [2, 7, 9, 3, 8, 0, 6, 4, 1, 5],
    [7, 0, 4, 6, 9, 1, 3, 2, 5, 8],
  ];

  static bool _verhoeffValid(String number) {
    var c = 0;
    final digits = number.split('').reversed.map(int.parse).toList();
    for (var i = 0; i < digits.length; i++) {
      c = _d[c][_p[i % 8][digits[i]]];
    }
    return c == 0;
  }
}
