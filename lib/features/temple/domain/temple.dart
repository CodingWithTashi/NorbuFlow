import 'package:flutter/foundation.dart';

import '../../../core/models/photo_source.dart';
import '../../../core/theme/accent_preset.dart';
import 'role.dart';
import 'temple_features.dart';

/// A temple's portal: the details printed on its ID cards and receipts.
@immutable
class Temple {
  const Temple({
    required this.id,
    required this.nameEn,
    required this.nameBo,
    required this.monogram,
    required this.tradition,
    required this.url,
    required this.accent,
    required this.charityRegistration,
    required this.address,
    required this.signatory,
    this.logo,
    this.features = const TempleFeatures.all(),
  });

  final String id;
  final String nameEn;
  final String nameBo;

  /// Two-letter mark used on badges and as the member-number prefix.
  final String monogram;

  /// Lineage and city, e.g. "Gelug tradition · Toronto".
  final String tradition;
  final String url;
  final AccentPreset accent;
  final String charityRegistration;
  final String address;

  /// Name printed above the signature line on receipts.
  final String signatory;
  final PhotoSource? logo;

  /// What its app shows.
  final TempleFeatures features;

  /// A line to tell it from other temples by: its web address, or failing
  /// that what it says about itself. Null if it has neither.
  String? get caption {
    if (url.isNotEmpty) return url;
    return tradition.isEmpty ? null : tradition;
  }

  Temple copyWith({
    String? nameEn,
    String? nameBo,
    String? tradition,
    AccentPreset? accent,
    String? charityRegistration,
    String? address,
    String? signatory,
    PhotoSource? logo,
    TempleFeatures? features,
  }) {
    return Temple(
      id: id,
      nameEn: nameEn ?? this.nameEn,
      nameBo: nameBo ?? this.nameBo,
      monogram: monogram,
      tradition: tradition ?? this.tradition,
      url: url,
      accent: accent ?? this.accent,
      charityRegistration: charityRegistration ?? this.charityRegistration,
      address: address ?? this.address,
      signatory: signatory ?? this.signatory,
      logo: logo ?? this.logo,
      features: features ?? this.features,
    );
  }
}

/// A temple an admin adds from the app. It starts with the standard ID card
/// and the tabs every temple starts with.
@immutable
class NewTemple {
  const NewTemple({
    required this.id,
    required this.name,
    required this.description,
    required this.timeZone,
  });

  /// Names the request, not the temple: sent again with the same id, the
  /// temple added the first time comes back instead of a second one.
  final String id;
  final String name;

  /// Lineage and city. May be empty.
  final String description;

  /// Where "today" is decided for its dates, e.g. `America/Toronto`.
  final String timeZone;
}

/// A temple the signed-in person belongs to, and what they do there.
@immutable
class TempleMembership {
  const TempleMembership({required this.temple, required this.role});

  final Temple temple;
  final Role role;

  TempleMembership copyWith({Temple? temple}) =>
      TempleMembership(temple: temple ?? this.temple, role: role);
}

/// Someone with access to a temple's portal. Their [email] is who they are
/// there: it is what they sign in with.
@immutable
class TeamMember {
  const TeamMember({
    required this.name,
    required this.email,
    required this.role,
    this.isYou = false,
    this.invitePending = false,
  });

  final String name;
  final String email;
  final Role role;

  /// The signed-in person's own entry.
  final bool isYou;

  /// Added to the team but has not signed in yet.
  final bool invitePending;

  /// People cannot change their own role: an admin who demoted themselves
  /// could lock the temple out. Another admin has to do it.
  bool canTakeRole(Role newRole) => !isYou || newRole == role;

  TeamMember copyWith({Role? role}) => TeamMember(
    name: name,
    email: email,
    role: role ?? this.role,
    isYou: isYou,
    invitePending: invitePending,
  );
}

abstract interface class TempleRepository {
  /// Temples [userId] has been invited to, with their role at each.
  Future<List<TempleMembership>> fetchMemberships(String userId);

  /// Saves the details of [temple] and returns it as saved. Its logo is not
  /// part of this: see [updateLogo]. A name the temple's ID card cannot print
  /// fails as a `ValidationFailure` keyed `name`.
  Future<Temple> updateTemple(Temple temple);

  /// Replaces the temple's logo with [image] and returns the temple with the
  /// logo as it was kept.
  Future<Temple> updateLogo(String templeId, Uint8List image);

  /// Adds [temple], run by whoever is signed in, who must already run one.
  Future<TempleMembership> addTemple(NewTemple temple);
}

abstract interface class TeamRepository {
  Future<List<TeamMember>> fetchTeam(String templeId);

  /// Puts [email] on the team, which is what lets them sign in. Nothing is
  /// sent to them. Fails with `ConflictFailure(alreadyOnTeam)` if they are on it.
  Future<TeamMember> invite(
    String templeId, {
    required String email,
    required Role role,
  });

  Future<TeamMember> updateRole(String templeId, String email, Role role);

  Future<void> remove(String templeId, String email);

  /// Puts back a member removed moments ago (the Undo on the toast).
  Future<void> restore(String templeId, TeamMember member);
}

/// The temple last worked in on this device, so that the app opens in it.
abstract interface class TempleSelectionStore {
  Future<String?> read();

  Future<void> write(String templeId);

  Future<void> clear();
}
