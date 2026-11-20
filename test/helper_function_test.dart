import 'package:edoxlms/utils/helpers/helper_function.dart';
import 'package:edoxlms/utils/validators/validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('XHelperFunctions.formatRupees', () {
    test('uses Indian digit grouping', () {
      expect(XHelperFunctions.formatRupees(1500), '₹1,500');
      expect(XHelperFunctions.formatRupees(150000), '₹1,50,000');
    });

    test('shows paise only when present', () {
      expect(XHelperFunctions.formatRupees(99.5), '₹99.50');
      expect(XHelperFunctions.formatRupees(0), '₹0');
    });
  });

  test('XHelperFunctions.toIndiaTime adds 5h30m to UTC', () {
    final ist = XHelperFunctions.toIndiaTime(DateTime.utc(2026, 11, 20, 20, 0));
    expect(ist.day, 21);
    expect(ist.hour, 1);
    expect(ist.minute, 30);
  });

  test('XHelperFunctions.greeting covers morning, afternoon and evening', () {
    DateTime at(int hour) => DateTime.utc(2026, 1, 1, hour);
    expect(XHelperFunctions.greeting(at(4)), 'Good evening');
    expect(XHelperFunctions.greeting(at(5)), 'Good morning');
    expect(XHelperFunctions.greeting(at(12)), 'Good afternoon');
    expect(XHelperFunctions.greeting(at(17)), 'Good evening');
  });

  test('XValidator.validatePhoneNumber', () {
    expect(XValidator.validatePhoneNumber('9876543210'), isNull);
    expect(XValidator.validatePhoneNumber(' 6123456789 '), isNull);
    expect(XValidator.validatePhoneNumber(''), 'Mobile number is required.');
    expect(XValidator.validatePhoneNumber('5876543210'), 'Enter a valid 10-digit mobile number.');
    expect(XValidator.validatePhoneNumber('987654321'), 'Enter a valid 10-digit mobile number.');
  });
}
