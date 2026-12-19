import 'package:flutter/foundation.dart';

import '../../../core/data/fake_repository.dart';
import '../../../core/error/app_failure.dart';
import '../../../core/models/photo_source.dart';
import '../../../core/theme/accent_preset.dart';
import '../../../core/utils/formatters.dart';
import '../domain/role.dart';
import '../domain/temple.dart';

/// Demo temples in Canada. Tibetan copy is a first pass and needs review by
/// a native reader; logos are placeholders.
abstract final class FakeTemples {
  static const jangchubId = 'jc';
  static const drolmaId = 'dl';

  static const all = [
    Temple(
      id: jangchubId,
      nameEn: 'Jangchub Choling',
      nameBo: 'བྱང་ཆུབ་ཆོས་གླིང་།',
      monogram: 'JC',
      tradition: 'Gelug tradition · Toronto',
      url: 'jangchub.norbuflow.app',
      accent: AccentPreset.maroon,
      charityRegistration: 'Registered Charity No. 81942 7731 RR0001',
      address: '412 Lansdowne Ave, Toronto ON M6H 3Y2',
      signatory: 'Geshe Lobsang Tenzin',
    ),
    Temple(
      id: drolmaId,
      nameEn: 'Drolma Ling Centre',
      nameBo: 'སྒྲོལ་མ་གླིང་།',
      monogram: 'DL',
      tradition: 'Kagyu tradition · Vancouver',
      url: 'drolmaling.norbuflow.app',
      accent: AccentPreset.lapisBlue,
      charityRegistration: 'Registered Charity No. 10457 2286 RR0001',
      address: '88 East 10th Ave, Vancouver BC V5T 1Z8',
      signatory: 'Lama Karma Wangdu',
    ),
  ];

  /// Who the demo is signed in as, on the team of a temple they add.
  static const you = TeamMember(
    name: 'Dolma Tsering',
    email: 'dolma@jangchub.org',
    role: Role.admin,
    isYou: true,
  );

  static const teams = <String, List<TeamMember>>{
    jangchubId: [
      TeamMember(
        name: 'Dolma Tsering',
        email: 'dolma@jangchub.org',
        role: Role.admin,
        isYou: true,
      ),
      TeamMember(
        name: 'Geshe Lobsang Tenzin',
        email: 'geshe.lobsang@jangchub.org',
        role: Role.geshe,
      ),
      TeamMember(
        name: 'Karma Tsering',
        email: 'karma.treasurer@gmail.com',
        role: Role.accountant,
      ),
      TeamMember(
        name: 'Sonam Wangchuk',
        email: 'sonam.w@gmail.com',
        role: Role.frontDesk,
      ),
      TeamMember(
        name: 'Pema Lhamo',
        email: 'pema.lhamo@outlook.com',
        role: Role.coordinator,
      ),
      TeamMember(
        name: 'Ruth Abernathy',
        email: 'ruth.a@example.com',
        role: Role.volunteer,
        invitePending: true,
      ),
    ],
    drolmaId: [
      TeamMember(
        name: 'Ani Choedon',
        email: 'choedon@drolmaling.ca',
        role: Role.admin,
      ),
      TeamMember(
        name: 'Dolma Tsering',
        email: 'dolma@jangchub.org',
        role: Role.accountant,
        isYou: true,
      ),
      TeamMember(
        name: 'Lama Karma Wangdu',
        email: 'lama.karma@drolmaling.ca',
        role: Role.geshe,
      ),
      TeamMember(
        name: 'Tashi Dorje',
        email: 'tashi.d@gmail.com',
        role: Role.frontDesk,
      ),
    ],
  };
}

final class FakeTempleRepository extends FakeRepository
    implements TempleRepository {
  FakeTempleRepository(super.latency);

  final Map<String, Temple> _temples = {
    for (final temple in FakeTemples.all) temple.id: temple,
  };

  /// Temples added here, by the id of the request that added each.
  final Map<String, Temple> _added = {};

  @override
  Future<List<TempleMembership>> fetchMemberships(String userId) => respond(
    () => [for (final temple in _temples.values) _membership(temple)],
  );

  @override
  Future<Temple> updateTemple(Temple temple) => respond(() {
    if (!_temples.containsKey(temple.id)) throw const NotFoundFailure();
    return _temples[temple.id] = temple;
  });

  @override
  Future<Temple> updateLogo(String templeId, Uint8List image) => respond(() {
    final temple = _temples[templeId];
    if (temple == null) throw const NotFoundFailure();
    return _temples[templeId] = temple.copyWith(logo: MemoryPhoto(image));
  });

  @override
  Future<TempleMembership> addTemple(NewTemple temple) => respond(() {
    final added = _added.putIfAbsent(temple.id, () {
      final name = temple.name.trim();
      return Temple(
        id: 'added-${_added.length + 1}',
        nameEn: name,
        nameBo: '',
        monogram: initialsOf(name),
        tradition: temple.description.trim(),
        url: '',
        accent: AccentPreset.maroon,
        charityRegistration: '',
        address: '',
        signatory: '',
      );
    });
    _temples[added.id] = added;
    return _membership(added);
  });

  /// The demo's own role at [temple]; whoever adds a temple runs it.
  static TempleMembership _membership(Temple temple) => TempleMembership(
    temple: temple,
    role:
        FakeTemples.teams[temple.id]
            ?.firstWhere((member) => member.isYou)
            .role ??
        Role.admin,
  );
}

final class FakeTeamRepository extends FakeRepository
    implements TeamRepository {
  FakeTeamRepository(super.latency);

  final Map<String, List<TeamMember>> _teams = {
    for (final entry in FakeTemples.teams.entries)
      entry.key: List.of(entry.value),
  };

  // A temple the demo has no team for is one it added: its admin alone.
  List<TeamMember> _team(String templeId) =>
      _teams.putIfAbsent(templeId, () => [FakeTemples.you]);

  @override
  Future<List<TeamMember>> fetchTeam(String templeId) =>
      respond(() => List.unmodifiable(_team(templeId)));

  @override
  Future<TeamMember> invite(
    String templeId, {
    required String email,
    required Role role,
  }) => respond(() {
    final team = _team(templeId);
    final normalised = email.trim().toLowerCase();
    if (team.any((member) => member.email.toLowerCase() == normalised)) {
      throw const ConflictFailure(reason: ConflictReason.alreadyOnTeam);
    }
    final invited = TeamMember(
      name: _nameFromEmail(email.trim()),
      email: email.trim(),
      role: role,
      invitePending: true,
    );
    team.add(invited);
    return invited;
  });

  @override
  Future<TeamMember> updateRole(String templeId, String email, Role role) =>
      respond(() {
        final team = _team(templeId);
        final index = team.indexWhere((member) => member.email == email);
        if (index < 0) throw const NotFoundFailure();
        return team[index] = team[index].copyWith(role: role);
      });

  // As the backend does: taking off someone who is already gone is done.
  @override
  Future<void> remove(String templeId, String email) => respond(() {
    _team(templeId).removeWhere((member) => member.email == email);
  });

  @override
  Future<void> restore(String templeId, TeamMember member) => respond(() {
    final team = _team(templeId);
    if (team.every((existing) => existing.email != member.email)) {
      team.add(member);
    }
  });

  /// `ruth.a@example.com` → `Ruth A`, until they sign in and set a name.
  static String _nameFromEmail(String email) {
    final local = email.split('@').first.replaceAll(RegExp(r'[._]'), ' ');
    return local
        .split(' ')
        .where((word) => word.isNotEmpty)
        .map((word) => word[0].toUpperCase() + word.substring(1))
        .join(' ');
  }
}
