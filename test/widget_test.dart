import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/model/song.dart';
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

  testWidgets('SongTile displays song title and artist', (tester) async {
    final song = Song(
      id: '1',
      name: 'Test Track',
      singers: 'Test Artist',
      duration: 185,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SongTile(song: song)),
      ),
    );

    expect(find.text('Test Track'), findsOneWidget);
    expect(find.text('Test Artist • 3:05'), findsOneWidget);
  });
}
