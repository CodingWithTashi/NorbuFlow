import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_failure.dart';
import '../../../../core/error/command.dart';
import '../../../../core/error/result.dart';
import '../../../auth/presentation/view_models/auth_view_model.dart';
import '../../data/temple_repositories.dart';
import '../../domain/role.dart';
import '../../domain/temple.dart';
import '../../domain/temple_features.dart';

/// The temples the signed-in person belongs to. Single source of truth for
/// temple details: saving settings updates this list and everything that
/// shows a temple name, logo or accent follows.
class TemplesViewModel extends AsyncNotifier<List<TempleMembership>> {
  @override
  Future<List<TempleMembership>> build() async {
    final user = ref.watch(authViewModelProvider.select((auth) => auth.user));
    if (user == null) return const [];
    return ref.watch(templeRepositoryProvider).fetchMemberships(user.id);
  }

  List<TempleMembership> get _memberships => state.value ?? const [];

  /// Asks again which temples are theirs: one they were just added to, or a
  /// changed role, then shows without restarting. What is shown stays until
  /// the answer arrives, and stays if none does.
  Future<void> refresh() async {
    final user = ref.read(authViewModelProvider).user;
    if (user == null) return;
    final result = await runCommand(
      ref,
      () => ref.read(templeRepositoryProvider).fetchMemberships(user.id),
      notify: false,
      source: 'temple.refresh',
    );
    if (result case Ok(:final value) when ref.mounted) {
      state = AsyncData(value);
    }
  }

  /// Saves a temple's details. With [notify] off the caller shows a failure
  /// itself, beside the field it is about.
  Future<Result<Temple>> saveTemple(Temple temple, {bool notify = true}) async {
    final result = await runCommand(
      ref,
      () => ref.read(templeRepositoryProvider).updateTemple(temple),
      notify: notify,
      source: 'temple.update',
    );
    if (result case Ok(:final value) when ref.mounted) _replace(value);
    return result;
  }

  Future<Result<Temple>> saveLogo(String templeId, Uint8List image) async {
    final result = await runCommand(
      ref,
      () => ref.read(templeRepositoryProvider).updateLogo(templeId, image),
      source: 'temple.updateLogo',
    );
    if (result case Ok(:final value) when ref.mounted) _replace(value);
    return result;
  }

  /// Adds a temple, which whoever is signed in then runs. The caller shows a
  /// failure itself, beside the field it is about.
  Future<Result<TempleMembership>> addTemple(NewTemple temple) async {
    final result = await runCommand(
      ref,
      () => ref.read(templeRepositoryProvider).addTemple(temple),
      notify: false,
      source: 'temple.add',
    );
    if (result case Ok(:final value) when ref.mounted) {
      // In the backend's order, by name. A request sent twice adds it once.
      state = AsyncData(
        [
          for (final membership in _memberships)
            if (membership.temple.id != value.temple.id) membership,
          value,
        ]..sort(
          (a, b) => a.temple.nameEn.toLowerCase().compareTo(
            b.temple.nameEn.toLowerCase(),
          ),
        ),
      );
    }
    return result;
  }

  void _replace(Temple temple) => state = AsyncData([
    for (final membership in _memberships)
      membership.temple.id == temple.id
          ? membership.copyWith(temple: temple)
          : membership,
  ]);
}

final templesProvider =
    AsyncNotifierProvider<TemplesViewModel, List<TempleMembership>>(
      TemplesViewModel.new,
    );

/// Whether whoever is signed in may add a temple: those who already run one.
final canAddTempleProvider = Provider<bool>(
  (ref) => (ref.watch(templesProvider).value ?? const []).any(
    (membership) => membership.role.canManageTemple,
  ),
);

/// The temple worked in when the app last ran, read from the device before
/// the first frame. `bootstrap` overrides this with the saved value.
final initialTempleIdProvider = Provider<String?>((ref) => null);

/// Which temple the person is working in. Kept on the device, so the app
/// opens where it was left; cleared on sign-out.
class CurrentTempleIdViewModel extends Notifier<String?> {
  /// The saved temple belongs to the session the device restored, not to
  /// whoever signs in after it, so it is offered once.
  bool _offered = false;

  TempleSelectionStore get _store => ref.read(templeSelectionStoreProvider);

  @override
  String? build() {
    // Rebuilding on any sign-in change resets the selection.
    final signedIn = ref.watch(
      authViewModelProvider.select((auth) => auth.isSignedIn),
    );
    ref.listen(templesProvider, (_, temples) => _check(temples));

    final saved = _offered ? null : ref.read(initialTempleIdProvider);
    _offered = true;
    if (signedIn) return saved;
    // Whoever signs in next is asked which temple.
    unawaited(_store.clear());
    return null;
  }

  void select(String templeId) {
    state = templeId;
    unawaited(_store.write(templeId));
  }

  /// Leaves a temple that turns out not to be theirs any more, which sends
  /// the person back to choose one.
  void _check(AsyncValue<List<TempleMembership>> temples) {
    final current = state;
    if (current == null || temples.isLoading) return;
    if (!temples.hasValue) {
      // The list could not be loaded. The picker says why and offers to try
      // again; the saved choice is kept for the next launch.
      if (temples.hasError) state = null;
      return;
    }
    if (temples.requireValue.any((m) => m.temple.id == current)) return;
    state = null;
    unawaited(_store.clear());
  }
}

final currentTempleIdProvider =
    NotifierProvider<CurrentTempleIdViewModel, String?>(
      CurrentTempleIdViewModel.new,
    );

/// The current temple id for temple-scoped providers. Watching this is what
/// makes a provider reload when the person switches temple.
final activeTempleIdProvider = Provider<String>((ref) {
  return ref.watch(currentTempleIdProvider) ??
      (throw const NoTempleSelectedFailure());
});

final currentMembershipProvider = Provider<TempleMembership?>((ref) {
  final id = ref.watch(currentTempleIdProvider);
  final memberships = ref.watch(templesProvider).value;
  if (id == null || memberships == null) return null;
  for (final membership in memberships) {
    if (membership.temple.id == id) return membership;
  }
  return null;
});

final currentTempleProvider = Provider<Temple?>(
  (ref) => ref.watch(currentMembershipProvider)?.temple,
);

/// The signed-in person's real role at the current temple.
final myRoleProvider = Provider<Role>(
  (ref) => ref.watch(currentMembershipProvider)?.role ?? Role.member,
);

/// A role the admin is previewing ("See their home screen"), if any.
class RolePreviewViewModel extends Notifier<Role?> {
  @override
  Role? build() {
    // A preview never survives a temple switch.
    ref.watch(currentTempleIdProvider);
    return null;
  }

  void preview(Role role) => state = role;

  void exit() => state = null;
}

final rolePreviewProvider = NotifierProvider<RolePreviewViewModel, Role?>(
  RolePreviewViewModel.new,
);

/// The role whose Home screen is shown: the preview if one is active.
final homeRoleProvider = Provider<Role>(
  (ref) => ref.watch(rolePreviewProvider) ?? ref.watch(myRoleProvider),
);

/// The Home cards shown: the role's, less those the temple has switched off.
final homeActionsProvider = Provider<List<HomeAction>>((ref) {
  final features =
      ref.watch(currentTempleProvider)?.features ?? const TempleFeatures.all();
  return [
    for (final action in ref.watch(homeRoleProvider).homeActions)
      if (features.showsHome(action)) action,
  ];
});
