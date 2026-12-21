import 'package:flutter/services.dart';

class NativeBackendStatus {
  const NativeBackendStatus({
    required this.embeddedAvailable,
    required this.serverStarted,
    required this.pythonReady,
    this.pythonReport,
    this.lastError,
  });

  final bool embeddedAvailable;
  final bool serverStarted;
  final bool pythonReady;
  final String? pythonReport;
  final String? lastError;

  static const NativeBackendStatus unavailable = NativeBackendStatus(
    embeddedAvailable: false,
    serverStarted: false,
    pythonReady: false,
  );

  factory NativeBackendStatus.fromMap(Map<Object?, Object?> map) {
    return NativeBackendStatus(
      embeddedAvailable: map['embeddedAvailable'] == true,
      serverStarted: map['serverStarted'] == true,
      pythonReady: map['pythonReady'] == true,
      pythonReport: map['pythonReport'] as String?,
      lastError: map['lastError'] as String?,
    );
  }
}

/// Dart bridge to `MainActivity`'s `com.songnest.app/backend` MethodChannel.
class NativeBackendChannel {
  NativeBackendChannel({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.songnest.app/backend');

  final MethodChannel _channel;

  Future<NativeBackendStatus> fetchStatus() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('status');
      if (raw == null) return NativeBackendStatus.unavailable;
      return NativeBackendStatus.fromMap(raw);
    } on MissingPluginException {
      return NativeBackendStatus.unavailable;
    } on PlatformException catch (e) {
      return NativeBackendStatus(
        embeddedAvailable: false,
        serverStarted: false,
        pythonReady: false,
        lastError: e.message,
      );
    }
  }

  Future<NativeBackendStatus> restart({int port = 8787}) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'restart',
        {'port': port},
      );
      if (raw == null) return NativeBackendStatus.unavailable;
      return NativeBackendStatus.fromMap(raw);
    } on MissingPluginException {
      return NativeBackendStatus.unavailable;
    } on PlatformException catch (e) {
      return NativeBackendStatus(
        embeddedAvailable: false,
        serverStarted: false,
        pythonReady: false,
        lastError: e.message,
      );
    }
  }
}
