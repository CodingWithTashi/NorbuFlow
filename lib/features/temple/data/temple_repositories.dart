import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/data/backend.dart';
import '../domain/temple.dart';
import 'fake_temple_repository.dart';
import 'firebase_team_repository.dart';
import 'firebase_temple_repository.dart';
import 'temple_selection_store.dart';

final templeRepositoryProvider = Provider<TempleRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (!config.useFirebase) return FakeTempleRepository(config.fakeLatency);
  return FirebaseTempleRepository(ref.watch(backendProvider));
});

final teamRepositoryProvider = Provider<TeamRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (!config.useFirebase) return FakeTeamRepository(config.fakeLatency);
  return FirebaseTeamRepository(ref.watch(backendProvider));
});

/// On the device with the backend on; the demo asks which temple every time.
final templeSelectionStoreProvider = Provider<TempleSelectionStore>(
  (ref) => ref.watch(appConfigProvider).useFirebase
      ? DeviceTempleSelectionStore()
      : MemoryTempleSelectionStore(),
);
