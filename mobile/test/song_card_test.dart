import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songnest_mobile/core/models/music_models.dart';
import 'package:songnest_mobile/core/theme/songnest_theme.dart';
import 'package:songnest_mobile/shared/widgets/song_card.dart';

void main() {
  const sampleSong = Song(
    id: 'dz-42',
    title: 'Stargazing',
    artist: 'Myles Smith',
    album: 'Single',
    duration: 172,
    coverUrl: '',
    streamUrl: '',
    deezerId: 42,
  );

  testWidgets('SongCard renders metadata, badges, and opens context menu',
      (tester) async {
    var played = false;
    var likedToggled = false;
    var queued = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: SongnestTheme.dark(),
        home: Scaffold(
          body: SongCard(
            song: sampleSong,
            downloadableDz: 42,
            liked: true,
            dl: DlState.idle,
            dlProgress: 0,
            downloaded: true,
            swipeLeft: SwipeLeftKind.like,
            onToggleLike: () => likedToggled = true,
            onDownload: () {},
            onSwipeLeft: () {},
            onAddToQueue: () => queued = true,
            onPlay: () => played = true,
            localOnly: true,
          ),
        ),
      ),
    );

    expect(find.text('Stargazing'), findsOneWidget);
    expect(find.text('Myles Smith · Single · local only'), findsOneWidget);
    expect(find.text('2:52'), findsOneWidget);

    await tester.tap(find.text('Stargazing'));
    expect(played, isTrue);

    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    expect(find.text('Unlike'), findsOneWidget);
    expect(find.text('Downloaded'), findsOneWidget);

    await tester.tap(find.text('Add to queue'));
    await tester.pumpAndSettle();
    expect(queued, isTrue);

    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unlike'));
    await tester.pumpAndSettle();
    expect(likedToggled, isTrue);
  });
}
