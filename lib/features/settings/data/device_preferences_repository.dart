import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/error/failure_mapper.dart';
import '../../../core/utils/json.dart';
import '../domain/app_preferences.dart';

/// Keeps preferences on the device, so the language and display someone
/// chose are still theirs the next time the app opens.
final class DevicePreferencesRepository implements PreferencesRepository {
  static const _key = 'preferences';

  final _preferences = SharedPreferencesAsync();

  @override
  Future<AppPreferences> load() => guardFailures(() async {
    final saved = await _preferences.getString(_key);
    if (saved == null) return const AppPreferences();
    final fields = jsonObject(jsonDecode(saved));
    return AppPreferences(
      // A language this version does not have falls back to English.
      language: AppLanguage.values.firstWhere(
        (language) => language.code == fields['language'],
        orElse: () => AppLanguage.english,
      ),
      darkMode: fields['darkMode'] == true,
      simpleMode: fields['simpleMode'] == true,
      onboardingSeen: fields['onboardingSeen'] == true,
    );
  });

  @override
  Future<void> save(AppPreferences preferences) => guardFailures(
    () => _preferences.setString(
      _key,
      jsonEncode({
        'language': preferences.language.code,
        'darkMode': preferences.darkMode,
        'simpleMode': preferences.simpleMode,
        'onboardingSeen': preferences.onboardingSeen,
      }),
    ),
  );
}
