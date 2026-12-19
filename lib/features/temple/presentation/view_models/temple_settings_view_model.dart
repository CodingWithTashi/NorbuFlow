import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_failure.dart';
import '../../../../core/error/command.dart';
import '../../../../core/error/validation_issue.dart';
import '../../../../core/feedback/app_messenger.dart';
import '../../../../core/services/photo_picker.dart';
import '../../../../core/theme/accent_preset.dart';
import '../../../../core/utils/validators.dart';
import '../../domain/temple.dart';
import 'temple_session.dart';

@immutable
class TempleSettingsState {
  const TempleSettingsState({
    required this.draft,
    this.nameIssue,
    this.saving = false,
    this.uploadingLogo = false,
  });

  /// Edits not yet saved.
  final Temple draft;
  final ValidationIssue? nameIssue;
  final bool saving;

  /// A logo has been picked and is on its way to the backend.
  final bool uploadingLogo;

  TempleSettingsState copyWith({
    Temple? draft,
    ValidationIssue? Function()? nameIssue,
    bool? saving,
    bool? uploadingLogo,
  }) {
    return TempleSettingsState(
      draft: draft ?? this.draft,
      nameIssue: nameIssue == null ? this.nameIssue : nameIssue(),
      saving: saving ?? this.saving,
      uploadingLogo: uploadingLogo ?? this.uploadingLogo,
    );
  }
}

class TempleSettingsViewModel extends Notifier<TempleSettingsState> {
  @override
  TempleSettingsState build() {
    // Read, not watch: saving must not reset a draft that is being edited.
    final temple = ref.read(currentTempleProvider);
    if (temple == null) throw const NoTempleSelectedFailure();
    return TempleSettingsState(draft: temple);
  }

  void setNameEn(String value) => state = state.copyWith(
    draft: state.draft.copyWith(nameEn: value),
    nameIssue: () => null,
  );

  void setNameBo(String value) => _edit(state.draft.copyWith(nameBo: value));

  void setTradition(String value) =>
      _edit(state.draft.copyWith(tradition: value));

  void setAddress(String value) => _edit(state.draft.copyWith(address: value));

  void setCharityRegistration(String value) =>
      _edit(state.draft.copyWith(charityRegistration: value));

  void setSignatory(String value) =>
      _edit(state.draft.copyWith(signatory: value));

  void setAccent(AccentPreset accent) =>
      _edit(state.draft.copyWith(accent: accent));

  void _edit(Temple draft) => state = state.copyWith(draft: draft);

  /// Picks a logo and saves it straight away, independently of the other
  /// unsaved fields. Returns whether the logo changed.
  Future<bool> pickLogo() async {
    final picked = await runCommand(
      ref,
      () => ref.read(photoPickerProvider).pick(PhotoOrigin.gallery),
      source: 'temple.pickLogo',
    );
    final bytes = picked.valueOrNull;
    if (bytes == null || !ref.mounted) return false;

    state = state.copyWith(uploadingLogo: true);
    final result = await ref
        .read(templesProvider.notifier)
        .saveLogo(state.draft.id, bytes);
    if (!ref.mounted) return result.isOk;
    // The logo as it was kept; the fields being edited stay as they are.
    final logo = result.valueOrNull?.logo;
    state = state.copyWith(
      uploadingLogo: false,
      draft: logo == null ? null : state.draft.copyWith(logo: logo),
    );
    return result.isOk;
  }

  Future<bool> save() async {
    final issue = Validators.required(
      state.draft.nameEn,
      ValidationIssue.templeNameRequired,
    );
    if (issue != null) {
      state = state.copyWith(nameIssue: () => issue);
      return false;
    }
    state = state.copyWith(saving: true);
    final result = await ref
        .read(templesProvider.notifier)
        .saveTemple(state.draft, notify: false);
    if (!ref.mounted) return result.isOk;

    final failure = result.failureOrNull;
    final refused = failure is ValidationFailure
        ? failure.issues['name']
        : null;
    // Only a name the ID card cannot print is about a field; anything else
    // goes to a toast.
    if (failure != null && refused == null) {
      ref.read(appMessengerProvider.notifier).showFailure(failure);
    }
    state = state.copyWith(
      saving: false,
      nameIssue: () => refused,
      // As the backend tidied it.
      draft: result.valueOrNull,
    );
    return result.isOk;
  }
}

final templeSettingsViewModelProvider =
    NotifierProvider.autoDispose<TempleSettingsViewModel, TempleSettingsState>(
      TempleSettingsViewModel.new,
    );
