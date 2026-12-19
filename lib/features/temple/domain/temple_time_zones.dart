/// The time zones offered when a temple is added, by their IANA names: where
/// the temples that use NorbuFlow are. The device's own is offered too.
abstract final class TempleTimeZones {
  static const common = [
    'America/Toronto',
    'America/Vancouver',
    'America/Edmonton',
    'America/Winnipeg',
    'America/Halifax',
    'America/New_York',
    'America/Chicago',
    'America/Denver',
    'America/Los_Angeles',
    'Europe/London',
    'Europe/Paris',
    'Europe/Zurich',
    'Asia/Kolkata',
    'Asia/Kathmandu',
    'Asia/Thimphu',
    'Asia/Taipei',
    'Australia/Sydney',
  ];

  /// What to offer on a device set to [device]: its own zone first.
  static List<String> offered(String? device) => [
    if (device != null && !common.contains(device)) device,
    ...common,
  ];
}
