import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/permission_service.dart';
import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../widgets/song_tile.dart';
import 'player_screen.dart';

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final favs = library.priorityFavorites;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Favorites & Most Played'),
        centerTitle: true,
        actions: [
          if (favs.isNotEmpty)
            TextButton.icon(
              onPressed: () async {
                final nav = Navigator.of(context);
                await context.read<PlayerProvider>().setQueue(
                  List<Song>.from(favs),
                  startIndex: 0,
                  play: true,
                );
                if (context.mounted) {
                  nav.push(
                    MaterialPageRoute(builder: (_) => const PlayerScreen()),
                  );
                }
              },
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Play All'),
            ),
        ],
      ),
      body: favs.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.favorite_border_rounded,
                      size: 56,
                      color: Colors.white38,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'No favorites yet',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Songs you tap ❤️ on or listen to 2+ times appear here in priority order. Songs played 3+ times auto-download for offline listening!',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white60),
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: favs.length,
              itemBuilder: (ctx, i) {
                final s = favs[i];
                final isCurrent = player.current?.id == s.id;
                final count = library.playCountFor(s.id);
                final downloaded = library.isDownloaded(s);
                final isDownloading = library.isDownloading(s.id);
                final downloadProgress = library.downloadProgressFor(s.id);

                return SongTile(
                  song: s,
                  isPlaying: isCurrent,
                  playCount: count,
                  isDownloaded: downloaded,
                  isDownloading: isDownloading,
                  downloadProgress: downloadProgress,
                  isFavorite: library.isManualFavorite(s.id),
                  onFavoriteToggle: () => library.toggleManualFavorite(s),
                  onDownload: downloaded || s.bestAudio == null
                      ? null
                      : () async {
                          await PermissionService.instance
                              .ensureDownloadPermission();
                          final saved = await library.downloadSongWithProgress(
                            s,
                          );
                          if (context.mounted && saved != null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Downloaded "${s.name}" offline'),
                              ),
                            );
                          }
                        },
                  onTap: () async {
                    final nav = Navigator.of(context);
                    await context.read<PlayerProvider>().setQueue(
                      List<Song>.from(favs),
                      startIndex: i,
                      play: true,
                    );
                    if (context.mounted) {
                      nav.push(
                        MaterialPageRoute(builder: (_) => const PlayerScreen()),
                      );
                    }
                  },
                );
              },
            ),
    );
  }
}

