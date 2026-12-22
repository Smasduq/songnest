import 'package:flutter/services.dart';

/// Launches Android's built-in system Audio Equalizer / Bass Boost panel
/// bound to Songnest's active `just_audio` audio session ID.
class AndroidEqualizerChannel {
  static const MethodChannel _channel =
      MethodChannel('com.songnest.app/equalizer');

  Future<bool> openSystemEqualizer({int? audioSessionId}) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'open',
        {'sessionId': audioSessionId ?? 0},
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }
}
