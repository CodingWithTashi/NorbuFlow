import 'package:flutter_test/flutter_test.dart';
import 'package:norbu_flow/core/config/app_config.dart';
import 'package:norbu_flow/features/settings/data/device_preferences_repository.dart';
import 'package:norbu_flow/features/settings/data/in_memory_preferences_repository.dart';
import 'package:norbu_flow/features/settings/data/preferences_repositories.dart';
import 'package:norbu_flow/features/settings/domain/app_preferences.dart';
import 'package:norbu_flow/features/settings/presentation/view_models/preferences_view_model.dart';
import 'package:norbu_flow/features/temple/data/temple_repositories.dart';
import 'package:norbu_flow/features/temple/data/temple_selection_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/test_app.dart';

void main() {
  // What the device keeps, in place of its real storage.
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('preferences on the device', () {
    test('are the defaults until something is chosen', () async {
      final preferences = await DevicePreferencesRepository().load();

      expect(preferences.language, AppLanguage.english);
      expect(preferences.darkMode, isFalse);
      expect(preferences.simpleMode, isFalse);
      expect(preferences.onboardingSeen, isFalse);
    });

    test('are still there the next time the app opens', () async {
      await DevicePreferencesRepository().save(
        const AppPreferences(
          language: AppLanguage.tibetan,
          darkMode: true,
          simpleMode: true,
          onboardingSeen: true,
        ),
      );

      // A new one, as after a restart.
      final preferences = await DevicePreferencesRepository().load();

      expect(preferences.language, AppLanguage.tibetan);
      expect(preferences.darkMode, isTrue);
      expect(preferences.simpleMode, isTrue);
      expect(preferences.onboardingSeen, isTrue);
    });

    test('keep each choice as it is made', () async {
      final container = createContainer(
        config: const AppConfig(useFirebase: true),
      );
      container.read(preferencesProvider.notifier)
        ..setLanguage(AppLanguage.tibetan)
        ..setSimpleMode(true);
      await Future<void>.delayed(Duration.zero);

      final kept = await DevicePreferencesRepository().load();

      expect(kept.language, AppLanguage.tibetan);
      expect(kept.simpleMode, isTrue);
      expect(kept.darkMode, isFalse);
    });

    test('fall back to English for a language this version does not '
        'have', () async {
      await SharedPreferencesAsync().setString(
        'preferences',
        '{"language":"zh","darkMode":true}',
      );

      final preferences = await DevicePreferencesRepository().load();

      expect(preferences.language, AppLanguage.english);
      expect(preferences.darkMode, isTrue);
    });

    test('are kept by a real build, and not by the demo or a test', () {
      final real = createContainer(config: const AppConfig(useFirebase: true));
      final demo = createContainer();

      expect(
        real.read(preferencesRepositoryProvider),
        isA<DevicePreferencesRepository>(),
      );
      expect(
        demo.read(preferencesRepositoryProvider),
        isA<InMemoryPreferencesRepository>(),
      );
    });
  });

  group('the temple last worked in', () {
    test('is kept on the device until it is cleared', () async {
      final store = DeviceTempleSelectionStore();
      expect(await store.read(), isNull);

      await store.write('drolma-ling-centre');
      // A new one, as after a restart.
      expect(await DeviceTempleSelectionStore().read(), 'drolma-ling-centre');

      await store.clear();
      expect(await DeviceTempleSelectionStore().read(), isNull);
    });

    test('is kept by a real build; the demo asks every time', () {
      final real = createContainer(config: const AppConfig(useFirebase: true));
      final demo = createContainer();

      expect(
        real.read(templeSelectionStoreProvider),
        isA<DeviceTempleSelectionStore>(),
      );
      expect(
        demo.read(templeSelectionStoreProvider),
        isA<MemoryTempleSelectionStore>(),
      );
    });
  });
}
