import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no secrets in the app code', () {
    final secretPatterns = [
      RegExp(r'sb_secret_'),
      RegExp(r'service_role', caseSensitive: false),
      RegExp(r'MSG91_AUTH', caseSensitive: false),
      RegExp(r'whsec_'),
      RegExp(r'rzp_(live|test)_'),
      RegExp(r'GOCSPX-'), // a Google OAuth client secret
      RegExp(r'EDOX_APP_API_KEY'),
      RegExp(r'eyJhbGciOi'), // a JWT (e.g. a service role key)
    ];
    final hits = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final text = file.readAsStringSync();
      for (final pattern in secretPatterns) {
        if (pattern.hasMatch(text)) hits.add('${file.path}: ${pattern.pattern}');
      }
    }
    expect(hits, isEmpty);
  });

  test('the OTP login is gone', () {
    expect(File('lib/features/authentication/screens/otp/otp.dart').existsSync(), isFalse);
    final router = File('lib/routes/routes.dart').readAsStringSync();
    expect(router, isNot(contains("'/otp'")));
  });
}
