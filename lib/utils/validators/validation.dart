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
