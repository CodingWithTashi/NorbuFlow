import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/data/backend.dart';
import '../../../core/error/failure_mapper.dart';
import '../../../core/models/photo_source.dart';
import '../../../core/theme/accent_preset.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../domain/role.dart';
import '../domain/temple.dart';
import '../domain/temple_features.dart';

/// The temples the backend has assigned to whoever is signed in, and what
/// an admin changes about them.
final class FirebaseTempleRepository implements TempleRepository {
  FirebaseTempleRepository(this._backend);

  /// A logo is redrawn before it is kept, which takes longer than most calls.
  static const _logoTimeout = Duration(seconds: 40);

  final Backend _backend;

  /// The backend knows who is calling, so [userId] is not sent.
  @override
  Future<List<TempleMembership>> fetchMemberships(String userId) =>
      guardFailures(() async {
        final response = await _backend.call('temples-list');
        return [
          for (final temple in response['temples']! as List)
            _membershipFromJson(temple),
        ];
      });

  @override
  Future<Temple> updateTemple(Temple temple) => guardFailures(() async {
    final response = await _backend.call(
      'temples-update',
      input: {
        'templeId': temple.id,
        'name': temple.nameEn,
        'nameBo': temple.nameBo,
        'description': temple.tradition,
        'address': temple.address,
        'charityRegistration': temple.charityRegistration,
        'signatory': temple.signatory,
        'accent': temple.accent.name,
      },
    );
    return _membershipFromJson(response['temple']).temple;
  });

  @override
  Future<Temple> updateLogo(String templeId, Uint8List image) =>
      guardFailures(() async {
        final response = await _backend.call(
          'temples-uploadLogo',
          input: {'templeId': templeId, 'logo': base64Encode(image)},
          timeout: _logoTimeout,
        );
        return _membershipFromJson(response['temple']).temple;
      });

  @override
  Future<TempleMembership> addTemple(NewTemple temple) =>
      guardFailures(() async {
        final response = await _backend.call(
          'temples-add',
          input: {
            'id': temple.id,
            'name': temple.name,
            'description': temple.description,
            'timeZone': temple.timeZone,
          },
        );
        return _membershipFromJson(response['temple']);
      });

  static TempleMembership _membershipFromJson(Object? json) {
    final fields = jsonObject(json);
    final name = fields['name']! as String;
    final logo = fields['logo'] as String?;
    // Empty from a backend older than Temple settings.
    String text(String field) => fields[field] as String? ?? '';
    return TempleMembership(
      role: Role.values.byName(fields['role']! as String),
      temple: Temple(
        id: fields['id']! as String,
        nameEn: name,
        nameBo: text('nameBo'),
        monogram: initialsOf(name),
        // The one line a temple says about itself.
        tradition: fields['description']! as String,
        url: '',
        // A colour this version does not know is shown as the first.
        accent:
            AccentPreset.values.asNameMap()[fields['accent']] ??
            AccentPreset.maroon,
        charityRegistration: text('charityRegistration'),
        address: text('address'),
        signatory: text('signatory'),
        logo: logo == null ? null : MemoryPhoto(base64Decode(logo)),
        features: _featuresFromJson(fields['features']),
      ),
    );
  }

  /// `tab.members`, `home.addMember`: names this version does not know are
  /// skipped. A backend that sends none shows everything.
  static TempleFeatures _featuresFromJson(Object? json) {
    if (json == null) return const TempleFeatures.all();
    final names = (json as List).whereType<String>().toSet();
    return TempleFeatures(
      tabs: {
        for (final tab in TempleTab.values)
          if (names.contains('tab.${tab.name}')) tab,
      },
      homeActions: {
        for (final action in HomeAction.values)
          if (names.contains('home.${action.name}')) action,
      },
    );
  }
}
