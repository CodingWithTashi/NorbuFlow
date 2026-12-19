import '../../../core/data/backend.dart';
import '../../../core/error/app_failure.dart';
import '../../../core/error/failure_mapper.dart';
import '../../../core/utils/json.dart';
import '../domain/role.dart';
import '../domain/temple.dart';

/// A temple's team as the backend keeps it. Being on it is what lets someone
/// sign in, so an invite takes effect at once.
final class FirebaseTeamRepository implements TeamRepository {
  FirebaseTeamRepository(this._backend);

  final Backend _backend;

  @override
  Future<List<TeamMember>> fetchTeam(String templeId) => guardFailures(
    () async {
      final response = await _backend.call(
        'temples-team',
        input: {'templeId': templeId},
      );
      return [
        for (final member in response['team']! as List) _memberFromJson(member),
      ];
    },
  );

  @override
  Future<TeamMember> invite(
    String templeId, {
    required String email,
    required Role role,
  }) => guardFailures(() async {
    final response = await _backend.call(
      'temples-invite',
      input: {'templeId': templeId, 'email': email, 'role': role.name},
    );
    return _memberFromJson(response['member']);
  });

  @override
  Future<TeamMember> updateRole(String templeId, String email, Role role) =>
      guardFailures(() async {
        final response = await _backend.call(
          'temples-setRole',
          input: {'templeId': templeId, 'email': email, 'role': role.name},
        );
        return _memberFromJson(response['member']);
      });

  @override
  Future<void> remove(String templeId, String email) => guardFailures(() async {
    await _backend.call(
      'temples-removeStaff',
      input: {'templeId': templeId, 'email': email},
    );
  });

  @override
  Future<void> restore(String templeId, TeamMember member) async {
    try {
      await invite(templeId, email: member.email, role: member.role);
    } on ConflictFailure catch (failure) {
      // Someone put them back meanwhile, which is what was wanted.
      if (failure.reason != ConflictReason.alreadyOnTeam) rethrow;
    }
  }

  static TeamMember _memberFromJson(Object? json) {
    final fields = jsonObject(json);
    return TeamMember(
      name: fields['name']! as String,
      email: fields['email']! as String,
      role: Role.values.byName(fields['role']! as String),
      isYou: fields['you'] == true,
      invitePending: fields['pending'] == true,
    );
  }
}
