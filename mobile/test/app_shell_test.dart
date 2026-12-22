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
import 'package:songnest_mobile/main.dart';

void main() {
  testWidgets('AppShell boots, switches tabs, and opens SettingsSheet',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PrefsStore(await SharedPreferences.getInstance());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsStoreProvider.overrideWithValue(prefs),
          musicApiProvider.overrideWithValue(
            MusicApiClient(
              baseUrlProvider: () => 'http://127.0.0.1:8787',
              clientFactory: () => MockClient((_) async {
                return http.Response(
                  jsonEncode({
                    'backend': 'songnestpy',
                    'authed': false,
                    'yt_dlp': '2026.08.19',
                    'queue_depth': 0,
                    'cooldown_secs': 0,
                  }),
                  200,
                );
              }),
            ),
          ),
        ],
        child: const SongnestApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Home'), findsWidgets);

    await tester.tap(find.text('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Your Library'), findsOneWidget);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('SETTINGS'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(prefs.getThemeMode(), ThemeMode.dark);

    await tester.tap(find.byTooltip('Close settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('SETTINGS'), findsNothing);
  });
}
