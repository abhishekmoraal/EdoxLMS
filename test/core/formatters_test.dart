import 'package:edoxlms/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatRupees', () {
    test('uses Indian digit grouping', () {
      expect(formatRupees(1500), '₹1,500');
      expect(formatRupees(150000), '₹1,50,000');
    });

    test('shows paise only when present', () {
      expect(formatRupees(99.5), '₹99.50');
      expect(formatRupees(0), '₹0');
    });
  });

  test('toIndiaTime adds 5h30m to UTC', () {
    final ist = toIndiaTime(DateTime.utc(2026, 11, 20, 20, 0));
    expect(ist.day, 21);
    expect(ist.hour, 1);
    expect(ist.minute, 30);
  });

  test('greetingFor covers morning, afternoon and evening', () {
    DateTime at(int hour) => DateTime.utc(2026, 1, 1, hour);
    expect(greetingFor(at(4)), 'Good evening');
    expect(greetingFor(at(5)), 'Good morning');
    expect(greetingFor(at(11)), 'Good morning');
    expect(greetingFor(at(12)), 'Good afternoon');
    expect(greetingFor(at(16)), 'Good afternoon');
    expect(greetingFor(at(17)), 'Good evening');
  });

  test('isValidIndianMobile', () {
    expect(isValidIndianMobile('9876543210'), isTrue);
    expect(isValidIndianMobile(' 6123456789 '), isTrue);
    expect(isValidIndianMobile('5876543210'), isFalse);
    expect(isValidIndianMobile('987654321'), isFalse);
    expect(isValidIndianMobile('98765432100'), isFalse);
  });
}
