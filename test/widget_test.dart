import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/core/lyrics_service.dart';
import 'package:music_player/model/song.dart';
import 'package:music_player/repositories/music_repository.dart';
import 'package:music_player/widgets/song_tile.dart';

void main() {
  test('Song.fromJson parses metadata and best quality helpers', () {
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
        {'quality': '160kbps', 'url': 'https://example.com/160.mp3'},
        {'quality': '320kbps', 'url': 'https://example.com/320.mp3'},
      ],
    });

    expect(song.id, '123');
    expect(song.name, 'Kesariya');
    expect(song.albumName, 'Brahmastra');
    expect(song.bestImage, 'https://example.com/500.jpg');
    expect(song.bestAudio, 'https://example.com/320.mp3');
    expect(song.isLocal, isFalse);
  });

  test('LyricsService parses LRC timestamps & generates auto timings for plain original lyrics', () {
    const rawLrc = '[00:12.50] Tere jaisi hoor na koi\n[00:16.00] Tum mile gul khile';
    final lines = LyricsService.instance.parseLines(rawLrc);
    expect(lines.length, 2);
    expect(lines.first.timestamp, const Duration(seconds: 12, milliseconds: 500));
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
}
