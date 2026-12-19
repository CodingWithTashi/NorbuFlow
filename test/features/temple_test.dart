import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:norbu_flow/app/router/app_router.dart';
import 'package:norbu_flow/app/router/app_routes.dart';
import 'package:norbu_flow/core/calendar/tibetan_calendar.dart';
import 'package:norbu_flow/core/config/app_config.dart';
import 'package:norbu_flow/core/data/backend.dart';
import 'package:norbu_flow/core/error/app_failure.dart';
import 'package:norbu_flow/core/error/validation_issue.dart';
import 'package:norbu_flow/core/feedback/app_messenger.dart';
import 'package:norbu_flow/core/models/photo_source.dart';
import 'package:norbu_flow/core/services/contact_launcher.dart';
import 'package:norbu_flow/core/services/device_time_zone.dart';
import 'package:norbu_flow/core/services/message_sharer.dart';
import 'package:norbu_flow/core/services/photo_picker.dart';
import 'package:norbu_flow/core/theme/accent_preset.dart';
import 'package:norbu_flow/core/utils/ids.dart';
import 'package:norbu_flow/features/auth/data/auth_repositories.dart';
import 'package:norbu_flow/features/auth/data/fake_auth_repository.dart';
import 'package:norbu_flow/features/auth/domain/auth_repository.dart';
import 'package:norbu_flow/features/auth/presentation/view_models/auth_view_model.dart';
import 'package:norbu_flow/features/offerings/presentation/view_models/offering_providers.dart';
import 'package:norbu_flow/features/offerings/presentation/view_models/puja_view_model.dart';
import 'package:norbu_flow/features/temple/data/fake_temple_repository.dart';
import 'package:norbu_flow/features/temple/data/firebase_team_repository.dart';
import 'package:norbu_flow/features/temple/data/firebase_temple_repository.dart';
import 'package:norbu_flow/features/temple/data/temple_repositories.dart';
import 'package:norbu_flow/features/temple/data/temple_selection_store.dart';
import 'package:norbu_flow/features/temple/domain/role.dart';
import 'package:norbu_flow/features/temple/domain/temple.dart';
import 'package:norbu_flow/features/temple/domain/temple_features.dart';
import 'package:norbu_flow/features/temple/domain/temple_time_zones.dart';
import 'package:norbu_flow/features/temple/presentation/view_models/add_temple_view_model.dart';
import 'package:norbu_flow/features/temple/presentation/view_models/team_view_model.dart';
import 'package:norbu_flow/features/temple/presentation/view_models/temple_session.dart';
import 'package:norbu_flow/features/temple/presentation/view_models/temple_settings_view_model.dart';
import 'package:norbu_flow/features/volunteers/presentation/view_models/assign_view_model.dart';
import 'package:norbu_flow/features/volunteers/presentation/view_models/calendar_view_model.dart';
import 'package:norbu_flow/features/volunteers/presentation/view_models/plan_view_model.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/cards.dart';
import '../support/fake_backend.dart';
import '../support/test_app.dart';

/// The demo's temples, with a say in what comes back: for seeing what the
/// app does with a list that will not load, a role that changed, or a save
/// that is refused.
class _Temples implements TempleRepository {
  final _demo = FakeTempleRepository(Duration.zero);

  /// What listing fails with, for as long as it is set.
  AppFailure? listFailure;

  /// What the next save or new temple fails with. Used once.
  AppFailure? writeFailure;

  /// The role to show at every temple, in place of the demo's.
  Role? roleEverywhere;

  /// Every temple it was asked to add, refused or not.
  final asked = <NewTemple>[];

  @override
  Future<List<TempleMembership>> fetchMemberships(String userId) async {
    if (listFailure case final failure?) throw failure;
    final memberships = await _demo.fetchMemberships(userId);
    final role = roleEverywhere;
    if (role == null) return memberships;
    return [
      for (final membership in memberships)
        TempleMembership(temple: membership.temple, role: role),
    ];
  }

  @override
  Future<Temple> updateTemple(Temple temple) async {
    _refuseOnce();
    return _demo.updateTemple(temple);
  }

  @override
  Future<Temple> updateLogo(String templeId, Uint8List image) async {
    _refuseOnce();
    return _demo.updateLogo(templeId, image);
  }

  @override
  Future<TempleMembership> addTemple(NewTemple temple) async {
    asked.add(temple);
    _refuseOnce();
    return _demo.addTemple(temple);
  }

  void _refuseOnce() {
    final failure = writeFailure;
    writeFailure = null;
    if (failure != null) throw failure;
  }
}

/// Someone at both demo temples who is taken off the first one's team: the
/// second time it is asked, only the other temple is theirs.
class _OneTempleLeft extends _Temples {
  int _asked = 0;

  @override
  Future<List<TempleMembership>> fetchMemberships(String userId) async {
    final memberships = await super.fetchMemberships(userId);
    if (_asked++ == 0) return memberships;
    return [
      for (final membership in memberships)
        if (membership.temple.id != FakeTemples.jangchubId) membership,
    ];
  }
}

/// A temple as `temples-list` and the functions that change one send it.
Map<Object?, Object?> _templeJson({
  String id = 'drolma-ling-centre',
  String name = 'Drolma Ling Centre',
  String? logo,
  Map<String, Object?> changes = const {},
}) => <Object?, Object?>{
  'id': id,
  'name': name,
  'nameBo': 'སྒྲོལ་མ་གླིང་།',
  'description': 'Kagyu tradition · Vancouver',
  'address': '88 East 10th Ave, Vancouver BC V5T 1Z8',
  'charityRegistration': '10457 2286 RR0001',
  'signatory': 'Lama Karma Wangdu',
  'accent': 'lapisBlue',
  'role': 'admin',
  'logo': logo,
  'features': ['tab.members', 'home.addMember', 'home.letter'],
  ...changes,
};

/// Keeps an `autoDispose` form alive for a test.
void _keep<T>(ProviderContainer container, ProviderListenable<T> form) {
  final subscription = container.listen(form, (_, _) {});
  addTearDown(subscription.close);
}

void main() {
  group('FirebaseTempleRepository', () {
    late FakeBackend backend;
    late FirebaseTempleRepository repository;

    setUp(() {
      backend = FakeBackend({
        'temples': <Object?>[
          _templeJson(logo: base64Encode(frontPage)),
          // As a backend older than Temple settings sends one.
          <Object?, Object?>{
            'id': 'drepung-loseling-canada',
            'name': 'Drepung Loseling Canada',
            'description': '',
            'role': 'frontDesk',
            'logo': null,
          },
        ],
      });
      repository = FirebaseTempleRepository(backend);
    });

    test('lists the temples the backend assigned to whoever is signed in, '
        'with their role at each', () async {
      final memberships = await repository.fetchMemberships('uid-lama');

      // The backend knows who is calling: nothing is sent.
      expect(backend.calls, ['temples-list']);
      expect(backend.inputs.single, isNull);
      expect(memberships.map((membership) => membership.role), [
        Role.admin,
        Role.frontDesk,
      ]);
      final temple = memberships.first.temple;
      expect(temple.id, 'drolma-ling-centre');
      expect(temple.nameEn, 'Drolma Ling Centre');
      expect(temple.tradition, 'Kagyu tradition · Vancouver');
      expect(temple.monogram, 'DL');
      expect((temple.logo! as MemoryPhoto).bytes, frontPage);
      expect(memberships.last.temple.logo, isNull);
    });

    test('shows what its admin set in Temple settings, and a temple that '
        'has set nothing as plain maroon', () async {
      final [drolma, loseling] = await repository.fetchMemberships('uid-lama');

      expect(drolma.temple.nameBo, 'སྒྲོལ་མ་གླིང་།');
      expect(drolma.temple.address, '88 East 10th Ave, Vancouver BC V5T 1Z8');
      expect(drolma.temple.charityRegistration, '10457 2286 RR0001');
      expect(drolma.temple.signatory, 'Lama Karma Wangdu');
      expect(drolma.temple.accent, AccentPreset.lapisBlue);
      // Told apart by what it says of itself: it has no web address.
      expect(drolma.temple.caption, 'Kagyu tradition · Vancouver');

      expect(loseling.temple.nameBo, isEmpty);
      expect(loseling.temple.address, isEmpty);
      expect(loseling.temple.accent, AccentPreset.maroon);
      expect(loseling.temple.caption, isNull);
    });

    test('shows a colour this version does not have as maroon', () async {
      backend.response = {
        'temples': <Object?>[
          _templeJson(changes: {'accent': 'peacock'}),
        ],
      };

      final [drolma] = await repository.fetchMemberships('uid-lama');

      expect(drolma.temple.accent, AccentPreset.maroon);
    });

    test('shows the tabs and Home cards the backend says each temple shows, '
        'and everything when it says nothing', () async {
      final [drolma, loseling] = await repository.fetchMemberships('uid-lama');

      final shown = drolma.temple.features;
      expect(TempleTab.values.where(shown.shows), [TempleTab.members]);
      expect(HomeAction.values.where(shown.showsHome), [
        HomeAction.addMember,
        HomeAction.letter,
      ]);
      final everything = loseling.temple.features;
      expect(TempleTab.values.every(everything.shows), isTrue);
      expect(HomeAction.values.every(everything.showsHome), isTrue);
    });

    test('skips newer names, and anything that is not a name', () async {
      backend.response = {
        'temples': <Object?>[
          <Object?, Object?>{
            'id': 'drolma-ling-centre',
            'name': 'Drolma Ling Centre',
            'description': '',
            'role': 'admin',
            'logo': null,
            'features': <Object?>[
              'tab.calendar',
              'tab.library',
              'home.bless',
              null,
            ],
          },
        ],
      };

      final [drolma] = await repository.fetchMemberships('uid-lama');

      final shown = drolma.temple.features;
      expect(TempleTab.values.where(shown.shows), [TempleTab.calendar]);
      expect(HomeAction.values.where(shown.showsHome), isEmpty);
    });

    test('says so when no temple was assigned to them', () async {
      backend.error = FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'On no team.',
        details: {'reason': 'notOnTeam'},
      );

      await expectLater(
        repository.fetchMemberships('uid-stranger'),
        throwsA(
          isA<PermissionFailure>().having(
            (failure) => failure.reason,
            'reason',
            PermissionReason.notOnTeam,
          ),
        ),
      );
    });

    test('saves a temple\'s details, and returns it as the backend kept '
        'it', () async {
      final temple = (await repository.fetchMemberships('uid')).first.temple;
      backend.answers['temples-update'] = {
        'temple': _templeJson(
          name: 'Drolma Ling Vancouver',
          logo: base64Encode(backPage),
        ),
      };

      final saved = await repository.updateTemple(
        temple.copyWith(
          nameEn: ' Drolma Ling Vancouver ',
          accent: AccentPreset.jadeGreen,
        ),
      );

      expect(backend.calls.last, 'temples-update');
      // The details alone: a logo is sent on its own.
      expect(backend.inputs.last, {
        'templeId': 'drolma-ling-centre',
        'name': ' Drolma Ling Vancouver ',
        'nameBo': 'སྒྲོལ་མ་གླིང་།',
        'description': 'Kagyu tradition · Vancouver',
        'address': '88 East 10th Ave, Vancouver BC V5T 1Z8',
        'charityRegistration': '10457 2286 RR0001',
        'signatory': 'Lama Karma Wangdu',
        'accent': 'jadeGreen',
      });
      expect(saved.nameEn, 'Drolma Ling Vancouver');
      expect(saved.monogram, 'DL');
      expect((saved.logo! as MemoryPhoto).bytes, backPage);
    });

    test('names the field when the ID card cannot print a name', () async {
      final temple = (await repository.fetchMemberships('uid')).first.temple;
      backend.error = FirebaseFunctionsException(
        code: 'invalid-argument',
        message: 'The request was not valid.',
        details: {
          'fields': {'name': 'templeNameUnsupported'},
        },
      );

      await expectLater(
        repository.updateTemple(temple.copyWith(nameEn: 'སྒྲོལ་མ་གླིང་།')),
        throwsA(
          isA<ValidationFailure>().having(
            (failure) => failure.issues,
            'issues',
            {'name': ValidationIssue.templeNameUnsupported},
          ),
        ),
      );
    });

    test('sends a new logo on its own, and shows the one that was '
        'kept', () async {
      backend.answers['temples-uploadLogo'] = {
        'temple': _templeJson(logo: base64Encode(backPage)),
      };

      final saved = await repository.updateLogo(
        'drolma-ling-centre',
        frontPage,
      );

      expect(backend.calls, ['temples-uploadLogo']);
      expect(backend.inputs.single, {
        'templeId': 'drolma-ling-centre',
        'logo': base64Encode(frontPage),
      });
      // Redrawing it takes longer than most calls are given.
      expect(backend.timeouts.single, greaterThan(Backend.defaultTimeout));
      expect((saved.logo! as MemoryPhoto).bytes, backPage);
    });

    test('adds a temple under the id of the request, and returns it with '
        'the role of whoever added it', () async {
      backend.answers['temples-add'] = {
        'temple': _templeJson(id: 'tashi-choling', name: 'Tashi Choling'),
      };

      final added = await repository.addTemple(
        const NewTemple(
          id: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
          name: 'Tashi Choling',
          description: 'Nyingma tradition · Calgary',
          timeZone: 'America/Edmonton',
        ),
      );

      expect(backend.calls, ['temples-add']);
      expect(backend.inputs.single, {
        'id': '7c9e6679-7425-40de-944b-e07fc1f90ae7',
        'name': 'Tashi Choling',
        'description': 'Nyingma tradition · Calgary',
        'timeZone': 'America/Edmonton',
      });
      expect(added.temple.id, 'tashi-choling');
      expect(added.role, Role.admin);
    });

    test('is what the app uses once the backend is on', () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      backend.answers['temples-team'] = {
        'team': <Object?>[
          <Object?, Object?>{
            'email': 'lama.karma@drolmaling.ca',
            'name': 'Lama Karma',
            'role': 'admin',
            'pending': false,
            'you': true,
          },
        ],
      };
      final container = createContainer(
        config: const AppConfig(useFirebase: true, fakeLatency: Duration.zero),
        overrides: [
          backendProvider.overrideWithValue(backend),
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(Duration.zero),
          ),
        ],
      );
      final auth = container.read(authViewModelProvider.notifier);
      await auth.sendSignInLink('lama.karma@drolmaling.ca');
      await auth.completeSignIn('the link');

      expect(
        container.read(templeRepositoryProvider),
        isA<FirebaseTempleRepository>(),
      );
      final temples = await container.read(templesProvider.future);
      expect(temples.map((membership) => membership.temple.nameEn), [
        'Drolma Ling Centre',
        'Drepung Loseling Canada',
      ]);
      // Its team is the backend's too, and the choice is kept on the device.
      container
          .read(currentTempleIdProvider.notifier)
          .select('drolma-ling-centre');
      expect(
        container.read(teamRepositoryProvider),
        isA<FirebaseTeamRepository>(),
      );
      final team = await container.read(teamProvider.future);
      expect(team.single.email, 'lama.karma@drolmaling.ca');
      expect(backend.inputs.last, {'templeId': 'drolma-ling-centre'});
      expect(
        await container.read(templeSelectionStoreProvider).read(),
        'drolma-ling-centre',
      );
    });
  });

  group('FirebaseTeamRepository', () {
    late FakeBackend backend;
    late FirebaseTeamRepository repository;

    Map<Object?, Object?> sonam({String role = 'frontDesk'}) =>
        <Object?, Object?>{
          'email': 'sonam.w@gmail.com',
          'name': 'Sonam W',
          'role': role,
          'pending': true,
          'you': false,
        };

    setUp(() {
      backend = FakeBackend({});
      repository = FirebaseTeamRepository(backend);
    });

    test('lists the team of the temple being worked in', () async {
      backend.response = {
        'team': <Object?>[
          <Object?, Object?>{
            'email': 'dolma@jangchub.org',
            'name': 'Dolma Tsering',
            'role': 'admin',
            'pending': false,
            'you': true,
          },
          sonam(),
        ],
      };

      final team = await repository.fetchTeam('jangchub-choling');

      expect(backend.calls, ['temples-team']);
      expect(backend.inputs.single, {'templeId': 'jangchub-choling'});
      final [dolma, invited] = team;
      expect(dolma.name, 'Dolma Tsering');
      expect(dolma.role, Role.admin);
      expect(dolma.isYou, isTrue);
      expect(dolma.invitePending, isFalse);
      expect(invited.email, 'sonam.w@gmail.com');
      expect(invited.role, Role.frontDesk);
      expect(invited.isYou, isFalse);
      expect(invited.invitePending, isTrue);
    });

    test('invites by email and role, and returns who was added', () async {
      backend.response = {'member': sonam(role: 'coordinator')};

      final invited = await repository.invite(
        'jangchub-choling',
        email: 'Sonam.W@gmail.com',
        role: Role.coordinator,
      );

      expect(backend.calls, ['temples-invite']);
      expect(backend.inputs.single, {
        'templeId': 'jangchub-choling',
        'email': 'Sonam.W@gmail.com',
        'role': 'coordinator',
      });
      // As the backend keeps the address: that is who they are from now on.
      expect(invited.email, 'sonam.w@gmail.com');
      expect(invited.role, Role.coordinator);
    });

    test('says so when the address is already on the team', () async {
      backend.error = FirebaseFunctionsException(
        code: 'already-exists',
        message: 'Already on the team.',
        details: {'reason': 'alreadyOnTeam'},
      );

      await expectLater(
        repository.invite(
          'jangchub-choling',
          email: 'sonam.w@gmail.com',
          role: Role.frontDesk,
        ),
        throwsA(
          isA<ConflictFailure>().having(
            (failure) => failure.reason,
            'reason',
            ConflictReason.alreadyOnTeam,
          ),
        ),
      );
    });

    test('changes a role and removes someone by their email', () async {
      backend.response = {'member': sonam(role: 'accountant')};

      final changed = await repository.updateRole(
        'jangchub-choling',
        'sonam.w@gmail.com',
        Role.accountant,
      );
      await repository.remove('jangchub-choling', 'sonam.w@gmail.com');

      expect(backend.calls, ['temples-setRole', 'temples-removeStaff']);
      expect(backend.inputs, [
        {
          'templeId': 'jangchub-choling',
          'email': 'sonam.w@gmail.com',
          'role': 'accountant',
        },
        {'templeId': 'jangchub-choling', 'email': 'sonam.w@gmail.com'},
      ]);
      expect(changed.role, Role.accountant);
    });

    test('says so when the caller may not change their own role', () async {
      backend.error = FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'Own role.',
        details: {'reason': 'ownRole'},
      );

      await expectLater(
        repository.updateRole('jangchub-choling', 'me@x.org', Role.member),
        throwsA(
          isA<PermissionFailure>().having(
            (failure) => failure.reason,
            'reason',
            PermissionReason.ownRole,
          ),
        ),
      );
    });

    test('undoes a removal by inviting them again, in the role they '
        'had', () async {
      backend.response = {'member': sonam(role: 'geshe')};
      const removed = TeamMember(
        name: 'Sonam W',
        email: 'sonam.w@gmail.com',
        role: Role.geshe,
      );

      await repository.restore('jangchub-choling', removed);

      expect(backend.calls, ['temples-invite']);
      expect(backend.inputs.single, {
        'templeId': 'jangchub-choling',
        'email': 'sonam.w@gmail.com',
        'role': 'geshe',
      });

      // Someone else put them back meanwhile: that is what was wanted.
      backend.error = FirebaseFunctionsException(
        code: 'already-exists',
        message: 'Already on the team.',
        details: {'reason': 'alreadyOnTeam'},
      );
      await repository.restore('jangchub-choling', removed);

      backend.error = FirebaseFunctionsException(
        code: 'unavailable',
        message: 'Offline.',
      );
      await expectLater(
        repository.restore('jangchub-choling', removed),
        throwsA(isA<NetworkFailure>()),
      );
    });
  });

  group('choosing a temple', () {
    setUpAll(loadAppFonts);

    /// Where the app is, as its address.
    String location(ProviderContainer container) => container
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .toString();

    testWidgets('lets someone who runs a temple add another, and moves them '
        'into it', (tester) async {
      tester.setScreenSize(const Size(390, 844));
      final container = createContainer();
      await tester.pumpApp(container);
      final auth = container.read(authViewModelProvider.notifier);
      await tester.runAsync(() async {
        await auth.sendSignInLink('dolma@jangchub.org');
        await auth.completeSignIn('the link');
      });
      await tester.pumpAndSettle();

      expect(find.text('Choose your temple'), findsOneWidget);
      expect(find.text('Register another temple you run.'), findsOneWidget);
      expect(find.text('Locked'), findsNothing);

      await tester.ensureVisible(find.text('Add a temple'));
      await tester.tap(find.text('Add a temple'));
      await tester.pumpAndSettle();

      // Reached before any temple was chosen.
      expect(location(container), AppRoutes.addTemple);
      expect(container.read(currentTempleIdProvider), isNull);
      // With no name there is nothing to add.
      await tester.tap(find.text('Add temple'));
      await tester.pumpAndSettle();
      expect(find.text('Please keep a temple name.'), findsOneWidget);
      expect(location(container), AppRoutes.addTemple);

      await tester.enterText(find.byType(TextField).first, 'Tashi Choling');
      await tester.tap(find.text('Add temple'));
      await tester.pumpAndSettle();

      expect(location(container), AppRoutes.home);
      expect(container.read(currentTempleProvider)?.nameEn, 'Tashi Choling');
      expect(container.read(myRoleProvider), Role.admin);
      expect(
        container.read(appMessengerProvider)?.text,
        'Tashi Choling is ready. You are its Temple Admin.',
      );
      container.read(appMessengerProvider.notifier).dismiss();
      await tester.pump();
    });

    testWidgets('lets them say where the temple is, starting from where '
        'the device is', (tester) async {
      tester.setScreenSize(const Size(390, 844));
      final container = createContainer(
        overrides: [homeTimeZoneProvider.overrideWithValue('Asia/Kathmandu')],
      );
      await tester.pumpApp(container);
      await tester.runAsync(() => signIn(container));
      container.read(routerProvider).go(AppRoutes.addTemple);
      await tester.pumpAndSettle();

      expect(find.text('Kathmandu'), findsOneWidget);
      expect(find.text('Asia/Kathmandu'), findsOneWidget);

      await tester.ensureVisible(find.text('Kathmandu'));
      await tester.tap(find.text('Kathmandu'));
      await tester.pumpAndSettle();
      expect(find.text('Where is the temple?'), findsOneWidget);
      await tester.ensureVisible(find.text('New York'));
      await tester.tap(find.text('New York'));
      await tester.pumpAndSettle();

      expect(
        container.read(addTempleViewModelProvider).timeZone,
        'America/New_York',
      );
      expect(find.text('America/New_York'), findsOneWidget);
    });

    testWidgets('keeps "Add a temple" locked for someone who runs none, and '
        'says why', (tester) async {
      tester.setScreenSize(const Size(390, 844));
      final container = createContainer(
        overrides: [
          templeRepositoryProvider.overrideWithValue(
            _Temples()..roleEverywhere = Role.frontDesk,
          ),
        ],
      );
      await tester.pumpApp(container);
      final auth = container.read(authViewModelProvider.notifier);
      await tester.runAsync(() async {
        await auth.sendSignInLink('dolma@jangchub.org');
        await auth.completeSignIn('the link');
      });
      await tester.pumpAndSettle();

      expect(find.text('Add a temple'), findsOneWidget);
      expect(find.text('Locked'), findsOneWidget);

      await tester.ensureVisible(find.text('Add a temple'));
      await tester.tap(find.text('Add a temple'));
      await tester.pumpAndSettle();

      // Still choosing: nothing was added and nowhere else was opened.
      expect(location(container), AppRoutes.temples);
      expect(
        container.read(appMessengerProvider)?.text,
        'Only a Temple Admin can add a temple.',
      );
      expect(container.read(currentTempleIdProvider), isNull);
      container.read(appMessengerProvider.notifier).dismiss();
      await tester.pump();
    });

    testWidgets('offers it in the temple switcher too, and goes back to '
        'the temple they are in', (tester) async {
      tester.setScreenSize(const Size(390, 844));
      final container = createContainer();
      await tester.pumpApp(container);
      await tester.runAsync(() => signIn(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Jangchub Choling'));
      await tester.pumpAndSettle();

      expect(find.text('Which temple?'), findsOneWidget);
      await tester.ensureVisible(find.text('Add a temple'));
      await tester.tap(find.text('Add a temple'));
      await tester.pumpAndSettle();

      expect(find.text('Which temple?'), findsNothing);
      expect(location(container), AppRoutes.addTemple);

      await tester.tap(find.text('‹ Choose your temple'));
      await tester.pumpAndSettle();
      expect(location(container), AppRoutes.home);
      expect(container.read(currentTempleIdProvider), FakeTemples.jangchubId);
    });
  });

  group('session', () {
    test('role and accent follow the chosen temple', () async {
      final container = await createSignedInContainer();
      expect(container.read(myRoleProvider), Role.admin);
      expect(
        container.read(currentTempleProvider)?.accent,
        AccentPreset.maroon,
      );

      container.read(currentTempleIdProvider.notifier).select('dl');
      expect(container.read(myRoleProvider), Role.accountant);
      expect(
        container.read(currentTempleProvider)?.accent,
        AccentPreset.lapisBlue,
      );
    });

    test('signing out clears the temple and any role preview', () async {
      final container = await createSignedInContainer();
      container.read(rolePreviewProvider.notifier).preview(Role.geshe);
      expect(container.read(homeRoleProvider), Role.geshe);

      await container.read(authViewModelProvider.notifier).signOut();

      expect(container.read(currentTempleIdProvider), isNull);
      expect(container.read(rolePreviewProvider), isNull);
    });

    test('only someone who runs a temple may add one', () async {
      final admin = await createSignedInContainer();
      final frontDesk = await createSignedInContainer(
        overrides: [
          templeRepositoryProvider.overrideWithValue(
            _Temples()..roleEverywhere = Role.frontDesk,
          ),
        ],
      );

      // Dolma runs Jangchub Choling, though she is the accountant elsewhere.
      expect(admin.read(canAddTempleProvider), isTrue);
      expect(frontDesk.read(canAddTempleProvider), isFalse);
    });

    test('asking again shows a changed role without a restart, and a '
        'failed ask changes nothing', () async {
      final temples = _Temples()..roleEverywhere = Role.frontDesk;
      final container = await createSignedInContainer(
        overrides: [templeRepositoryProvider.overrideWithValue(temples)],
      );
      expect(container.read(myRoleProvider), Role.frontDesk);

      temples.roleEverywhere = Role.coordinator;
      await container.read(templesProvider.notifier).refresh();
      expect(container.read(myRoleProvider), Role.coordinator);

      temples
        ..roleEverywhere = Role.member
        ..listFailure = const NetworkFailure();
      await container.read(templesProvider.notifier).refresh();
      expect(container.read(myRoleProvider), Role.coordinator);
      expect(container.read(currentTempleIdProvider), FakeTemples.jangchubId);
      // Asked quietly: nothing is said when it cannot be answered.
      expect(container.read(appMessengerProvider), isNull);
    });
  });

  group('the temple the device remembers', () {
    const dolma = AuthUser(
      id: 'u1',
      email: 'dolma@jangchub.org',
      displayName: 'Dolma Tsering',
    );

    /// The app as it starts with a session, and a temple, kept on the device.
    ProviderContainer restored(
      String templeId, {
      MemoryTempleSelectionStore? store,
      TempleRepository? temples,
    }) => createContainer(
      overrides: [
        initialSessionProvider.overrideWithValue(
          const AuthSession(user: dolma),
        ),
        initialTempleIdProvider.overrideWithValue(templeId),
        templeSelectionStoreProvider.overrideWithValue(
          (store ?? MemoryTempleSelectionStore())..templeId = templeId,
        ),
        if (temples != null)
          templeRepositoryProvider.overrideWithValue(temples),
      ],
    );

    test('is where the app opens, with nothing to choose', () async {
      final container = restored(FakeTemples.drolmaId);

      // Known before the list of temples has arrived.
      expect(container.read(currentTempleIdProvider), FakeTemples.drolmaId);
      await container.read(templesProvider.future);
      await container.pump();

      expect(container.read(currentTempleIdProvider), FakeTemples.drolmaId);
      expect(
        container.read(currentTempleProvider)?.nameEn,
        'Drolma Ling Centre',
      );
      expect(container.read(myRoleProvider), Role.accountant);
    });

    test('is each temple they choose, until they sign out', () async {
      final store = MemoryTempleSelectionStore();
      final container = await createSignedInContainer(
        overrides: [templeSelectionStoreProvider.overrideWithValue(store)],
      );
      expect(store.templeId, FakeTemples.jangchubId);

      container
          .read(currentTempleIdProvider.notifier)
          .select(FakeTemples.drolmaId);
      expect(store.templeId, FakeTemples.drolmaId);

      await container.read(authViewModelProvider.notifier).signOut();
      expect(container.read(currentTempleIdProvider), isNull);
      expect(store.templeId, isNull);
    });

    test('is not for whoever signs in next: they are asked', () async {
      final container = restored(FakeTemples.drolmaId);
      expect(container.read(currentTempleIdProvider), FakeTemples.drolmaId);
      final auth = container.read(authViewModelProvider.notifier);

      await auth.signOut();
      expect(container.read(currentTempleIdProvider), isNull);
      await auth.sendSignInLink('dolma@jangchub.org');
      await auth.completeSignIn(
        container.read(appConfigProvider).demoSignInLink,
      );

      expect(container.read(authViewModelProvider).isSignedIn, isTrue);
      expect(container.read(currentTempleIdProvider), isNull);
    });

    test('is not used when nobody is signed in', () async {
      final container = createContainer(
        overrides: [
          initialTempleIdProvider.overrideWithValue(FakeTemples.drolmaId),
        ],
      );

      expect(container.read(currentTempleIdProvider), isNull);
      await signIn(container);
      await container.read(authViewModelProvider.notifier).signOut();
      final auth = container.read(authViewModelProvider.notifier);
      await auth.sendSignInLink('dolma@jangchub.org');
      await auth.completeSignIn(
        container.read(appConfigProvider).demoSignInLink,
      );
      expect(container.read(currentTempleIdProvider), isNull);
    });

    test('is left, and forgotten, when it is no longer theirs', () async {
      final store = MemoryTempleSelectionStore();
      final container = restored('a-temple-they-left', store: store);
      expect(container.read(currentTempleIdProvider), 'a-temple-they-left');

      await container.read(templesProvider.future);
      await container.pump();

      // Back to choosing one, as the router does when there is none.
      expect(container.read(currentTempleIdProvider), isNull);
      expect(store.templeId, isNull);
    });

    test('is kept for next time when the temples cannot be loaded, though '
        'the person is sent to the picker to try again', () async {
      final store = MemoryTempleSelectionStore();
      final temples = _Temples()..listFailure = const PermissionFailure();
      final container = restored(
        FakeTemples.drolmaId,
        store: store,
        temples: temples,
      );
      expect(container.read(currentTempleIdProvider), FakeTemples.drolmaId);

      await expectLater(
        container.read(templesProvider.future),
        throwsA(anything),
      );
      await container.pump();

      expect(container.read(currentTempleIdProvider), isNull);
      expect(store.templeId, FakeTemples.drolmaId);
    });

    test('is left when a refresh finds they were taken off its team', () async {
      final store = MemoryTempleSelectionStore();
      final container = await createSignedInContainer(
        overrides: [
          templeSelectionStoreProvider.overrideWithValue(store),
          templeRepositoryProvider.overrideWithValue(_OneTempleLeft()),
        ],
      );
      expect(container.read(currentTempleIdProvider), FakeTemples.jangchubId);

      await container.read(templesProvider.notifier).refresh();
      await container.pump();

      expect(container.read(currentTempleIdProvider), isNull);
      expect(store.templeId, isNull);
      expect(
        container.read(templesProvider).requireValue.single.temple.id,
        FakeTemples.drolmaId,
      );
    });

    test("Home shows the role's cards that the temple has on, for a "
        'previewed role too', () async {
      final container = await createSignedInContainer(
        overrides: [
          currentTempleProvider.overrideWith(
            (ref) => FakeTemples.all.first.copyWith(
              features: const TempleFeatures(
                tabs: {TempleTab.members},
                homeActions: {
                  HomeAction.letter,
                  HomeAction.addMember,
                  HomeAction.hours,
                },
              ),
            ),
          ),
        ],
      );
      expect(container.read(homeActionsProvider), [
        HomeAction.addMember,
        HomeAction.letter,
      ]);

      final preview = container.read(rolePreviewProvider.notifier);
      preview.preview(Role.coordinator);
      expect(container.read(homeActionsProvider), [HomeAction.hours]);
      preview.preview(Role.geshe);
      expect(container.read(homeActionsProvider), isEmpty);
    });

    test('Home shows all of the role\'s cards in the demo', () async {
      final container = await createSignedInContainer();

      expect(container.read(homeActionsProvider), Role.admin.homeActions);
    });
  });

  group('team', () {
    test(
      'inviting an existing address is flagged on the email field',
      () async {
        final container = await createSignedInContainer();
        await container.read(teamProvider.future);
        final subscription = container.listen(
          inviteViewModelProvider,
          (_, _) {},
        );
        addTearDown(subscription.close);
        final invite = container.read(inviteViewModelProvider.notifier)
          ..setEmail('Sonam.W@gmail.com');

        expect(await invite.submit(), isNull);
        expect(
          container.read(inviteViewModelProvider).issue,
          ValidationIssue.alreadyOnTeam,
        );
        // Shown inline, so no toast as well.
        expect(container.read(appMessengerProvider), isNull);
      },
    );

    test('a new invite joins the team as pending', () async {
      final container = await createSignedInContainer();
      await container.read(teamProvider.future);
      final subscription = container.listen(inviteViewModelProvider, (_, _) {});
      addTearDown(subscription.close);
      final invite = container.read(inviteViewModelProvider.notifier)
        ..setEmail('lhakpa.tsering@example.com')
        ..setRole(Role.volunteer);

      final invited = await invite.submit();

      expect(invited?.name, 'Lhakpa Tsering');
      expect(invited?.invitePending, isTrue);
      expect(container.read(teamProvider).requireValue, hasLength(7));
    });

    test('people cannot change their own role', () async {
      final container = await createSignedInContainer();
      final team = await container.read(teamProvider.future);
      final me = team.firstWhere((member) => member.isYou);

      final result = await container
          .read(teamProvider.notifier)
          .updateRole(me, Role.volunteer);

      expect(
        result.failureOrNull,
        isA<PermissionFailure>().having(
          (f) => f.reason,
          'reason',
          PermissionReason.ownRole,
        ),
      );
      container.read(appMessengerProvider.notifier).dismiss();
    });

    test('a removed member can be restored (Undo)', () async {
      final container = await createSignedInContainer();
      final team = await container.read(teamProvider.future);
      final viewModel = container.read(teamProvider.notifier);
      final ruth = team.firstWhere((member) => member.name == 'Ruth Abernathy');

      await viewModel.remove(ruth);
      expect(container.read(teamProvider).requireValue, hasLength(5));

      await viewModel.restore(ruth);
      expect(await container.read(teamProvider.future), hasLength(6));
    });

    test('a new role is saved for that person alone', () async {
      final container = await createSignedInContainer();
      final team = await container.read(teamProvider.future);
      final sonam = team.firstWhere(
        (member) => member.name == 'Sonam Wangchuk',
      );

      final result = await container
          .read(teamProvider.notifier)
          .updateRole(sonam, Role.accountant);

      expect(result.valueOrNull?.role, Role.accountant);
      final roles = {
        for (final member in container.read(teamProvider).requireValue)
          member.email: member.role,
      };
      expect(roles['sonam.w@gmail.com'], Role.accountant);
      expect(roles['dolma@jangchub.org'], Role.admin);
      expect(
        roles.values.where((role) => role == Role.accountant),
        hasLength(2),
      );
    });

    test('the invitation goes to the mail app or the share sheet, already '
        'written: nothing else tells them', () async {
      final launcher = RecordingLauncher();
      final sharer = RecordingSharer();
      final container = await createSignedInContainer(
        overrides: [
          contactLauncherProvider.overrideWithValue(launcher),
          messageSharerProvider.overrideWithValue(sharer),
        ],
      );
      final team = await container.read(teamProvider.future);
      final ruth = team.firstWhere((member) => member.invitePending);
      final viewModel = container.read(teamProvider.notifier);

      await viewModel.emailInvite(ruth, subject: 'The temple', body: 'Sign in');
      await viewModel.shareInvite(subject: 'The temple', body: 'Sign in');

      expect(launcher.emailed, ['ruth.a@example.com']);
      expect(launcher.written.single, (subject: 'The temple', body: 'Sign in'));
      expect(sharer.shared.single, (text: 'Sign in', subject: 'The temple'));

      // A device with no mail app says so.
      launcher.failWith = const UnavailableFailure();
      final result = await viewModel.emailInvite(
        ruth,
        subject: 'The temple',
        body: 'Sign in',
      );
      expect(result.failureOrNull, isA<UnavailableFailure>());
      expect(container.read(appMessengerProvider)?.isFailure, isTrue);
      container.read(appMessengerProvider.notifier).dismiss();
    });

    testWidgets('adding someone hands the admin the message that tells them '
        'how to sign in', (tester) async {
      await loadAppFonts();
      tester.setScreenSize(const Size(390, 844));
      final launcher = RecordingLauncher();
      final sharer = RecordingSharer();
      final container = createContainer(
        overrides: [
          contactLauncherProvider.overrideWithValue(launcher),
          messageSharerProvider.overrideWithValue(sharer),
        ],
      );
      await tester.pumpApp(container);
      await tester.runAsync(() => signIn(container));
      container.read(routerProvider).go(AppRoutes.team);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Invite someone'));
      await tester.pumpAndSettle();
      // No email is promised: none is sent.
      expect(find.text('Email they will get'), findsNothing);
      await tester.enterText(
        find.byType(TextField),
        'lhakpa.tsering@example.com',
      );
      await tester.ensureVisible(find.text('Add to team'));
      await tester.tap(find.text('Add to team'));
      await tester.pumpAndSettle();

      expect(find.text('Tell them how to sign in'), findsOneWidget);
      const message =
          'Tashi Delek! Dolma Tsering has added you to Jangchub Choling on '
          'NorbuFlow as Front Desk Volunteer.\n\n'
          'To begin, install the NorbuFlow app, type '
          'lhakpa.tsering@example.com on the sign-in screen and tap “Email '
          'me a sign-in link”. No password is needed.';
      expect(find.text(message), findsOneWidget);

      await tester.ensureVisible(find.text('Email it to them'));
      await tester.tap(find.text('Email it to them'));
      await tester.pumpAndSettle();
      expect(launcher.emailed, ['lhakpa.tsering@example.com']);
      expect(launcher.written.single, (
        subject: 'Jangchub Choling on NorbuFlow',
        body: message,
      ));

      await tester.ensureVisible(find.text('Share another way'));
      await tester.tap(find.text('Share another way'));
      await tester.pumpAndSettle();
      expect(sharer.shared.single.text, message);

      await tester.ensureVisible(find.text('Done'));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Tell them how to sign in'), findsNothing);
      // On the team, like Ruth, as someone who has yet to sign in.
      expect(find.text('Lhakpa Tsering'), findsOneWidget);
      expect(find.text('Not signed in yet'), findsNWidgets(2));
    });

    testWidgets('the message can be sent again to someone who has not '
        'signed in', (tester) async {
      await loadAppFonts();
      tester.setScreenSize(const Size(390, 844));
      final sharer = RecordingSharer();
      final container = createContainer(
        overrides: [messageSharerProvider.overrideWithValue(sharer)],
      );
      await tester.pumpApp(container);
      await tester.runAsync(() => signIn(container));
      container.read(routerProvider).go(AppRoutes.team);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Ruth Abernathy'));
      await tester.tap(find.text('Ruth Abernathy'));
      await tester.pumpAndSettle();
      expect(
        find.text('ruth.a@example.com · not signed in yet'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Send the sign-in message again'));
      await tester.tap(find.text('Send the sign-in message again'));
      await tester.pumpAndSettle();

      expect(find.text('Tell them how to sign in'), findsOneWidget);
      await tester.ensureVisible(find.text('Share another way'));
      await tester.tap(find.text('Share another way'));
      await tester.pumpAndSettle();
      expect(sharer.shared.single.text, contains('ruth.a@example.com'));
      expect(sharer.shared.single.text, contains('as Volunteer'));
    });
  });

  group('temple settings', () {
    TempleSettingsViewModel settingsOf(ProviderContainer container) {
      _keep(container, templeSettingsViewModelProvider);
      return container.read(templeSettingsViewModelProvider.notifier);
    }

    test('saved details show everywhere the temple does', () async {
      final container = await createSignedInContainer();
      final settings = settingsOf(container)
        ..setNameEn('Jangchub Choling Toronto')
        ..setAddress('1 Temple Road, Toronto')
        ..setSignatory('Geshe Lobsang')
        ..setAccent(AccentPreset.saffron);

      expect(await settings.save(), isTrue);

      final temple = container.read(currentTempleProvider)!;
      expect(temple.nameEn, 'Jangchub Choling Toronto');
      expect(temple.address, '1 Temple Road, Toronto');
      expect(temple.signatory, 'Geshe Lobsang');
      expect(temple.accent, AccentPreset.saffron);
      expect(container.read(templeSettingsViewModelProvider).saving, isFalse);
      // The other temple is as it was.
      final other = container
          .read(templesProvider)
          .requireValue
          .firstWhere((m) => m.temple.id == FakeTemples.drolmaId);
      expect(other.temple.nameEn, 'Drolma Ling Centre');
    });

    test('a temple keeps a name', () async {
      final container = await createSignedInContainer();
      final settings = settingsOf(container)..setNameEn('   ');

      expect(await settings.save(), isFalse);

      expect(
        container.read(templeSettingsViewModelProvider).nameIssue,
        ValidationIssue.templeNameRequired,
      );
      expect(container.read(currentTempleProvider)?.nameEn, 'Jangchub Choling');
    });

    test('a name the ID card cannot print is said under the field, and '
        'goes when it is changed', () async {
      final temples = _Temples()
        ..writeFailure = const ValidationFailure({
          'name': ValidationIssue.templeNameUnsupported,
        });
      final container = await createSignedInContainer(
        overrides: [templeRepositoryProvider.overrideWithValue(temples)],
      );
      final settings = settingsOf(container)..setNameEn('བྱང་ཆུབ་ཆོས་གླིང་།');

      expect(await settings.save(), isFalse);

      final state = container.read(templeSettingsViewModelProvider);
      expect(state.nameIssue, ValidationIssue.templeNameUnsupported);
      expect(state.saving, isFalse);
      expect(state.draft.nameEn, 'བྱང་ཆུབ་ཆོས་གླིང་།');
      // Shown inline, so no toast as well.
      expect(container.read(appMessengerProvider), isNull);
      expect(container.read(currentTempleProvider)?.nameEn, 'Jangchub Choling');

      settings.setNameEn('Jangchub Choling Toronto');
      expect(container.read(templeSettingsViewModelProvider).nameIssue, isNull);
      expect(await settings.save(), isTrue);
    });

    test('any other failure is said in a toast, and the edits are '
        'kept', () async {
      final temples = _Temples()..writeFailure = const NetworkFailure();
      final container = await createSignedInContainer(
        overrides: [templeRepositoryProvider.overrideWithValue(temples)],
      );
      final settings = settingsOf(container)..setAddress('1 Temple Road');

      expect(await settings.save(), isFalse);

      final state = container.read(templeSettingsViewModelProvider);
      expect(state.nameIssue, isNull);
      expect(state.draft.address, '1 Temple Road');
      expect(
        container.read(appMessengerProvider)?.failure,
        isA<NetworkFailure>(),
      );
      container.read(appMessengerProvider.notifier).dismiss();
    });

    test('a picked logo is saved at once, apart from edits not yet '
        'saved', () async {
      final container = await createSignedInContainer(
        overrides: [photoPickerProvider.overrideWithValue(OnePhoto(frontPage))],
      );
      final settings = settingsOf(container)..setNameEn('Not saved yet');

      expect(await settings.pickLogo(), isTrue);

      final saved = container.read(currentTempleProvider)!;
      expect((saved.logo! as MemoryPhoto).bytes, frontPage);
      expect(saved.nameEn, 'Jangchub Choling');
      final state = container.read(templeSettingsViewModelProvider);
      expect((state.draft.logo! as MemoryPhoto).bytes, frontPage);
      expect(state.draft.nameEn, 'Not saved yet');
      expect(state.uploadingLogo, isFalse);
    });

    test('a logo that could not be saved leaves the one there was', () async {
      final temples = _Temples()
        ..writeFailure = const ValidationFailure({
          'logo': ValidationIssue.photoUnreadable,
        });
      final container = await createSignedInContainer(
        overrides: [
          templeRepositoryProvider.overrideWithValue(temples),
          photoPickerProvider.overrideWithValue(OnePhoto(frontPage)),
        ],
      );
      final settings = settingsOf(container);

      expect(await settings.pickLogo(), isFalse);

      expect(container.read(currentTempleProvider)?.logo, isNull);
      final state = container.read(templeSettingsViewModelProvider);
      expect(state.draft.logo, isNull);
      expect(state.uploadingLogo, isFalse);
      expect(container.read(appMessengerProvider)?.isFailure, isTrue);
      container.read(appMessengerProvider.notifier).dismiss();
    });
  });

  group('adding a temple', () {
    AddTempleViewModel formOf(ProviderContainer container) {
      _keep(container, addTempleViewModelProvider);
      return container.read(addTempleViewModelProvider.notifier);
    }

    test('starts where the device is, and offers where temples '
        'are', () async {
      Future<AddTempleState> on(String? zone) async {
        final container = await createSignedInContainer(
          overrides: [homeTimeZoneProvider.overrideWithValue(zone)],
        );
        formOf(container);
        return container.read(addTempleViewModelProvider);
      }

      final kathmandu = await on('Asia/Kathmandu');
      expect(kathmandu.timeZone, 'Asia/Kathmandu');
      expect(kathmandu.timeZones, TempleTimeZones.common);

      // Somewhere not on the list is offered first.
      final auckland = await on('Pacific/Auckland');
      expect(auckland.timeZone, 'Pacific/Auckland');
      expect(auckland.timeZones, [
        'Pacific/Auckland',
        ...TempleTimeZones.common,
      ]);

      // A device that cannot say starts on the first of the list.
      final unknown = await on(null);
      expect(unknown.timeZone, 'America/Toronto');
    });

    test('needs a name, and asks for nothing without one', () async {
      final temples = _Temples();
      final container = await createSignedInContainer(
        overrides: [templeRepositoryProvider.overrideWithValue(temples)],
      );
      final form = formOf(container)..setName('  ');

      expect(await form.submit(), isNull);

      expect(
        container.read(addTempleViewModelProvider).nameIssue,
        ValidationIssue.templeNameRequired,
      );
      expect(temples.asked, isEmpty);
    });

    test('adds the temple, moves into it, and lists it with the '
        'others', () async {
      final temples = _Temples();
      final container = await createSignedInContainer(
        overrides: [templeRepositoryProvider.overrideWithValue(temples)],
      );
      final form = formOf(container)
        ..setName(' Tashi Choling ')
        ..setDescription(' Nyingma tradition · Calgary ')
        ..setTimeZone('America/Edmonton');

      final added = await form.submit();

      final sent = temples.asked.single;
      expect(sent.name, 'Tashi Choling');
      expect(sent.description, 'Nyingma tradition · Calgary');
      expect(sent.timeZone, 'America/Edmonton');
      expect(added?.nameEn, 'Tashi Choling');
      expect(container.read(currentTempleIdProvider), added!.id);
      expect(container.read(myRoleProvider), Role.admin);
      expect(
        container
            .read(templesProvider)
            .requireValue
            .map((membership) => membership.temple.nameEn),
        ['Drolma Ling Centre', 'Jangchub Choling', 'Tashi Choling'],
      );
    });

    test('tried again after a lost answer, sends the same request, so one '
        'temple is added', () async {
      final temples = _Temples()..writeFailure = const NetworkFailure();
      final container = await createSignedInContainer(
        overrides: [
          templeRepositoryProvider.overrideWithValue(temples),
          newIdProvider.overrideWithValue(() => 'request-1'),
        ],
      );
      final form = formOf(container)..setName('Tashi Choling');

      expect(await form.submit(), isNull);
      // Said in a toast; the form is ready to be sent again.
      expect(
        container.read(appMessengerProvider)?.failure,
        isA<NetworkFailure>(),
      );
      container.read(appMessengerProvider.notifier).dismiss();
      expect(container.read(addTempleViewModelProvider).submitting, isFalse);
      expect(container.read(currentTempleIdProvider), FakeTemples.jangchubId);

      final added = await form.submit();
      await form.submit();

      expect(added, isNotNull);
      expect(temples.asked.map((temple) => temple.id), [
        'request-1',
        'request-1',
        'request-1',
      ]);
      expect(container.read(templesProvider).requireValue, hasLength(3));
    });

    test('a name the ID card cannot print is said under the field', () async {
      final temples = _Temples()
        ..writeFailure = const ValidationFailure({
          'name': ValidationIssue.templeNameTooLong,
        });
      final container = await createSignedInContainer(
        overrides: [templeRepositoryProvider.overrideWithValue(temples)],
      );
      final form = formOf(container)..setName('A very long name indeed');

      expect(await form.submit(), isNull);

      final state = container.read(addTempleViewModelProvider);
      expect(state.nameIssue, ValidationIssue.templeNameTooLong);
      expect(state.submitting, isFalse);
      expect(container.read(appMessengerProvider), isNull);
      expect(container.read(templesProvider).requireValue, hasLength(2));
    });
  });

  group('offerings', () {
    test(
      'a Puja request issues a receipt and feeds the prayer lists',
      () async {
        final container = await createSignedInContainer();
        final provider = pujaViewModelProvider(false);
        final subscription = container.listen(provider, (_, _) {});
        addTearDown(subscription.close);
        await container.read(provider.future);
        final before = await container.read(prayerListsProvider.future);
        final viewModel = container.read(provider.notifier);

        await viewModel.next(); // ceremony → names
        viewModel
          ..setNameInput(PrayerGroup.living, '  Yangchen Dolma ')
          ..addName(PrayerGroup.living);
        await viewModel.next(); // names → sponsor
        await viewModel.next(); // blocked: no sponsor yet
        expect(
          container.read(provider).requireValue.sponsorIssue,
          ValidationIssue.sponsorRequired,
        );
        viewModel.setSponsor('Yangchen Dolma');
        await viewModel.next(); // sponsor → review
        await viewModel.next(); // save

        final state = container.read(provider).requireValue;
        expect(state.receipt?.amount, 108);
        expect(state.receipt?.number, startsWith('R-2026-'));

        final after = await container.read(prayerListsProvider.future);
        final names = after.expand((list) => list.living);
        expect(names, contains('Yangchen Dolma'));
        expect(names.length, before.expand((list) => list.living).length + 1);
      },
    );
  });

  group('volunteers', () {
    test('assigning fills the shift and refreshes the calendar', () async {
      final container = await createSignedInContainer();
      final month = DateTime(2026, 10);
      final shifts = await container.read(monthShiftsProvider(month).future);
      final open = shifts.firstWhere((shift) => shift.open >= 1);
      final day = open.date;

      final subscription = container.listen(
        assignBoardProvider(day),
        (_, _) {},
      );
      addTearDown(subscription.close);
      await container.read(volunteersProvider.future);
      final viewModel = container.read(assignViewModelProvider(day).notifier)
        ..selectShift(open.id);

      final board = container.read(assignBoardProvider(day)).requireValue;
      final away = board.choices.firstWhere(
        (choice) => choice.volunteer.name == 'Tashi Dorje',
      );
      expect(viewModel.toggle(away, open), PickOutcome.away);

      final free = board.choices.firstWhere((choice) => choice.selectable);
      expect(viewModel.toggle(free, open), PickOutcome.changed);
      await viewModel.confirm(
        container.read(assignBoardProvider(day)).requireValue,
      );

      final done = container.read(assignViewModelProvider(day)).done;
      expect(done?.names, [free.volunteer.name]);
      final refreshed = await container.read(monthShiftsProvider(month).future);
      expect(
        refreshed.firstWhere((shift) => shift.id == open.id).volunteers,
        contains(free.volunteer.name),
      );
    });

    test('weeks run Sunday to Saturday within the month', () {
      final weeks = weeksOfMonth(DateTime(2026, 10));
      expect(weeks.first.map((d) => d.day), [1, 2, 3]);
      expect(weeks[1].first.weekday, DateTime.sunday);
      expect(weeks.last.last.day, 31);
      expect(weeks.expand((week) => week), hasLength(31));
    });
  });

  group('Tibetan calendar', () {
    test('converts Western dates and finds practice days', () {
      final calendar = PhugpaTibetanCalendar();
      final day = calendar.dayOf(DateTime(2026, 9, 30));
      expect(day.month, inInclusiveRange(1, 12));
      expect(day.day, inInclusiveRange(1, 30));

      final upcoming = calendar.upcomingPracticeDays(DateTime(2026, 9, 30));
      expect(upcoming, hasLength(3));
      for (final date in upcoming) {
        expect(calendar.practiceOn(date), isNotNull);
      }
    });
  });
}
