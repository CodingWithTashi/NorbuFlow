import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_failure.dart';
import '../../../../core/error/validation_issue.dart';
import '../../../../core/feedback/app_messenger.dart';
import '../../../../core/services/device_time_zone.dart';
import '../../../../core/utils/ids.dart';
import '../../../../core/utils/validators.dart';
import '../../domain/temple.dart';
import '../../domain/temple_time_zones.dart';
import 'temple_session.dart';

@immutable
class AddTempleState {
  const AddTempleState({
    required this.requestId,
    required this.timeZone,
    required this.timeZones,
    this.name = '',
    this.description = '',
    this.nameIssue,
    this.submitting = false,
  });

  /// Sent with every attempt, so that trying again after a lost answer
  /// returns the temple already added instead of adding a second.
  final String requestId;
  final String name;

  /// Lineage and city.
  final String description;
  final String timeZone;

  /// The zones to choose from: this device's first.
  final List<String> timeZones;
  final ValidationIssue? nameIssue;
  final bool submitting;

  AddTempleState copyWith({
    String? name,
    String? description,
    String? timeZone,
    ValidationIssue? Function()? nameIssue,
    bool? submitting,
  }) {
    return AddTempleState(
      requestId: requestId,
      timeZones: timeZones,
      name: name ?? this.name,
      description: description ?? this.description,
      timeZone: timeZone ?? this.timeZone,
      nameIssue: nameIssue == null ? this.nameIssue : nameIssue(),
      submitting: submitting ?? this.submitting,
    );
  }
}

/// Form state for "Add a temple". Whoever adds one runs it.
class AddTempleViewModel extends Notifier<AddTempleState> {
  @override
  AddTempleState build() {
    // A temple is most likely where the device adding it is.
    final device = ref.watch(homeTimeZoneProvider);
    final zones = TempleTimeZones.offered(device);
    return AddTempleState(
      requestId: ref.read(newIdProvider)(),
      timeZone: device ?? zones.first,
      timeZones: zones,
    );
  }

  void setName(String value) =>
      state = state.copyWith(name: value, nameIssue: () => null);

  void setDescription(String value) =>
      state = state.copyWith(description: value);

  void setTimeZone(String value) => state = state.copyWith(timeZone: value);

  /// Adds the temple and moves into it. Returns it, or null if the form
  /// needs attention.
  Future<Temple?> submit() async {
    final issue = Validators.required(
      state.name,
      ValidationIssue.templeNameRequired,
    );
    if (issue != null) {
      state = state.copyWith(nameIssue: () => issue);
      return null;
    }
    state = state.copyWith(submitting: true);
    final result = await ref
        .read(templesProvider.notifier)
        .addTemple(
          NewTemple(
            id: state.requestId,
            name: state.name.trim(),
            description: state.description.trim(),
            timeZone: state.timeZone,
          ),
        );
    final added = result.valueOrNull?.temple;
    if (!ref.mounted) return added;

    final failure = result.failureOrNull;
    final refused = failure is ValidationFailure
        ? failure.issues['name']
        : null;
    // Only a name the ID card cannot print is about a field; anything else
    // goes to a toast.
    if (failure != null && refused == null) {
      ref.read(appMessengerProvider.notifier).showFailure(failure);
    }
    state = state.copyWith(submitting: false, nameIssue: () => refused);
    if (added != null) {
      ref.read(currentTempleIdProvider.notifier).select(added.id);
    }
    return added;
  }
}

final addTempleViewModelProvider =
    NotifierProvider.autoDispose<AddTempleViewModel, AddTempleState>(
      AddTempleViewModel.new,
    );
