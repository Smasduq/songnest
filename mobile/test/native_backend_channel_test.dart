import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songnest_mobile/core/native/native_backend_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.songnest.app/backend');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('fetchStatus parses embedded Rust + Python report', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'status');
      return {
        'embeddedAvailable': true,
        'serverStarted': true,
        'pythonReady': true,
        'pythonReport': '{"python":"3.11","yt_dlp":"2026.08.19"}',
        'lastError': null,
      };
    });

    final bridge = NativeBackendChannel();
    final status = await bridge.fetchStatus();
    expect(status.embeddedAvailable, isTrue);
    expect(status.serverStarted, isTrue);
    expect(status.pythonReady, isTrue);
    expect(status.pythonReport, contains('2026.08.19'));
  });

  test('fetchStatus degrades cleanly when channel is missing', () async {
    final bridge = NativeBackendChannel();
    final status = await bridge.fetchStatus();
    expect(status.embeddedAvailable, isFalse);
    expect(status.serverStarted, isFalse);
    expect(status.pythonReady, isFalse);
  });

  test('restart forwards port argument', () async {
    int? capturedPort;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'restart');
      capturedPort = (call.arguments as Map)['port'] as int?;
      return {
        'embeddedAvailable': true,
        'serverStarted': true,
        'pythonReady': true,
      };
    });

    final bridge = NativeBackendChannel();
    final status = await bridge.restart(port: 8789);
    expect(capturedPort, 8789);
    expect(status.serverStarted, isTrue);
  });
}
