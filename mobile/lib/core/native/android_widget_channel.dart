import 'dart:async';

import 'package:flutter/services.dart';

import '../../features/widgets/widget_models.dart';

enum PinWidgetResult {
  requested,
  unsupported,
  failed,
}

/// Platform channel bridge to Songnest's native Android AppWidget providers.
class AndroidWidgetChannel {
  AndroidWidgetChannel({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel('com.songnest.app/widget'),
        _eventChannel = eventChannel ??
            const EventChannel('com.songnest.app/widget_actions');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  Stream<String>? _actionStream;

  /// Broadcast stream of user actions tapped on a home screen widget:
  /// `play_pause`, `next`, `previous`, `toggle_like`, `open_app`.
  Stream<String> get actionStream {
    return _actionStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((event) => event is String)
        .cast<String>()
        .handleError((Object _) {});
  }

  /// Syncs both widget customization config and current playback state to
  /// Android SharedPreferences and triggers an immediate redraw of all placed
  /// Songnest widgets.
  Future<bool> syncState({
    required HomeWidgetConfig config,
    required HomeWidgetPlaybackSnapshot snapshot,
  }) async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>('syncState', {
        'config': config.toJson(),
        'playback': snapshot.toJson(),
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// Requests Android's launcher to pin the chosen widget style directly onto
  /// the user's home screen (Android 8.0+ / API 26+).
  Future<PinWidgetResult> requestPinWidget(HomeWidgetStyle style) async {
    try {
      final raw = await _methodChannel.invokeMethod<String>(
        'requestPinWidget',
        {'style': style.id},
      );
      return switch (raw) {
        'requested' => PinWidgetResult.requested,
        'unsupported' => PinWidgetResult.unsupported,
        _ => PinWidgetResult.failed,
      };
    } catch (_) {
      return PinWidgetResult.unsupported;
    }
  }

  /// Returns the number of currently placed widgets per style id plus `total`.
  Future<Map<String, int>> getPlacedWidgetCounts() async {
    try {
      final raw = await _methodChannel
          .invokeMapMethod<String, dynamic>('getPlacedWidgetCounts');
      if (raw == null) return const {'total': 0};
      final out = <String, int>{};
      raw.forEach((key, value) {
        if (value is num) out[key] = value.toInt();
      });
      return out;
    } catch (_) {
      return const {'total': 0};
    }
  }
}
