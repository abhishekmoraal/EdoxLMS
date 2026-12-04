import 'package:edoxlms/common/widgets/layouts/menu_grid.dart';
import 'package:edoxlms/features/administration/screens/dashboard/dashboard.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/manage/screens/manage/manage.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'admin_controls_test.dart' show pumpAdmin;
import 'helpers/test_app.dart';

LibraryModel owner() => LibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Shiv Library',
  'is_trial': true,
  'access_until': DateTime.now().add(const Duration(days: 20)).toUtc().toIso8601String(),
  'role': 'owner',
});

/// The left edges of the cards in the first row.
List<double> firstRowLefts(WidgetTester tester, List<String> titles) {
  final rects = [for (final t in titles) tester.getRect(find.text(t))];
  final top = rects.first.top;
  return [
    for (final r in rects)
      if ((r.top - top).abs() < 2) r.left,
  ];
}

void main() {
  for (final width in [320.0, 360.0, 412.0]) {
    for (final dark in [false, true]) {
      testWidgets('Manage: at least 2 cards per row at $width px (${dark ? 'dark' : 'light'})', (tester) async {
        tester.view
          ..physicalSize = Size(width, 900)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [...await baseOverrides(), currentLibraryProvider.overrideWithValue(owner())],
            child: MaterialApp(theme: dark ? XAppTheme.darkTheme : XAppTheme.lightTheme, home: const ManageScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(XMenuGrid), findsOneWidget);
        // Members and Seats share the first row.
        expect(firstRowLefts(tester, ['Members', 'Seats']), hasLength(2));
        for (final title in ['Members', 'Seats', 'Lockers', 'Attendance', 'Reminders', 'Announcements']) {
          expect(find.text(title), findsOneWidget, reason: title);
        }
      });
    }
  }

  for (final width in [320.0, 412.0]) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('Administration: menu cards 2 per row at $width px (${mode.name})', (tester) async {
        await pumpAdmin(tester, const AdministrationDashboardScreen(), mode: mode, width: width);
        await tester.scrollUntilVisible(find.text('All libraries'), 300, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(firstRowLefts(tester, ['All libraries', 'Revenue analytics']), hasLength(2));
        await tester.scrollUntilVisible(
          find.text('Export all libraries'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Export all libraries'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('wide screens get more columns', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: XMenuGrid(
            scrollable: true,
            items: [
              for (var i = 0; i < 6; i++)
                XMenuGridItem(
                  icon: Icons.star,
                  title: 'Item $i',
                  subTitle: 'Details',
                  color: Colors.green,
                  onTap: () {},
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(firstRowLefts(tester, [for (var i = 0; i < 6; i++) 'Item $i']), hasLength(6));
  });
}
