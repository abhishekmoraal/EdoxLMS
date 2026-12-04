import 'package:edoxlms/features/app_control/controllers/app_config_controller.dart';
import 'package:edoxlms/features/app_control/models/app_config.dart';
import 'package:edoxlms/features/authentication/controllers/auth_controller.dart';
import 'package:edoxlms/features/authentication/models/user_roles.dart';
import 'package:edoxlms/features/authentication/screens/complete_profile/complete_profile.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/routes/app_router.dart';
import 'package:edoxlms/routes/routes.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

final _refProbe = Provider<Ref>((ref) => ref);

LibraryModel lib(String id) => LibraryModel.fromJson({
  'id': id,
  'name': '$id library',
  'is_trial': true,
  'access_until': DateTime.now().add(const Duration(days: 20)).toUtc().toIso8601String(),
  'role': 'owner',
});

Future<ProviderContainer> container({
  required UserRoles roles,
  List<LibraryModel> libraries = const [],
  AppConfig config = const AppConfig(),
}) async {
  final c = ProviderContainer(
    overrides: [
      ...await baseOverrides(),
      currentUserIdProvider.overrideWithValue('user1'),
      myRolesProvider.overrideWith((ref) async => roles),
      myLibrariesProvider.overrideWith((ref) async => libraries),
      appConfigProvider.overrideWith((ref) async => config),
      updateRequiredProvider.overrideWithValue(false),
    ],
  );
  await c.read(myRolesProvider.future);
  await c.read(myLibrariesProvider.future);
  await c.read(appConfigProvider.future);
  return c;
}

String? redirect(ProviderContainer c, String location, {bool adding = false}) =>
    appRedirect(c.read(_refProbe), location, addingLibrary: adding);

void main() {
  test('roles from the server: needs_mobile and email', () {
    final roles = UserRoles.fromJson({'is_admin': false, 'needs_mobile': true, 'email': 'priya@gmail.com'});
    expect(roles.needsMobile, isTrue);
    expect(roles.email, 'priya@gmail.com');
    expect(UserRoles.fromJson({'needs_mobile': false}).needsMobile, isFalse);
  });

  group('Create your ID: mobile number after Google', () {
    test('a new account must add its mobile number before anything else', () async {
      final c = await container(roles: const UserRoles(needsMobile: true));
      expect(redirect(c, XRoutes.loading), XRoutes.completeProfile);
      expect(redirect(c, XRoutes.home), XRoutes.completeProfile);
      expect(redirect(c, XRoutes.onboarding), XRoutes.completeProfile);
      expect(redirect(c, XRoutes.completeProfile), isNull);
    });

    test('Administration needs the mobile number too', () async {
      final c = await container(roles: const UserRoles(isAdmin: true, needsMobile: true));
      expect(redirect(c, XRoutes.administration), XRoutes.completeProfile);
    });

    test('after saving: library setup for a new owner, Home for an owner', () async {
      final fresh = await container(roles: UserRoles.none);
      expect(redirect(fresh, XRoutes.completeProfile), XRoutes.onboarding);
      final owner = await container(
        roles: const UserRoles(
          owned: [RoleLibrary(id: 'a', name: 'A')],
        ),
        libraries: [lib('a')],
      );
      expect(redirect(owner, XRoutes.completeProfile), XRoutes.home);
    });
  });

  group('Maintenance mode', () {
    const maintenance = AppConfig(maintenanceMode: true);

    test('blocks library owners and staff, and new accounts setting up a library', () async {
      final owner = await container(
        roles: const UserRoles(
          owned: [RoleLibrary(id: 'a', name: 'A')],
        ),
        libraries: [lib('a')],
        config: maintenance,
      );
      expect(redirect(owner, XRoutes.home), XRoutes.maintenance);
      expect(redirect(owner, XRoutes.settings), XRoutes.maintenance);

      final fresh = await container(roles: UserRoles.none, config: maintenance);
      expect(redirect(fresh, XRoutes.onboarding), XRoutes.maintenance);
      expect(redirect(fresh, XRoutes.maintenance), isNull);
    });

    test('Administration keeps working', () async {
      final admin = await container(roles: const UserRoles(isAdmin: true), config: maintenance);
      expect(redirect(admin, XRoutes.administration), isNull);
      expect(redirect(admin, XRoutes.adminLibraries), isNull);
    });
  });

  test('a roles refresh (app back to the front, e.g. after the location popup) keeps library setup open', () async {
    final c = await container(roles: UserRoles.none);
    expect(redirect(c, XRoutes.onboarding), isNull);
    c.invalidate(myRolesProvider); // what the app does on resume
    final refreshing = c.read(myRolesProvider);
    expect(refreshing.isRefreshing, isTrue);
    expect(redirect(c, XRoutes.onboarding), isNull); // not /loading: the typed data stays on screen
    await c.read(myRolesProvider.future);
    expect(redirect(c, XRoutes.onboarding), isNull);
  });

  test('library setup stays on the Shifts step until Finish, even though the library exists', () async {
    final c = await container(
      roles: const UserRoles(
        owned: [RoleLibrary(id: 'a', name: 'A')],
      ),
      libraries: [lib('a')],
    );
    expect(redirect(c, XRoutes.onboarding), XRoutes.home);
    c.read(onboardingProvider.notifier).libraryCreated('a');
    expect(redirect(c, XRoutes.onboarding), isNull);
    c.read(onboardingProvider.notifier).finish();
    expect(redirect(c, XRoutes.onboarding), XRoutes.home);
  });

  group('Mobile number screen', () {
    Future<FakeAuthenticationRepository> pump(WidgetTester tester) async {
      final auth = FakeAuthenticationRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...await baseOverrides(auth: auth),
            currentUserIdProvider.overrideWithValue('user1'),
            myRolesProvider.overrideWith((ref) async => const UserRoles(needsMobile: true, email: 'priya@gmail.com')),
          ],
          child: MaterialApp(scaffoldMessengerKey: XLoaders.messengerKey, home: const CompleteProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();
      return auth;
    }

    testWidgets('shows the Google email; name and a valid 10-digit number are required', (tester) async {
      final auth = await pump(tester);
      expect(find.text('Add your mobile number'), findsOneWidget);
      expect(find.text('priya@gmail.com'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Mobile number is required.'), findsOneWidget);
      expect(find.text('Your name is required.'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, 'Priya Sharma');
      await tester.enterText(find.byKey(const ValueKey('profile_mobile')), '12345');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid 10-digit mobile number.'), findsOneWidget);
      expect(auth.savedMobiles, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('profile_mobile')), '9876543210');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(auth.savedMobiles, ['9876543210']);
    });
  });
}
