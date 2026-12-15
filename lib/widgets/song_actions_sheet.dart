import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/permission_service.dart';
import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
import 'app_snackbar.dart';
import 'song_artwork.dart';
import 'synced_lyrics_sheet.dart';

Future<void> showSongActionsSheet(
  BuildContext context,
  Song song, {
  VoidCallback? onOpenPlayer,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF140C1F),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      final player = ctx.read<PlayerProvider>();
      final library = ctx.watch<LibraryProvider>();
      final theme = ctx.watch<ThemeProvider>();
      final isFav = library.isManualFavorite(song.id);
      final isDownloaded = library.isDownloaded(song);

      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SongArtwork(song: song, width: 48, height: 48),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          song.singers ?? song.primaryArtists ?? 'Friend Music',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white60,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(color: Colors.white12, height: 20),
              ListTile(
                dense: true,
                leading: Icon(Icons.playlist_play_rounded, color: theme.preset.primary),
                title: const Text('Play Next'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await player.enqueueNext(song);
                  if (context.mounted) {
                    showAppSnackBar(
                      context,
                      '"${song.name}" queued to Play Next',
                      icon: Icons.playlist_play_rounded,
                    );
                  }
                },
              ),
              ListTile(
                dense: true,
                leading: const Icon(Icons.add_to_queue_rounded, color: Colors.white70),
                title: const Text('Add to Queue'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  player.enqueue(song, playIfEmpty: true);
                  showAppSnackBar(
                    context,
                    'Added "${song.name}" to Queue',
                    icon: Icons.queue_music_rounded,
                  );
                },
              ),
              ListTile(
                dense: true,
                leading: Icon(Icons.lyrics_rounded, color: theme.preset.primary),
                title: const Text('Live Synced Lyrics (Hinglish / EN / HI)'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  showSyncedLyricsSheet(context, song);
                },
              ),
              ListTile(
                dense: true,
                leading: Icon(
                  isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  color: isFav ? Colors.pinkAccent : Colors.white70,
                ),
                title: Text(isFav ? 'Remove from Favorites' : 'Add to Favorites'),
                onTap: () {
                  library.toggleManualFavorite(song);
                  Navigator.of(ctx).pop();
                },
              ),
              if (!isDownloaded && song.bestAudio != null)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.download_rounded, color: Colors.greenAccent),
                  title: const Text('Download Offline'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await PermissionService.instance.ensureDownloadPermission();
                    final saved = await library.downloadSongWithProgress(song);
                    if (context.mounted) {
                      showAppSnackBar(
                        context,
                        saved != null
                            ? 'Downloaded "${song.name}" offline'
                            : 'Failed to download "${song.name}"',
                        icon: saved != null
                            ? Icons.offline_pin_rounded
                            : Icons.error_outline_rounded,
                      );
                    }
                  },
                ),
              if (onOpenPlayer != null)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.play_arrow_rounded, color: Colors.amberAccent),
                  title: const Text('Play & Open Player'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await player.playSong(song);
                    onOpenPlayer();
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

