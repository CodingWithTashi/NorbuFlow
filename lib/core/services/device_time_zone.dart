import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

/// Which time zone this device is set to, by its IANA name
/// (`America/Toronto`), or null if it cannot say.
abstract interface class DeviceTimeZone {
  Future<String?> name();
}

final class PlatformDeviceTimeZone implements DeviceTimeZone {
  const PlatformDeviceTimeZone();

  @override
  Future<String?> name() async {
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      return zone.identifier.isEmpty ? null : zone.identifier;
    } on Object {
      // A platform that does not tell apps its time zone.
      return null;
    }
  }
}

final deviceTimeZoneProvider = Provider<DeviceTimeZone>(
  (ref) => const PlatformDeviceTimeZone(),
);

/// The time zone a temple added on this device is taken to be in until
/// someone picks another. `bootstrap` overrides this with the device's own.
final homeTimeZoneProvider = Provider<String?>((ref) => null);
