import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songnest_mobile/app/providers.dart';
import 'package:songnest_mobile/core/api/music_api_client.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/core/theme/songnest_theme.dart';
import 'package:songnest_mobile/features/diagnostics/diagnostics_screen.dart';
import 'package:songnest_mobile/features/updates/updates_service.dart';

void main() {
  test('compareReleaseTags orders semver and prereleases accurately', () {
    expect(compareReleaseTags('v0.5.0', '0.4.3'), greaterThan(0));
    expect(compareReleaseTags('0.4.3', 'v0.4.3'), 0);
    expect(compareReleaseTags('0.4.2', '0.4.3'), lessThan(0));
    expect(compareReleaseTags('0.5.0', '0.5.0-alpha.1'), greaterThan(0));
    expect(compareReleaseTags('not-a-tag', '0.4.3'), isNull);
  });

  test('pickAndroidApk prefers single-ABI APK matching device ABI', () {
    const assets = [
      ReleaseAsset(name: 'Songnest-0.5.0-universal.apk', downloadUrl: 'u', size: 150),
      ReleaseAsset(name: 'Songnest-0.5.0-armv7.apk', downloadUrl: 'v7', size: 40),
      ReleaseAsset(name: 'Songnest-0.5.0-arm64.apk', downloadUrl: '64', size: 45),
      ReleaseAsset(name: 'Songnest-0.5.0.dmg', downloadUrl: 'dmg', size: 80),
    ];

    expect(
      pickAndroidApk(assets, supportedAbis: const ['arm64-v8a'])?.name,
      'Songnest-0.5.0-arm64.apk',
    );
    expect(
      pickAndroidApk(assets, supportedAbis: const ['armeabi-v7a'])?.name,
      'Songnest-0.5.0-armv7.apk',
    );
    expect(
      pickAndroidApk(assets, supportedAbis: const ['x86_64'])?.name,
      'Songnest-0.5.0-universal.apk',
    );
  });

  testWidgets(
      'DiagnosticsScreen displays custom server status and saves Netscape cookies',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PrefsStore(await SharedPreferences.getInstance());
    await prefs.setBackendMode(BackendMode.customServer);
    String? postedCookies;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsStoreProvider.overrideWithValue(prefs),
          musicApiProvider.overrideWithValue(
            MusicApiClient(
              baseUrlProvider: () => 'http://127.0.0.1:8787',
              clientFactory: () => MockClient((req) async {
                if (req.url.path == '/api/downloader') {
                  return http.Response(
                    jsonEncode({
                      'backend': 'songnestpy',
                      'binary_source': 'embedded',
                      'path': 'songnestpy',
                      'version': '2026.08.19',
                      'latest_known_version': '2026.08.19',
                      'update_available': false,
                      'last_check_at': 0,
                      'health': 'ok',
                      'last_error': '',
                      'js_runtimes': [],
                      'js_runtime_setting': 'auto',
                      'ejs_note': '',
                    }),
                    200,
                  );
                }
                if (req.url.path == '/api/cookies' && req.method == 'GET') {
                  return http.Response(jsonEncode({'present': false}), 200);
                }
                if (req.url.path == '/api/cookies' && req.method == 'POST') {
                  postedCookies = req.body;
                  return http.Response(jsonEncode({'ok': true}), 200);
                }
                return http.Response('not found', 404);
              }),
            ),
          ),
        ],
        child: MaterialApp(
          theme: SongnestTheme.dark(),
          home: const Scaffold(
            body: DiagnosticsScreen(topInset: 16, bottomInset: 16),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('2026.08.19'), findsWidgets);
    expect(find.text('ok'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Save cookies'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.byType(TextField),
      '# Netscape HTTP Cookie File\n.youtube.com\tTRUE\t/\tTRUE\t0\tSID\tabc',
    );
    await tester.pump();
    await tester.tap(find.text('Save cookies'));
    await tester.pumpAndSettle();

    expect(postedCookies, contains('Netscape HTTP Cookie File'));
  });
}
