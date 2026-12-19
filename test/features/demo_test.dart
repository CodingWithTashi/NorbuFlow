import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:norbu_flow/app/router/app_router.dart';
import 'package:norbu_flow/app/router/app_routes.dart';
import 'package:norbu_flow/core/config/app_config.dart';
import 'package:norbu_flow/core/utils/clock.dart';
import 'package:norbu_flow/features/auth/data/auth_repositories.dart';
import 'package:norbu_flow/features/auth/data/fake_auth_repository.dart';
import 'package:norbu_flow/features/auth/domain/auth_repository.dart';
import 'package:norbu_flow/features/auth/presentation/view_models/auth_view_model.dart';
import 'package:norbu_flow/features/letters/data/fake_letter_repository.dart';
import 'package:norbu_flow/features/letters/data/letter_repositories.dart';
import 'package:norbu_flow/features/members/data/fake_card_repository.dart';
import 'package:norbu_flow/features/members/data/fake_member_repository.dart';
import 'package:norbu_flow/features/members/data/member_repositories.dart';
import 'package:norbu_flow/features/temple/data/fake_temple_repository.dart';
import 'package:norbu_flow/features/temple/data/temple_repositories.dart';
import 'package:norbu_flow/features/temple/data/temple_selection_store.dart';

import '../support/test_app.dart';

const _phone = Size(390, 844);

/// A build made for the backend (Firebase on), as the App Store one is. Its
/// own sign-in is stood in for, since there is no Firebase here.
ProviderContainer _realBuild() {
  final container = ProviderContainer(
    overrides: [
      buildConfigProvider.overrideWithValue(
        const AppConfig(
          useFirebase: true,
          demoMode: false,
          fakeLatency: Duration.zero,
        ),
      ),
      authRepositoryProvider.overrideWithValue(
        FakeAuthRepository(Duration.zero),
      ),
      clockProvider.overrideWithValue(() => testNow),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  setUpAll(loadAppFonts);

  group('browsing the demo', () {
    test('a real build shows no "Demo only" shortcuts', () {
      const build = AppConfig.fromEnvironment();

      expect(build.demoMode, isFalse);
      expect(build.demoSignIn, isFalse);
    });

    test('signs in the sample person, with no email and no account', () {
      final container = _realBuild();
      final auth = container.read(authViewModelProvider.notifier);
      expect(container.read(authViewModelProvider).isSignedIn, isFalse);

      auth.enterDemo();

      final user = container.read(authViewModelProvider).user;
      expect(user?.id, AuthUser.demoId);
      expect(user?.displayName, AuthUser.demoName);
      expect(container.read(demoSessionProvider), isTrue);
    });

    test('puts every repository on its fake, so nothing leaves the device', () {
      final container = _realBuild();
      expect(container.read(appConfigProvider).useFirebase, isTrue);

      container.read(authViewModelProvider.notifier).enterDemo();

      final config = container.read(appConfigProvider);
      expect(config.useFirebase, isFalse);
      expect(config.demoMode, isTrue);
      expect(config.demoMembers, isTrue);
      expect(
        container.read(templeRepositoryProvider),
        isA<FakeTempleRepository>(),
      );
      expect(container.read(teamRepositoryProvider), isA<FakeTeamRepository>());
      expect(
        container.read(memberRepositoryProvider),
        isA<FakeMemberRepository>(),
      );
      expect(container.read(cardRepositoryProvider), isA<FakeCardRepository>());
      expect(
        container.read(letterRepositoryProvider),
        isA<FakeLetterRepository>(),
      );
      // Nothing is kept on the device: the temple it picks is not remembered.
      expect(
        container.read(templeSelectionStoreProvider),
        isA<MemoryTempleSelectionStore>(),
      );
    });

    test('leaves who is signed in to the build, not the demo', () {
      // With Firebase off the build's own sign-in is a fake. Entering the demo
      // must not replace it: the same instance goes on serving.
      final container = ProviderContainer(
        overrides: [
          buildConfigProvider.overrideWithValue(
            const AppConfig(fakeLatency: Duration.zero),
          ),
        ],
      );
      addTearDown(container.dispose);
      final before = container.read(authRepositoryProvider);

      container.read(authViewModelProvider.notifier).enterDemo();

      expect(container.read(authRepositoryProvider), same(before));
    });

    test('stays a real build underneath, so leaving goes back to it', () async {
      final container = _realBuild();
      final auth = container.read(authViewModelProvider.notifier);
      auth.enterDemo();
      expect(container.read(appConfigProvider).firebaseBuild, isTrue);

      await auth.signOut();

      expect(container.read(authViewModelProvider).isSignedIn, isFalse);
      expect(container.read(demoSessionProvider), isFalse);
      final config = container.read(appConfigProvider);
      expect(config.useFirebase, isTrue);
      expect(config.demoMode, isFalse);
    });

    test('is not entered by someone who is already signed in', () {
      final container = _realBuild();
      final auth = container.read(authViewModelProvider.notifier);
      auth.enterDemo();
      final first = container.read(authViewModelProvider).user;

      auth.enterDemo();

      expect(container.read(authViewModelProvider).user, same(first));
    });
  });

  group('the demo on screen', () {
    testWidgets('is one tap from sign-in, says what it is, and can be left', (
      tester,
    ) async {
      tester.setScreenSize(_phone);
      final container = createContainer();
      await tester.pumpApp(container);
      container.read(routerProvider).go(AppRoutes.login);
      await tester.pumpAndSettle();

      expect(find.text('Browse the demo'), findsOneWidget);
      await tester.ensureVisible(find.text('Browse the demo'));
      await tester.tap(find.text('Browse the demo'));
      await tester.pumpAndSettle();

      expect(find.text('Choose your temple'), findsOneWidget);
      await tester.tap(find.text('Jangchub Choling'));
      await tester.pumpAndSettle();

      expect(find.text('Tashi Delek, Dolma'), findsOneWidget);
      expect(find.textContaining('You are browsing the demo'), findsOneWidget);

      container.read(routerProvider).go(AppRoutes.more);
      await tester.pumpAndSettle();
      expect(find.text('Sign out'), findsNothing);
      await tester.ensureVisible(find.text('Leave the demo'));
      await tester.tap(find.text('Leave the demo'));
      await tester.pumpAndSettle();

      expect(find.text('Sign in to your temple'), findsOneWidget);
      expect(container.read(demoSessionProvider), isFalse);
    });

    testWidgets('is not announced to someone with an account', (tester) async {
      tester.setScreenSize(_phone);
      final container = await createSignedInContainer();
      await tester.pumpApp(container);
      container.read(routerProvider).go(AppRoutes.home);
      await tester.pumpAndSettle();

      expect(find.text('Tashi Delek, Dolma'), findsOneWidget);
      expect(find.textContaining('You are browsing the demo'), findsNothing);
    });
  });
}
