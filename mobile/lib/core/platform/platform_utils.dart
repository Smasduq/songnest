import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

bool get isDesktop =>
    !kIsWeb && (Platform.isLinux || Platform.isMacOS || Platform.isWindows);

bool get isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// No-op on desktop where haptic feedback has no hardware support.
class Haptics {
  static void selectionClick() {
    if (isMobile) HapticFeedback.selectionClick();
  }

  static void lightImpact() {
    if (isMobile) HapticFeedback.lightImpact();
  }

  static void mediumImpact() {
    if (isMobile) HapticFeedback.mediumImpact();
  }

  static void heavyImpact() {
    if (isMobile) HapticFeedback.heavyImpact();
  }
}
