import 'package:edoxlms/utils/helpers/export_helper.dart';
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

  test('toIndiaTime adds 5h30m to UTC', () {
    final ist = XHelperFunctions.toIndiaTime(DateTime.utc(2026, 11, 20, 20, 0));
    expect(ist.day, 21);
    expect(ist.hour, 1);
    expect(ist.minute, 30);
  });

  test('greeting covers morning, afternoon and evening', () {
    DateTime at(int hour) => DateTime.utc(2026, 1, 1, hour);
    expect(XHelperFunctions.greeting(at(4)), 'Good evening');
    expect(XHelperFunctions.greeting(at(5)), 'Good morning');
    expect(XHelperFunctions.greeting(at(12)), 'Good afternoon');
    expect(XHelperFunctions.greeting(at(17)), 'Good evening');
  });

  test('planEndDate: paid on the 15th for 1 month is valid till the 14th next month', () {
    expect(XHelperFunctions.planEndDate(DateTime(2026, 11, 15), 1), DateTime(2026, 12, 14));
    expect(XHelperFunctions.planEndDate(DateTime(2026, 11, 20), 3), DateTime(2027, 2, 19));
    expect(XHelperFunctions.planEndDate(DateTime(2026, 1, 1), 12), DateTime(2026, 12, 31));
  });

  group('slotsOverlap (same rule as the database)', () {
    test('day slots', () {
      expect(XHelperFunctions.slotsOverlap('08:00:00', '22:00:00', '08:00:00', '14:00:00'), isTrue);
      expect(XHelperFunctions.slotsOverlap('08:00:00', '14:00:00', '14:00:00', '22:00:00'), isFalse);
      expect(XHelperFunctions.slotsOverlap('08:00:00', '14:00:00', '13:00:00', '18:00:00'), isTrue);
    });

    test('night slots crossing midnight', () {
      expect(XHelperFunctions.slotsOverlap('22:00:00', '06:00:00', '05:00:00', '09:00:00'), isTrue);
      expect(XHelperFunctions.slotsOverlap('22:00:00', '06:00:00', '08:00:00', '22:00:00'), isFalse);
      expect(XHelperFunctions.slotsOverlap('20:00:00', '02:00:00', '23:00:00', '05:00:00'), isTrue);
    });
  });

  test('formatPhone and formatTime', () {
    expect(XHelperFunctions.formatPhone('9876543210'), '+91 98765 43210');
    expect(XHelperFunctions.formatPhone('919876543210'), '+91 98765 43210');
    expect(XHelperFunctions.formatTime('14:30:00'), '2:30 PM');
  });

  group('XValidator', () {
    test('phone numbers', () {
      expect(XValidator.validatePhoneNumber('9876543210'), isNull);
      expect(XValidator.validatePhoneNumber(''), 'Mobile number is required.');
      expect(XValidator.validatePhoneNumber('5876543210'), 'Enter a valid 10-digit mobile number.');
      expect(XValidator.validateOptionalPhone(''), isNull);
      expect(XValidator.validateOptionalPhone('123'), isNotNull);
    });

    test('Aadhaar uses the Verhoeff check digit', () {
      expect(XValidator.validateOptionalAadhaar(null), isNull);
      expect(XValidator.validateOptionalAadhaar('234567890124'), isNull);
      expect(XValidator.validateOptionalAadhaar('2345 6789 0124'), isNull);
      expect(XValidator.validateOptionalAadhaar('234567890125'), isNotNull); // wrong check digit
      expect(XValidator.validateOptionalAadhaar('123456789012'), isNotNull); // starts with 1
    });

    test('email and amounts', () {
      expect(XValidator.validateOptionalEmail('a@b.in'), isNull);
      expect(XValidator.validateOptionalEmail('not-an-email'), isNotNull);
      expect(XValidator.validateAmount('Fee', '0'), isNotNull);
      expect(XValidator.validateAmount('Fee', '0', allowZero: true), isNull);
      expect(XValidator.validateAmount('Fee', 'abc'), isNotNull);
    });
  });

  test('CSV export quotes commas, quotes and new lines', () {
    final csv = XExportHelper.toCsv(
      ['Name', 'Notes'],
      [
        ['Ravi, Kumar', 'said "hi"'],
        ['Asha', 'line1\nline2'],
      ],
    );
    expect(csv, 'Name,Notes\n"Ravi, Kumar","said ""hi"""\nAsha,"line1\nline2"\n');
  });
}
