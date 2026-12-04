import 'package:edoxlms/app.dart';
import 'package:edoxlms/data/repositories/guest/demo_data.dart';
import 'package:edoxlms/data/repositories/guest/guest_mode.dart';
import 'package:edoxlms/features/authentication/controllers/auth_controller.dart';
import 'package:edoxlms/features/authentication/models/user_roles.dart';
import 'package:edoxlms/features/dashboard/controllers/dashboard_controller.dart';
import 'package:edoxlms/features/dashboard/models/dashboard_models.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/routes/app_router.dart';
import 'package:edoxlms/routes/routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

/// Stands in for the Supabase session: null = signed out.
final fakeUserProvider = NotifierProvider<FakeUser, String?>(FakeUser.new);

class FakeUser extends Notifier<String?> {
  @override
  String? build() => null;

  void signIn() => state = 'user-1';

  void signOut() => state = null;
}

LibraryModel library() => LibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Priyas Library',
  'address': 'Main Road',
  'is_trial': true,
  'access_until': DateTime.now().add(const Duration(days: 20)).toUtc().toIso8601String(),
  'role': 'owner',
  'permissions': <String, bool>{},
});

Future<ProviderContainer> pumpSignedOutApp(WidgetTester tester, {required List<LibraryModel> libraries}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await baseOverrides(),
        currentUserIdProvider.overrideWith((ref) => ref.watch(fakeUserProvider)),
        // Like the real provider: the demo library while signed out (Guest mode), loaded from the server (with a
        // delay) after login. One login: the roles come from the same libraries (owner of each).
        myRolesProvider.overrideWith((ref) async {
          if (ref.watch(currentUserIdProvider) == null) return XDemoData.roles;
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return UserRoles(
            owned: [for (final l in libraries) RoleLibrary(id: l.id, name: l.name)],
          );
        }),
        myLibrariesProvider.overrideWith((ref) async {
          if (ref.watch(currentUserIdProvider) == null) {
            return [LibraryModel.fromJson(XDemoData.libraryJson(DateTime.now()))];
          }
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return libraries;
        }),
        dashboardProvider.overrideWith(
          (ref) async => DashboardSummary.fromJson({
            'can_see_money': true,
            'total_members': 1,
            'active_members': 1,
            'total_seats': 10,
            'expired_plans': 0,
          }),
        ),
        notificationsProvider.overrideWith((ref) async => const []),
      ],
      child: const App(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
}

void main() {
  testWidgets('an owner with a library lands on Home after login, not on library setup', (tester) async {
    final container = await pumpSignedOutApp(tester, libraries: [library()]);
    expect(find.byKey(const ValueKey('guest_banner')), findsOneWidget); // Guest mode first, no login wall

    container.read(fakeUserProvider.notifier).signIn();
    await tester.pumpAndSettle();

    expect(find.text('Priyas Library'), findsOneWidget); // Home header
    expect(find.byKey(const ValueKey('guest_banner')), findsNothing); // the real library, no demo
    expect(find.text('Create your library'), findsNothing);
    expect(find.text('Add a new library'), findsNothing);
  });

  testWidgets('a new owner without a library is asked to set one up', (tester) async {
    final container = await pumpSignedOutApp(tester, libraries: const []);

    container.read(fakeUserProvider.notifier).signIn();
    await tester.pumpAndSettle();

    expect(find.text('Create your library'), findsOneWidget);
    expect(find.text('Are you staff? Ask your library owner to add your email, then sign in with it.'), findsOneWidget);
  });

  testWidgets('a page opened while the app is loading (web refresh / deep link) opens after loading, not Home', (
    tester,
  ) async {
    final container = await pumpSignedOutApp(tester, libraries: [library()]);
    container.read(fakeUserProvider.notifier).signIn();
    await tester.pump(); // libraries are loading now
    container.read(appRouterProvider).go(XRoutes.settings);
    await tester.pumpAndSettle();

    final router = container.read(appRouterProvider);
    expect(router.routeInformationProvider.value.uri.path, XRoutes.settings);
    expect(find.text('Library profile'), findsOneWidget);
  });

  testWidgets('a guest asked to create an account comes back to that screen after signing in', (tester) async {
    final container = await pumpSignedOutApp(tester, libraries: [library()]);
    final router = container.read(appRouterProvider);
    // The guest tapped a save on a demo member (its id is dropped: the member list is kept).
    container.read(guestReturnProvider.notifier).remember('/manage/members/demo-member-3');
    router.go(XRoutes.login);
    await tester.pumpAndSettle();

    container.read(fakeUserProvider.notifier).signIn();
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/manage/members');

    router.go(XRoutes.home); // moving on forgets it
    await tester.pumpAndSettle();
    expect(container.read(guestReturnProvider), isNull);
  });

  testWidgets('signing out goes back to Guest mode on Home', (tester) async {
    final container = await pumpSignedOutApp(tester, libraries: [library()]);
    container.read(fakeUserProvider.notifier).signIn();
    await tester.pumpAndSettle();
    final router = container.read(appRouterProvider);
    router.go(XRoutes.settings);
    await tester.pumpAndSettle();

    container.read(fakeUserProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, XRoutes.home);
    expect(find.byKey(const ValueKey('guest_banner')), findsOneWidget);
    expect(find.text('Priyas Library'), findsNothing);
  });
}
