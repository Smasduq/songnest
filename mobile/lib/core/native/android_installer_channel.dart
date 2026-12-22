import 'package:flutter/services.dart';

class InstallCapability {
  const InstallCapability({
    required this.available,
    required this.needsPermission,
    this.abis = const [],
  });

  final bool available;
  final bool needsPermission;
  final List<String> abis;

  static const InstallCapability unavailable = InstallCapability(
    available: false,
    needsPermission: false,
  );
}

class InstallOutcome {
  const InstallOutcome({required this.status, this.message});

  /// `"installed" | "cancelled" | "failed"`
  final String status;
  final String? message;
}

class AndroidInstallerChannel {
  AndroidInstallerChannel({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methods =
            methodChannel ?? const MethodChannel('com.songnest.app/installer'),
        _events = eventChannel ??
            const EventChannel('com.songnest.app/installer_events');

  final MethodChannel _methods;
  final EventChannel _events;

  Future<InstallCapability> canInstall() async {
    try {
      final raw = await _methods.invokeMethod<Map<Object?, Object?>>('canInstall');
      if (raw == null) return InstallCapability.unavailable;
      final abisRaw = raw['abis'];
      final abis = abisRaw is List
          ? abisRaw.whereType<String>().toList()
          : const <String>[];
      return InstallCapability(
        available: raw['available'] == true,
        needsPermission: raw['needsPermission'] == true,
        abis: abis,
      );
    } on MissingPluginException {
      return InstallCapability.unavailable;
    } on PlatformException {
      return InstallCapability.unavailable;
    }
  }

  Future<void> openInstallSettings() =>
      _methods.invokeMethod<void>('openInstallSettings');

  Future<void> install(String url) =>
      _methods.invokeMethod<void>('install', {'url': url});

  Stream<InstallOutcome> get outcomes =>
      _events.receiveBroadcastStream().map((event) {
        if (event is Map) {
          return InstallOutcome(
            status: event['status'] as String? ?? 'failed',
            message: event['message'] as String?,
          );
        }
        return const InstallOutcome(status: 'failed');
      });
}
