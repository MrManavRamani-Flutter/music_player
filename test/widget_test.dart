import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/download_service.dart';
import 'package:music_player/core/lyrics_service.dart';
import 'package:music_player/model/song.dart';
import 'package:music_player/providers/library_provider.dart';
import 'package:music_player/providers/theme_provider.dart';
import 'package:music_player/repositories/music_repository.dart';
import 'package:music_player/widgets/playlists_hub_view.dart';
import 'package:music_player/widgets/song_tile.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Song.fromJson parses metadata and deduplicated audio candidates', () {
    final song = Song.fromJson({
      'id': '123',
      'name': 'Kesariya',
      'duration': 268,
      'language': 'hindi',
      'year': '2022',
      'album': {'id': 'a1', 'name': 'Brahmastra'},
      'artists': {
        'primary': [
          {'id': 'ar1', 'name': 'Arijit Singh', 'role': 'singer'},
        ],
        'all': [
          {'id': 'ar1', 'name': 'Arijit Singh', 'role': 'singer'},
        ],
      },
      'image': [
        {'quality': '150x150', 'url': 'https://example.com/150.jpg'},
        {'quality': '500x500', 'url': 'https://example.com/500.jpg'},
      ],
      'downloadUrl': [
        {'quality': '96kbps', 'url': 'https://example.com/96.mp3'},
        {'quality': '160kbps', 'url': 'https://example.com/160.mp3'},
        {'quality': '320kbps', 'url': 'https://example.com/320.mp3'},
      ],
    });

    expect(song.id, '123');
    expect(song.name, 'Kesariya');
    expect(song.albumName, 'Brahmastra');
    expect(song.bestImage, 'https://example.com/500.jpg');
    expect(song.bestAudio, 'https://example.com/320.mp3');
    expect(song.audioCandidatesFor(preferredQuality: '160'), [
      'https://example.com/160.mp3',
      'https://example.com/320.mp3',
      'https://example.com/96.mp3',
    ]);
    expect(song.isLocal, isFalse);
  });

  test(
    'LyricsService parses LRC timestamps & generates auto timings for plain original lyrics',
    () {
      const rawLrc =
          '[00:12.50] Tere jaisi hoor na koi\n[00:16.00] Tum mile gul khile';
      final lines = LyricsService.instance.parseLines(rawLrc);
      expect(lines.length, 2);
      expect(
        lines.first.timestamp,
        const Duration(seconds: 12, milliseconds: 500),
      );
      expect(lines.first.text, 'Tere jaisi hoor na koi');
      expect(lines.first.isEstimated, isFalse);

      const plainLyrics = 'Line one\nLine two\nLine three';
      final estimated = LyricsService.instance.parseLines(
        plainLyrics,
        totalDurationSeconds: 180,
      );
      expect(estimated.length, 3);
      expect(estimated.first.isEstimated, isTrue);
      expect(estimated.first.timestamp, isNotNull);
      expect(LyricsService.instance.toPlainText(estimated), plainLyrics);
    },
  );

  test('CachedFeedResult respects freshness TTL', () {
    final song = Song(id: 's1', name: 'Sample');
    final fresh = CachedFeedResult(
      songs: [song],
      cachedAt: DateTime.now().subtract(const Duration(minutes: 3)),
    );
    final stale = CachedFeedResult(
      songs: [song],
      cachedAt: DateTime.now().subtract(const Duration(minutes: 15)),
    );
    const empty = CachedFeedResult(songs: []);

    expect(fresh.isFresh(), isTrue);
    expect(stale.isFresh(), isFalse);
    expect(empty.isFresh(), isFalse);
  });

  test('DownloadService.sanitizeFileName removes illegal filename chars', () {
    expect(
      DownloadService.sanitizeFileName('Kesariya: Love/Theme?*  "2022"'),
      'Kesariya_ Love_Theme__ _2022_',
    );
    expect(
      DownloadService.sanitizeFileName('   ').startsWith('track_'),
      isTrue,
    );
  });

  test('ThemeProvider loads defaults & persists theme presets', () async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeProvider();
    await theme.init();

    expect(theme.preset, AppThemePreset.obsidianNeon);
    expect(theme.earCareEnabled, isTrue);
    expect(theme.smoothFadeIn, isTrue);
    expect(theme.earSafeMaxVolume, 0.70);

    await theme.setPreset(AppThemePreset.cyberOcean);
    await theme.setAmoledBlack(true);
    await theme.setEarSafeMaxVolume(0.20); // clamped >= 0.45

    expect(theme.preset, AppThemePreset.cyberOcean);
    expect(theme.amoledBlack, isTrue);
    expect(theme.earSafeMaxVolume, 0.45);
  });

  test('LibraryProvider ranks priority favorites by play count & recents', () async {
    SharedPreferences.setMockInitialValues({});
    final lib = LibraryProvider();

    final songA = Song(id: 'a', name: 'Song Alpha');
    final songB = Song(id: 'b', name: 'Song Beta');
    final songC = Song(id: 'c', name: 'Song Gamma');

    await lib.recordPlay(songA); // 1 play (not yet auto-favorite)
    await lib.recordPlay(songB);
    await lib.recordPlay(songB); // 2 plays -> enters priorityFavorites
    await lib.toggleManualFavorite(songC); // manual ❤️ -> enters even with 0 plays
    await lib.recordPlay(songA);
    await lib.recordPlay(songA); // songA now 3 plays -> highest rank

    final favIds = lib.priorityFavorites.map((s) => s.id).toList();
    expect(favIds, ['a', 'b', 'c']);
    expect(lib.recentlyPlayed.first.id, 'a');
    expect(lib.totalPlaysCount, 5);
  });

  testWidgets('SongTile displays metadata without overflow at large text scale', (
    tester,
  ) async {
    final song = Song(
      id: '1',
      name: 'Test Track With A Very Long Song Title',
      singers: 'Test Artist',
      duration: 185,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Scaffold(body: SongTile(song: song)),
        ),
      ),
    );

    expect(find.text('Test Track With A Very Long Song Title'), findsOneWidget);
    expect(find.text('Test Artist • 3:05'), findsOneWidget);
  });

  testWidgets('PlaylistsHubView filters playlist categories live', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    String? selectedQuery;

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeProvider(),
        child: MaterialApp(
          home: Scaffold(
            body: PlaylistsHubView(
              activeQuery: 'trending',
              onSelectPlaylist: (q) => selectedQuery = q,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Top Charts & Curated Playlists'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Arijit');
    await tester.pump();

    expect(find.text('Arijit Singh'), findsOneWidget);
    await tester.tap(find.text('Arijit Singh'));
    expect(selectedQuery, 'Arijit Singh');
  });
}
