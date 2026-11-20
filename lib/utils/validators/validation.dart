/// VALIDATION CLASS
class XValidator {
  /// Empty Text Validation
  static String? validateEmptyText(String? fieldName, String? value) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName is required.';
    }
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
}
