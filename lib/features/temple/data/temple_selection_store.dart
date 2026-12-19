import 'package:shared_preferences/shared_preferences.dart';

import '../domain/temple.dart';

/// Keeps the temple last worked in on the device, between launches.
final class DeviceTempleSelectionStore implements TempleSelectionStore {
  static const _key = 'temple.current';

  final _preferences = SharedPreferencesAsync();

  @override
  Future<String?> read() => _preferences.getString(_key);

  @override
  Future<void> write(String templeId) async {
    try {
      await _preferences.setString(_key, templeId);
    } on Object {
      // Not kept this time: the next launch asks which temple.
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _preferences.remove(_key);
    } on Object {
      // Left behind: it is used only if that temple is still theirs.
    }
  }
}

/// Keeps it for as long as the app runs: the demo, and tests.
final class MemoryTempleSelectionStore implements TempleSelectionStore {
  String? templeId;

  @override
  Future<String?> read() async => templeId;

  @override
  Future<void> write(String templeId) async => this.templeId = templeId;

  @override
  Future<void> clear() async => templeId = null;
}
