import 'package:edoxlms/features/app_control/controllers/app_config_controller.dart';
import 'package:edoxlms/features/app_control/models/app_config.dart';
import 'package:edoxlms/features/app_control/screens/app_status.dart';
import 'package:edoxlms/features/authentication/controllers/auth_controller.dart';
import 'package:edoxlms/features/authentication/models/user_roles.dart';
import 'package:edoxlms/features/authentication/screens/roles/choose_role.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/routes/app_router.dart';
import 'package:edoxlms/routes/routes.dart';
import 'package:edoxlms/utils/constants/enums.dart';
import 'package:edoxlms/utils/local_storage/storage_utility.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers/test_app.dart';

const shiv = RoleLibrary(id: 'shiv', name: 'Shiv Library');
const ram = RoleLibrary(id: 'ram', name: 'Ram Library');

LibraryModel lib(String id, {String role = 'owner', num endsInDays = 30, String? suspended}) => LibraryModel.fromJson({
  'id': id,
  'name': '$id library',
  'is_trial': false,
  'access_until': DateTime.now().add(Duration(minutes: (endsInDays * 1440).round())).toUtc().toIso8601String(),
  'role': role,
  'suspended_reason': suspended,
});

/// Reads the router rule with the given state.
final _refProbe = Provider<Ref>((ref) => ref);

Future<ProviderContainer> container({
  required UserRoles roles,
  List<LibraryModel> libraries = const [],
  String? savedRole,
  AppConfig config = const AppConfig(),
  bool updateRequired = false,
}) async {
  final overrides = await baseOverrides();
  final c = ProviderContainer(
    overrides: [
      ...overrides,
      currentUserIdProvider.overrideWithValue('user1'),
      myRolesProvider.overrideWith((ref) async => roles),
      myLibrariesProvider.overrideWith((ref) async => libraries),
      appConfigProvider.overrideWith((ref) async => config),
      updateRequiredProvider.overrideWithValue(updateRequired),
    ],
  );
  if (savedRole != null) await c.read(localStorageProvider).setString('active_role', savedRole);
  await c.read(myRolesProvider.future);
  await c.read(myLibrariesProvider.future);
  await c.read(appConfigProvider.future);
  return c;
}

String? redirect(ProviderContainer c, String location) => appRedirect(c.read(_refProbe), location);

void main() {
  group('Roles of one number', () {
    test('picker order: Administration, owned libraries ("Admin"), staff libraries ("You are staff of")', () {
      const roles = UserRoles(isAdmin: true, owned: [shiv], staff: [ram]);
      expect(roles.all.map((r) => r.label), [
        'Enter into Administration',
        'Shiv Library – Admin',
        'You are staff of Ram Library',
      ]);
      expect(roles.all.map((r) => r.key), ['administration', 'library:shiv', 'library:ram']);
      expect(AppRole.libraryIdOf('library:shiv'), 'shiv');
      expect(AppRole.libraryIdOf('administration'), isNull);
    });

    test('one role opens directly; several need the picker; the remembered one opens directly', () async {
      final one = await container(roles: const UserRoles(owned: [shiv]));
      expect(one.read(resolvedRoleProvider)?.key, 'library:shiv');

      final several = await container(roles: const UserRoles(isAdmin: true, owned: [shiv]));
      expect(several.read(resolvedRoleProvider), isNull);

      final remembered = await container(
        roles: const UserRoles(isAdmin: true, owned: [shiv]),
        savedRole: 'library:shiv',
      );
      expect(remembered.read(resolvedRoleProvider)?.key, 'library:shiv');

      // A remembered role this number no longer has is ignored.
      final gone = await container(
        roles: const UserRoles(isAdmin: true, owned: [shiv]),
        savedRole: 'library:old',
      );
      expect(gone.read(resolvedRoleProvider), isNull);
    });
  });

  group('Where the app opens', () {
    test('one role opens it directly (library or Administration)', () async {
      final owner = await container(
        roles: const UserRoles(owned: [shiv]),
        libraries: [lib('shiv')],
      );
      expect(redirect(owner, XRoutes.loading), XRoutes.home);
      final admin = await container(roles: const UserRoles(isAdmin: true));
      expect(redirect(admin, XRoutes.loading), XRoutes.administration);
    });

    test('several roles show the role picker', () async {
      final c = await container(
        roles: const UserRoles(isAdmin: true, owned: [shiv], staff: [ram]),
      );
      expect(redirect(c, XRoutes.loading), XRoutes.chooseRole);
      expect(redirect(c, XRoutes.home), XRoutes.chooseRole);
    });

    test('no role shows "Create your library"', () async {
      final c = await container(roles: UserRoles.none);
      expect(redirect(c, XRoutes.loading), XRoutes.onboarding);
      expect(redirect(c, XRoutes.onboarding), isNull);
    });

    test('Switch: the role picker opens without logging out; choosing a role opens it', () async {
      final c = await container(
        roles: const UserRoles(isAdmin: true, owned: [shiv]),
        libraries: [lib('shiv')],
        savedRole: 'library:shiv',
      );
      expect(redirect(c, XRoutes.home), isNull);
      expect(redirect(c, XRoutes.chooseRole), isNull); // allowed while signed in
      await c.read(activeRoleProvider.notifier).openAdministration();
      expect(c.read(currentUserIdProvider), 'user1'); // still signed in
      expect(redirect(c, XRoutes.home), XRoutes.administration);
    });

    test('staff see only their library; the library follows the role', () async {
      final c = await container(
        roles: const UserRoles(staff: [ram]),
        libraries: [lib('ram', role: 'staff')],
      );
      expect(c.read(currentLibraryProvider)?.role, LibraryRole.staff);
      expect(c.read(currentLibraryProvider)?.can(StaffPermission.addMembers), isFalse); // no permission given
    });

    test('maintenance blocks the library apps, not Administration', () async {
      const config = AppConfig(maintenanceMode: true, maintenanceMessage: 'Back at 6 PM');
      final owner = await container(
        roles: const UserRoles(owned: [shiv]),
        libraries: [lib('shiv')],
        config: config,
      );
      expect(redirect(owner, XRoutes.home), XRoutes.maintenance);
      final admin = await container(roles: const UserRoles(isAdmin: true), config: config);
      expect(redirect(admin, XRoutes.administration), isNull);
    });

    test('force update blocks old versions', () async {
      final c = await container(
        roles: const UserRoles(owned: [shiv]),
        libraries: [lib('shiv')],
        updateRequired: true,
      );
      expect(redirect(c, XRoutes.home), XRoutes.updateRequired);
    });

    test('suspended library: only the suspended screen', () async {
      final c = await container(
        roles: const UserRoles(owned: [shiv]),
        libraries: [lib('shiv', suspended: 'Dispute')],
      );
      expect(redirect(c, XRoutes.home), XRoutes.reactivate);
    });

    test('grace period: read-only app; after it only Reactivate and plans', () async {
      final grace = await container(
        roles: const UserRoles(owned: [shiv]),
        libraries: [lib('shiv', endsInDays: -1)],
      );
      expect(redirect(grace, XRoutes.members), isNull);
      final library = grace.read(currentLibraryProvider)!;
      expect(library.inGrace(3), isTrue);
      expect(library.can(StaffPermission.addMembers), isFalse); // read-only
      expect(library.canManage, isFalse);

      final locked = await container(
        roles: const UserRoles(owned: [shiv]),
        libraries: [lib('shiv', endsInDays: -4)],
      );
      expect(redirect(locked, XRoutes.members), XRoutes.reactivate);
      expect(redirect(locked, XRoutes.plans), isNull);
    });

    test('payment pages and the website payment page are always reachable', () async {
      final c = await container(roles: const UserRoles(isAdmin: true, owned: [shiv]));
      expect(redirect(c, '/payment/order1'), isNull);
      expect(redirect(c, XRoutes.webPay), isNull);
    });
  });

  group('Versions and settings', () {
    test('version compare and force update rule', () {
      expect(XVersion.compare('1.2.10', '1.2.9'), greaterThan(0));
      expect(XVersion.mustUpdate('1.0.0', '1.0.1'), isTrue);
      expect(XVersion.mustUpdate('1.1.0+7', '1.1.0'), isFalse);
      expect(XVersion.mustUpdate('2.0', '1.9.9'), isFalse);
    });

    test('settings from the server', () {
      final config = AppConfig.fromJson({
        'maintenance_mode': true,
        'maintenance_message': 'Back soon',
        'payment_mode_android': 'web',
        'payment_mode_ios': 'off',
        'payment_mode_web': 'razorpay',
        'device_limit': 2,
        'otp_resend_seconds': 90,
        'support_whatsapp': '919876543210',
      });
      expect(config.maintenanceMode, isTrue);
      expect(config.paymentModeFor('android'), PaymentMode.web);
      expect(config.paymentModeFor('ios'), PaymentMode.off);
      expect(config.deviceLimit, 2);
      expect(config.otpResendSeconds, 90);
      expect(config.hasSupportContact, isTrue);
    });

    test('update required only on Android / iOS with an older version', () async {
      Future<bool> required(String platform, String? version) async {
        XPlatform.override = platform;
        final c = ProviderContainer(
          overrides: [
            appConfigProvider.overrideWith((ref) async => const AppConfig(minVersionAndroid: '1.2.0')),
            appVersionProvider.overrideWith((ref) async => version),
          ],
        );
        await c.read(appConfigProvider.future);
        await c.read(appVersionProvider.future);
        final value = c.read(updateRequiredProvider);
        c.dispose();
        return value;
      }

      addTearDown(() => XPlatform.override = null);
      expect(await required('android', '1.1.9'), isTrue);
      expect(await required('android', '1.2.0'), isFalse);
      expect(await required('web', '1.0.0'), isFalse);
      expect(await required('android', null), isFalse); // unknown version never locks the app
    });
  });

  group('Screens', () {
    testWidgets('role picker lists the roles and opens the chosen one', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = <String>[];
      final router = GoRouter(
        initialLocation: XRoutes.chooseRole,
        routes: [
          GoRoute(path: XRoutes.chooseRole, builder: (context, state) => const ChooseRoleScreen()),
          GoRoute(path: XRoutes.home, builder: (context, state) => const Text('Home')),
          GoRoute(path: XRoutes.administration, builder: (context, state) => const Text('Administration')),
        ],
      );
      router.routerDelegate.addListener(() => opened.add(router.routerDelegate.currentConfiguration.uri.path));
      final overrides = await baseOverrides();
      final c = ProviderContainer(
        overrides: [
          ...overrides,
          currentUserIdProvider.overrideWithValue('user1'),
          myRolesProvider.overrideWith((ref) async => const UserRoles(isAdmin: true, owned: [shiv], staff: [ram])),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Enter into Administration'), findsOneWidget);
      expect(find.text('Shiv Library – Admin'), findsOneWidget);
      expect(find.text('You are staff of Ram Library'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.text('Enter into Administration')).dy,
        lessThan(tester.getTopLeft(find.text('Shiv Library – Admin')).dy),
      );

      await tester.tap(find.text('You are staff of Ram Library'));
      await tester.pumpAndSettle();
      expect(c.read(activeRoleProvider), 'library:ram'); // remembered for next time
      expect(opened.last, XRoutes.home);
    });

    testWidgets('maintenance screen shows the Administration message', (tester) async {
      await pumpScreen(tester, const MaintenanceScreen(), [
        ...await baseOverrides(),
        appConfigProvider.overrideWith(
          (ref) async => const AppConfig(maintenanceMode: true, maintenanceMessage: 'Back at 6 PM'),
        ),
      ]);
      expect(find.text('Back at 6 PM'), findsOneWidget);
    });
  });
}
