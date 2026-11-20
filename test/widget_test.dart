import 'package:edoxlms/app.dart';
import 'package:edoxlms/utils/local_storage/storage_utility.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax/iconsax.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pumpApp(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final localStorage = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(overrides: [localStorageProvider.overrideWithValue(localStorage)], child: const App()),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('start screen shows Admin and Administration options', (tester) async {
    await pumpApp(tester);

    expect(find.text('Welcome to EDOX Library'), findsOneWidget);
    expect(find.text('You are Admin'), findsOneWidget);
    expect(find.text('Administration? Click here'), findsOneWidget);
  });

  testWidgets('admin login validates the mobile number', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('You are Admin'));
    await tester.pumpAndSettle();
    expect(find.text('Admin login'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '12345');
    await tester.tap(find.text('Send OTP on WhatsApp'));
    await tester.pump();
    expect(find.text('Enter a valid 10-digit mobile number.'), findsOneWidget);
  });

  testWidgets('preview opens the five-tab app and switches theme', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('You are Admin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip to app (developer preview)'));
    await tester.pumpAndSettle();

    for (final tab in ['Home', 'Manage', 'Insights', 'Expenses', 'Settings']) {
      expect(find.text(tab), findsWidgets);
    }

    await tester.tap(find.byIcon(Iconsax.setting_2));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Dark'), 200);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
  });
}
