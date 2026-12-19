import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Build-time switches: which backend the app talks to, and whether the
/// "Demo only" shortcuts are shown.
class AppConfig {
  const AppConfig({
    this.useFirebase = false,
    this.functionsRegion = 'us-central1',
    this.functionsEmulatorHost = '',
    this.demoMode = true,
    this.demoEmail = 'dolma@jangchub.org',
    this.demoSignInLink = 'https://norbuflow.app/demo-sign-in',
    this.fakeLatency = const Duration(milliseconds: 350),
    bool? demoMembers,
    bool? firebaseBuild,
  }) : _demoMembers = demoMembers,
       _firebaseBuild = firebaseBuild;

  /// This build's configuration. `--dart-define=USE_FIREBASE=false` runs it
  /// where no Firebase app is configured (web, desktop).
  ///
  /// The "Demo only" shortcuts stand in for what the fakes cannot do, so they
  /// are for a build that is all fakes. A real build shows them only while the
  /// person browses the demo ([asDemo]).
  const AppConfig.fromEnvironment()
    : this(
        useFirebase: const bool.fromEnvironment(
          'USE_FIREBASE',
          defaultValue: true,
        ),
        demoMode: !const bool.fromEnvironment(
          'USE_FIREBASE',
          defaultValue: true,
        ),
        functionsEmulatorHost: const String.fromEnvironment(
          'FUNCTIONS_EMULATOR_HOST',
        ),
      );

  /// Off, every repository is an in-memory fake and Firebase is never
  /// initialised. Tests run this way.
  final bool useFirebase;

  /// Where the Cloud Functions run. Must match `functions/src/core/options.ts`.
  final String functionsRegion;

  /// Set to call functions served by `firebase emulators:start` instead of
  /// the deployed ones (`10.0.2.2` from the Android emulator). Empty for none.
  final String functionsEmulatorHost;

  /// Shows shortcuts that simulate actions the fake backend cannot perform.
  final bool demoMode;

  /// Address pre-filled on the sign-in screen when sign-in is simulated.
  final String demoEmail;

  /// What the "Demo only" button passes off as the emailed link.
  final String demoSignInLink;

  /// Round-trip delay simulated by the fake repositories.
  final Duration fakeLatency;

  final bool? _demoMembers;
  final bool? _firebaseBuild;

  /// Whether this build was made to use Firebase, whatever the demo is doing.
  /// Who is signed in follows the build, not the demo: the demo never signs
  /// anyone in anywhere.
  bool get firebaseBuild => _firebaseBuild ?? useFirebase;

  /// The same build running the demo: every repository is a fake, so nothing
  /// the person does leaves the device, and the "Demo only" shortcuts show.
  AppConfig asDemo() => AppConfig(
    functionsRegion: functionsRegion,
    functionsEmulatorHost: functionsEmulatorHost,
    demoEmail: demoEmail,
    demoSignInLink: demoSignInLink,
    fakeLatency: fakeLatency,
    demoMembers: true,
    firebaseBuild: firebaseBuild,
  );

  /// Whether sign-in is simulated: no email is sent, so a "Demo only" button
  /// stands in for tapping the link.
  bool get demoSignIn => demoMode && !useFirebase;

  /// Whether members are still the demo (the wizard and a drawn card), not
  /// New ID card and the backend's card. Follows [useFirebase] unless set.
  bool get demoMembers => _demoMembers ?? !useFirebase;
}

/// What this build was made with. Everything else reads [appConfigProvider].
final buildConfigProvider = Provider<AppConfig>(
  (ref) => const AppConfig.fromEnvironment(),
);

/// Whether the person is browsing the demo: sample data on the device, no
/// account, nothing sent anywhere. Set from the sign-in screen, and cleared
/// when they leave.
class DemoSession extends Notifier<bool> {
  @override
  bool build() => false;

  void enter() => state = true;

  void leave() => state = false;
}

final demoSessionProvider = NotifierProvider<DemoSession, bool>(
  DemoSession.new,
);

/// This run's configuration: the build's, or the demo's while it is open.
/// Every repository watches it, so entering or leaving the demo swaps them all.
final appConfigProvider = Provider<AppConfig>((ref) {
  final build = ref.watch(buildConfigProvider);
  return ref.watch(demoSessionProvider) ? build.asDemo() : build;
});
