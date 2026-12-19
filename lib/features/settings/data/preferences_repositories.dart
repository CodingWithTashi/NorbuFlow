import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../domain/app_preferences.dart';
import 'device_preferences_repository.dart';
import 'in_memory_preferences_repository.dart';

/// On the device in a real build; the demo and tests start afresh each time.
final preferencesRepositoryProvider = Provider<PreferencesRepository>(
  (ref) => ref.watch(appConfigProvider).useFirebase
      ? DevicePreferencesRepository()
      : InMemoryPreferencesRepository(),
);
