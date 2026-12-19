import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../error/app_failure.dart';

/// Hands a written message to another app (WhatsApp, Messages, a mail app)
/// through the device's share sheet. Nothing is sent from here: the person
/// picks who it goes to and sends it themselves.
abstract interface class MessageSharer {
  Future<void> share(String text, {String? subject});
}

final class DeviceMessageSharer implements MessageSharer {
  const DeviceMessageSharer();

  @override
  Future<void> share(String text, {String? subject}) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: subject,
          sharePositionOrigin: _middleOfScreen(),
        ),
      );
    } on Object catch (error) {
      // A platform with no share sheet.
      throw UnavailableFailure(cause: error);
    }
  }

  /// Where an iPad's share sheet points to: it shows none without a place.
  static Rect? _middleOfScreen() {
    final view = PlatformDispatcher.instance.implicitView;
    if (view == null) return null;
    final size = view.physicalSize / view.devicePixelRatio;
    return Rect.fromCenter(
      center: size.center(Offset.zero),
      width: 1,
      height: 1,
    );
  }
}

final messageSharerProvider = Provider<MessageSharer>(
  (ref) => const DeviceMessageSharer(),
);
