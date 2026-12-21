import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songnest_mobile/core/api/accounts_api_client.dart';
import 'package:songnest_mobile/core/models/account_models.dart';
import 'package:songnest_mobile/core/models/music_models.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/core/storage/secure_token_store.dart';

void main() {
  late PrefsStore prefs;
  late MemoryTokenStore tokens;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = PrefsStore(await SharedPreferences.getInstance());
    tokens = MemoryTokenStore();
  });

  test('canonicalSyncKey and isLocalOnly identify device-local songs', () {
    const synced = Song(
      id: 'db-1',
      title: 'A',
      artist: 'B',
      album: 'C',
      duration: 100,
      coverUrl: '',
      streamUrl: '',
      deezerId: 42,
    );
    const local = Song(
      id: 'db-2',
      title: 'X',
      artist: 'Y',
      album: 'Z',
      duration: 100,
      coverUrl: '',
      streamUrl: '',
      deezerId: null,
    );
    expect(canonicalSyncKey(synced), 'dz:42');
    expect(isLocalOnly(synced), isFalse);
    expect(canonicalSyncKey(local), isNull);
    expect(isLocalOnly(local), isTrue);
    expect(toLikeChange(local, true), isNull);
    expect(toLikeChange(synced, true)?.trackId, 'dz:42');
  });

  test('PrefsStore outbox collapses duplicate track edits', () async {
    const c1 = LikeChange(
      trackId: 'dz:1',
      liked: true,
      updatedAt: '2026-01-01T00:00:00Z',
      title: 'T',
      artist: 'A',
      album: 'Al',
      cover: '',
    );
    const c2 = LikeChange(
      trackId: 'dz:1',
      liked: false,
      updatedAt: '2026-01-01T00:00:05Z',
      title: 'T',
      artist: 'A',
      album: 'Al',
      cover: '',
    );

    await prefs.enqueueChange('u1', c1);
    await prefs.enqueueChange('u1', c2);
    final box = prefs.loadOutbox('u1');
    expect(box, hasLength(1));
    expect(box.first.liked, isFalse);

    await prefs.dropPushed('u1', 1);
    expect(prefs.loadOutbox('u1'), isEmpty);
  });

  test('login stores tokens securely and ensureSession refreshes expired token',
      () async {
    var refreshCalls = 0;
    final api = AccountsApiClient(
      prefs: prefs,
      tokenStore: tokens,
      clientFactory: () => MockClient((req) async {
        if (req.url.path == '/auth/login') {
          return http.Response(
            jsonEncode({
              'user': {'id': 'u-1', 'email': 'user@example.com'},
              'access_token': 'acc-old',
              'refresh_token': 'ref-1',
              'expires_in': 10, // < 60s so ensureSession immediately refreshes
            }),
            200,
          );
        }
        if (req.url.path == '/auth/refresh') {
          refreshCalls++;
          return http.Response(
            jsonEncode({
              'user': {'id': 'u-1', 'email': 'user@example.com'},
              'access_token': 'acc-new',
              'refresh_token': 'ref-2',
              'expires_in': 900,
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      }),
    );

    final initial = await api.login('user@example.com', 'password123');
    expect(initial.accessToken, 'acc-old');

    // Concurrent ensureSession calls share one single-flight refresh.
    final results = await Future.wait([
      api.ensureSession(),
      api.ensureSession(),
    ]);
    expect(refreshCalls, 1);
    expect(results[0].accessToken, 'acc-new');
    expect(results[1].accessToken, 'acc-new');
  });

  test('dead refresh token clears stored session and throws loggedOut',
      () async {
    final api = AccountsApiClient(
      prefs: prefs,
      tokenStore: tokens,
      clientFactory: () => MockClient((req) async {
        if (req.url.path == '/auth/login') {
          return http.Response(
            jsonEncode({
              'user': {'id': 'u-1', 'email': 'user@example.com'},
              'access_token': 'acc-old',
              'refresh_token': 'ref-dead',
              'expires_in': 0,
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'error': 'expired'}), 401);
      }),
    );

    await api.login('user@example.com', 'password123');
    await expectLater(
      () => api.ensureSession(),
      throwsA(
        isA<AccountsException>()
            .having((e) => e.code, 'code', AccountsErrorCode.loggedOut),
      ),
    );
    expect(await api.loadSession(), isNull);
  });
}
