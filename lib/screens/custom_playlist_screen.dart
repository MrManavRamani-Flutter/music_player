import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../model/custom_playlist.dart';
import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/search_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/song_artwork.dart';
import '../widgets/song_tile.dart';
import 'player_screen.dart';

class CustomPlaylistScreen extends StatelessWidget {
  final String playlistId;

  const CustomPlaylistScreen({required this.playlistId, super.key});

  String _formatRuntime(int totalSeconds) {
    final mins = totalSeconds ~/ 60;
    if (mins < 60) return '$mins min';
    final h = mins ~/ 60;
    final rem = mins % 60;
    return '${h}h ${rem}m';
  }

  Future<void> _renameDialog(
    BuildContext context,
    LibraryProvider lib,
    CustomPlaylist pl,
  ) async {
    final ctrl = TextEditingController(text: pl.name);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A102B),
        title: const Text('Rename Playlist'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(hintText: 'Playlist name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated != null && updated.trim().isNotEmpty) {
      await lib.renameCustomPlaylist(pl.id, updated);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    LibraryProvider lib,
    CustomPlaylist pl,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A102B),
        title: const Text('Delete Playlist?'),
        content: Text(
          'Delete "${pl.name}"? Songs remain safe in Offline Vault and Discover.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await lib.deleteCustomPlaylist(pl.id);
      if (context.mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _openAddSongsPicker(
    BuildContext context,
    CustomPlaylist pl,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF140C1F),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _AddSongsSheet(playlistId: pl.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final theme = context.watch<ThemeProvider>();

    final pl = library.customPlaylists.cast<CustomPlaylist?>().firstWhere(
      (p) => p?.id == playlistId,
      orElse: () => null,
    );

    if (pl == null) {
      return Scaffold(
        backgroundColor: theme.scaffoldBackground,
        appBar: AppBar(title: const Text('Playlist')),
        body: const Center(child: Text('Playlist not found')),
      );
    }

    return Scaffold(
      backgroundColor: theme.scaffoldBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          pl.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Add Songs',
            icon: const Icon(Icons.playlist_add_rounded),
            onPressed: () => _openAddSongsPicker(context, pl),
          ),
          IconButton(
            tooltip: 'Rename',
            icon: const Icon(Icons.edit_rounded, size: 20),
            onPressed: () => _renameDialog(context, library, pl),
          ),
          IconButton(
            tooltip: 'Delete Playlist',
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: Colors.redAccent,
            ),
            onPressed: () => _confirmDelete(context, library, pl),
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.8, -0.9),
            radius: 1.4,
            colors: theme.backgroundGradient,
          ),
        ),
        child: Column(
          children: [
            // Header Card
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      theme.preset.secondary.withValues(alpha: 0.28),
                      Colors.white.withValues(alpha: 0.05),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: theme.preset.primary.withValues(alpha: 0.32),
                  ),
                ),
                child: Row(
                  children: [
                    _PlaylistCollage(songs: pl.songs, accent: theme.preset.primary),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pl.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            pl.songs.isEmpty
                                ? 'No songs yet'
                                : '${pl.songs.length} tracks • ${_formatRuntime(pl.totalDurationSeconds)}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Colors.white70,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: theme.preset.primary,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  minimumSize: const Size(0, 34),
                                ),
                                onPressed: pl.songs.isEmpty
                                    ? () => _openAddSongsPicker(context, pl)
                                    : () {
                                        final nav = Navigator.of(context);
                                        unawaited(
                                          player.setQueue(
                                            List<Song>.from(pl.songs),
                                            startIndex: 0,
                                            play: true,
                                          ),
                                        );
                                        nav.push(
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                const PlayerScreen(),
                                          ),
                                        );
                                      },
                                icon: Icon(
                                  pl.songs.isEmpty
                                      ? Icons.add_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  pl.songs.isEmpty ? 'Add Songs' : 'Play All',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              if (pl.songs.length >= 2)
                                FilledButton.tonalIcon(
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 4,
                                    ),
                                    minimumSize: const Size(0, 34),
                                  ),
                                  onPressed: () {
                                    final nav = Navigator.of(context);
                                    unawaited(
                                      player.playMix(List<Song>.from(pl.songs)),
                                    );
                                    nav.push(
                                      MaterialPageRoute(
                                        builder: (_) => const PlayerScreen(),
                                      ),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.shuffle_rounded,
                                    size: 16,
                                  ),
                                  label: const Text(
                                    'Play Mix',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Track list
            Expanded(
              child: pl.songs.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.queue_music_rounded,
                            size: 56,
                            color: Colors.white30,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Your custom playlist is empty',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Colors.white70,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: () => _openAddSongsPicker(context, pl),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Add Songs to Playlist'),
                          ),
                        ],
                      ),
                    )
                  : ReorderableListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                      buildDefaultDragHandles: false,
                      itemCount: pl.songs.length,
                      onReorderItem: (oldIdx, newIdx) =>
                          library.reorderCustomPlaylistSong(
                            pl.id,
                            oldIdx,
                            newIdx,
                          ),
                      itemBuilder: (ctx, i) {
                        final s = pl.songs[i];
                        final isCurrent = player.current?.id == s.id;
                        return Container(
                          key: ValueKey('cpl_${pl.id}_${i}_${s.id}'),
                          margin: const EdgeInsets.only(bottom: 2),
                          child: Row(
                            children: [
                              ReorderableDragStartListener(
                                index: i,
                                child: const Padding(
                                  padding: EdgeInsets.only(right: 6),
                                  child: Icon(
                                    Icons.drag_indicator_rounded,
                                    color: Colors.white38,
                                    size: 20,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: SongTile(
                                  song: s,
                                  indexBadge: i + 1,
                                  isPlaying: isCurrent,
                                  isDownloaded: library.isDownloaded(s),
                                  isFavorite: library.isManualFavorite(s.id),
                                  playCount: library.playCountFor(s.id),
                                  onFavoriteToggle: () =>
                                      library.toggleManualFavorite(s),
                                  onTap: () {
                                    final nav = Navigator.of(context);
                                    unawaited(
                                      player.setQueue(
                                        List<Song>.from(pl.songs),
                                        startIndex: i,
                                        play: true,
                                      ),
                                    );
                                    nav.push(
                                      MaterialPageRoute(
                                        builder: (_) => const PlayerScreen(),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              IconButton(
                                tooltip: 'Remove from playlist',
                                icon: const Icon(
                                  Icons.remove_circle_outline_rounded,
                                  color: Colors.white54,
                                  size: 20,
                                ),
                                onPressed: () {
                                  library.removeSongFromCustomPlaylist(
                                    pl.id,
                                    i,
                                  );
                                  showAppSnackBar(
                                    context,
                                    'Removed "${s.name}" from ${pl.name}',
                                    icon: Icons.playlist_remove_rounded,
                                  );
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistCollage extends StatelessWidget {
  final List<Song> songs;
  final Color accent;

  const _PlaylistCollage({required this.songs, required this.accent});

  @override
  Widget build(BuildContext context) {
    if (songs.isEmpty) {
      return Container(
        width: 82,
        height: 82,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [accent, const Color(0xFF4A148C)],
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(
          Icons.library_music_rounded,
          color: Colors.white,
          size: 36,
        ),
      );
    }
    if (songs.length < 4) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SongArtwork(song: songs.first, width: 82, height: 82),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 82,
        height: 82,
        child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(child: SongArtwork(song: songs[0])),
                  Expanded(child: SongArtwork(song: songs[1])),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: SongArtwork(song: songs[2])),
                  Expanded(child: SongArtwork(song: songs[3])),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddSongsSheet extends StatefulWidget {
  final String playlistId;

  const _AddSongsSheet({required this.playlistId});

  @override
  State<_AddSongsSheet> createState() => _AddSongsSheetState();
}

class _AddSongsSheetState extends State<_AddSongsSheet> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final search = context.watch<SearchProvider>();
    final theme = context.watch<ThemeProvider>();

    // Combine Offline + Favorites + Current Feed deduplicated
    final Map<String, Song> pool = {};
    for (final s in [
      ...library.downloadedSongs,
      ...library.priorityFavorites,
      ...library.recentlyPlayed,
      ...search.songs,
    ]) {
      final key = s.id.isNotEmpty ? s.id : s.name;
      pool.putIfAbsent(key, () => s);
    }

    final q = _filter.trim().toLowerCase();
    final items = pool.values.where((s) {
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) ||
          (s.primaryArtists ?? '').toLowerCase().contains(q) ||
          (s.singers ?? '').toLowerCase().contains(q);
    }).toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, scrollCtrl) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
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
            const Text(
              'Add Songs to Playlist',
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              onChanged: (v) => setState(() => _filter = v),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Filter from Discover, Favorites & Offline...',
                hintStyle: const TextStyle(color: Colors.white54, fontSize: 13),
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.08),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final s = items[i];
                  final added = library.isSongInCustomPlaylist(
                    widget.playlistId,
                    s,
                  );
                  return ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SongArtwork(song: s, width: 44, height: 44),
                    ),
                    title: Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    subtitle: Text(
                      s.singers ?? s.primaryArtists ?? 'Friend Music',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    trailing: Icon(
                      added
                          ? Icons.check_circle_rounded
                          : Icons.add_circle_outline_rounded,
                      color: added ? theme.preset.primary : Colors.white60,
                    ),
                    onTap: () => library.toggleSongInCustomPlaylist(
                      widget.playlistId,
                      s,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

