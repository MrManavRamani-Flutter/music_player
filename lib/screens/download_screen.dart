import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/song_artwork.dart';
import '../widgets/synced_lyrics_sheet.dart';
import 'player_screen.dart';

class DownloadScreen extends StatelessWidget {
  const DownloadScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final songs = context.watch<LibraryProvider>().downloadedSongs;
    return Scaffold(
      appBar: AppBar(
        title: Text('Offline Vault (${songs.length})'),
        centerTitle: true,
        actions: [
          if (songs.isNotEmpty)
            TextButton.icon(
              onPressed: () async {
                final nav = Navigator.of(context);
                await context.read<PlayerProvider>().setQueue(
                  List<Song>.from(songs),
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
      body: const DownloadsBody(),
    );
  }
}

class DownloadsBody extends StatefulWidget {
  const DownloadsBody({super.key});

  @override
  State<DownloadsBody> createState() => _DownloadsBodyState();
}

class _DownloadsBodyState extends State<DownloadsBody> {
  int _subTab = 0; // 0 = Downloaded, 1 = Downloading

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<LibraryProvider>().refreshDownloadedIndex();
      }
    });
  }

  String _readableSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(1)} MB';
  }

  Future<void> _playOfflineQueue(List<Song> catalog, int startIndex) async {
    final player = context.read<PlayerProvider>();
    final nav = Navigator.of(context);
    await player.setQueue(
      List<Song>.from(catalog),
      startIndex: startIndex,
      play: true,
    );
    if (!mounted) return;
    nav.push(MaterialPageRoute(builder: (_) => const PlayerScreen()));
  }

  Future<void> _deleteSong(Song song) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A102B),
        title: const Text('Delete Downloaded Song?'),
        content: Text(
          'This will permanently remove "${song.name}" from Offline Vault, Favorites, and active Queue.',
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
    if (confirmed != true || !mounted) return;

    final deleted = await context.read<LibraryProvider>().deleteDownloadedSong(
      song,
    );
    if (!mounted) return;
    if (deleted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted "${song.name}" everywhere')),
      );
    }
  }

  Future<void> _shareSong(Song song, BuildContext btnContext) async {
    final path = song.localPath;
    if (path == null || path.isEmpty) return;

    final box = btnContext.findRenderObject() as RenderBox?;
    final origin = box != null
        ? box.localToGlobal(Offset.zero) & box.size
        : null;

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        text: 'Listen to ${song.name}!',
        sharePositionOrigin: origin,
      ),
    );
  }

  void _showOfflineLyrics(Song song) {
    showSyncedLyricsSheet(context, song);
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final theme = context.watch<ThemeProvider>();
    final songs = library.downloadedSongs;
    final active = library.activeDownloads;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    final autoSyncCard = Container(
      margin: isLandscape
          ? const EdgeInsets.fromLTRB(12, 4, 8, 8)
          : const EdgeInsets.fromLTRB(16, 6, 16, 8),
      padding: EdgeInsets.symmetric(
        horizontal: isLandscape ? 12 : 14,
        vertical: isLandscape ? 8 : 10,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          Icon(
            library.isSyncingTrendingOffline
                ? Icons.downloading_rounded
                : library.autoSyncTrendingEnabled
                ? Icons.offline_bolt_rounded
                : Icons.pause_circle_outline_rounded,
            color: library.autoSyncTrendingEnabled
                ? theme.preset.primary
                : Colors.white54,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  library.isSyncingTrendingOffline
                      ? 'Auto-Downloading (${library.trendingSyncPercent}%)'
                      : library.autoSyncTrendingEnabled
                      ? 'Auto-Download: ON'
                      : 'Auto-Download: Stopped',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  library.autoSyncTrendingEnabled
                      ? 'Tap Stop anytime to pause'
                      : 'Paused — tap Resume anytime',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Colors.white54,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 32),
            ),
            onPressed: () => library.togglePauseResumeTrendingSync(),
            icon: Icon(
              library.autoSyncTrendingEnabled
                  ? Icons.stop_rounded
                  : Icons.play_arrow_rounded,
              size: 16,
            ),
            label: Text(
              library.autoSyncTrendingEnabled ? 'Stop' : 'Resume',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );

    final segmentControls = isLandscape
        ? Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
            child: Column(
              children: [
                _SegmentButton(
                  label: 'Downloaded (${songs.length})',
                  icon: Icons.offline_pin_rounded,
                  selected: _subTab == 0,
                  accent: theme.preset.secondary,
                  onTap: () => setState(() => _subTab = 0),
                ),
                const SizedBox(height: 8),
                _SegmentButton(
                  label: 'Downloading (${active.length})',
                  icon: Icons.downloading_rounded,
                  selected: _subTab == 1,
                  accent: theme.preset.primary,
                  onTap: () => setState(() => _subTab = 1),
                ),
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: _SegmentButton(
                    label: 'Downloaded (${songs.length})',
                    icon: Icons.offline_pin_rounded,
                    selected: _subTab == 0,
                    accent: theme.preset.secondary,
                    onTap: () => setState(() => _subTab = 0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SegmentButton(
                    label: 'Downloading (${active.length})',
                    icon: Icons.downloading_rounded,
                    selected: _subTab == 1,
                    accent: theme.preset.primary,
                    onTap: () => setState(() => _subTab = 1),
                  ),
                ),
              ],
            ),
          );

    final activeListPane = _subTab == 1
        ? _buildDownloadingList(
            active,
            library,
            theme,
            isLandscape: isLandscape,
          )
        : _buildDownloadedList(
            songs,
            player,
            library,
            theme,
            isLandscape: isLandscape,
          );

    if (isLandscape) {
      return RefreshIndicator(
        onRefresh: library.refreshDownloadedIndex,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 268,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 84),
                children: [
                  autoSyncCard,
                  segmentControls,
                ],
              ),
            ),
            VerticalDivider(
              width: 1,
              color: Colors.white.withValues(alpha: 0.08),
            ),
            Expanded(child: activeListPane),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: library.refreshDownloadedIndex,
      child: Column(
        children: [
          autoSyncCard,
          segmentControls,
          const SizedBox(height: 8),
          Expanded(child: activeListPane),
        ],
      ),
    );
  }

  Widget _buildDownloadingList(
    List<ActiveDownloadItem> active,
    LibraryProvider library,
    ThemeProvider theme, {
    bool isLandscape = false,
  }) {
    if (active.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: isLandscape ? 36 : 110),
          Center(
            child: Column(
              children: [
                const Icon(
                  Icons.cloud_done_rounded,
                  size: 54,
                  color: Colors.white38,
                ),
                const SizedBox(height: 12),
                Text(
                  library.autoSyncTrendingEnabled
                      ? 'No active downloads right now'
                      : 'Auto-download is paused',
                  style: const TextStyle(color: Colors.white70, fontSize: 15.5),
                ),
                if (!library.autoSyncTrendingEnabled) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => library.setAutoSyncTrendingEnabled(true),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Resume Auto-Download'),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        isLandscape ? 10 : 16,
        4,
        16,
        isLandscape ? 88 : 168,
      ),
      itemCount: active.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (ctx, i) {
        final item = active[i];
        final s = item.song;
        final pct = item.progress != null
            ? (item.progress! * 100).round()
            : null;

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: item.isQueued
                  ? Colors.white12
                  : theme.preset.primary.withValues(alpha: 0.55),
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SongArtwork(song: s, width: 48, height: 48),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          item.isQueued
                              ? 'Queued (waiting)'
                              : (pct != null
                                    ? 'Downloading • $pct%'
                                    : 'Downloading...'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: item.isQueued
                                ? Colors.white54
                                : Colors.amberAccent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (item.isAutoSync)
                          const Text(
                            'Auto',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: Colors.white54,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: item.isQueued ? 0.0 : item.progress,
                        minHeight: 4,
                        color: theme.preset.primary,
                        backgroundColor: Colors.white12,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Cancel download',
                icon: const Icon(Icons.close_rounded, color: Colors.white60),
                onPressed: () => library.cancelSingleDownload(s.id),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDownloadedList(
    List<Song> songs,
    PlayerProvider player,
    LibraryProvider library,
    ThemeProvider theme, {
    bool isLandscape = false,
  }) {
    if (songs.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: isLandscape ? 36 : 120),
          const Center(
            child: Column(
              children: [
                Icon(
                  Icons.download_for_offline_outlined,
                  size: 56,
                  color: Colors.white38,
                ),
                SizedBox(height: 12),
                Text(
                  'No songs downloaded yet',
                  style: TextStyle(color: Colors.white70, fontSize: 16),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              FutureBuilder<int>(
                future: library.getTotalOfflineBytes(),
                builder: (_, snap) {
                  final sizeStr = snap.hasData
                      ? ' • ${_readableSize(snap.data!)}'
                      : '';
                  return Text(
                    '${songs.length} Offline Tracks$sizeStr',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white70,
                    ),
                  );
                },
              ),
              FilledButton.tonalIcon(
                onPressed: () => _playOfflineQueue(songs, 0),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Play Offline'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.fromLTRB(
              isLandscape ? 10 : 16,
              4,
              16,
              isLandscape ? 88 : 168,
            ),
            itemCount: songs.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final s = songs[index];
              final isCurrent =
                  player.current?.id == s.id ||
                  player.current?.localPath == s.localPath;
              final file = s.localPath != null ? File(s.localPath!) : null;
              final hasLyrics = s.lyrics != null && s.lyrics!.isNotEmpty;

              return Container(
                decoration: BoxDecoration(
                  color: isCurrent
                      ? theme.preset.secondary.withValues(alpha: 0.22)
                      : Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isCurrent
                        ? theme.preset.primary.withValues(alpha: 0.75)
                        : Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  onTap: () => _playOfflineQueue(songs, index),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SongArtwork(song: s, width: 52, height: 52),
                  ),
                  title: Text(
                    s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isCurrent ? Colors.amberAccent : Colors.white,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ((s.singers ?? s.primaryArtists) != null &&
                          (s.singers ?? s.primaryArtists)!.isNotEmpty)
                        Text(
                          s.singers ?? s.primaryArtists!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      Row(
                        children: [
                          if (file != null)
                            FutureBuilder<int>(
                              future: file.length(),
                              builder: (_, snap) {
                                if (!snap.hasData) return const SizedBox();
                                return Text(
                                  _readableSize(snap.data!),
                                  style: const TextStyle(
                                    color: Colors.white54,
                                    fontSize: 11.5,
                                  ),
                                );
                              },
                            ),
                          if (hasLyrics) ...[
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () => _showOfflineLyrics(s),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.preset.primary.withValues(
                                    alpha: 0.2,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Lyrics',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: theme.preset.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                  trailing: Wrap(
                    spacing: 0,
                    children: [
                      if (hasLyrics)
                        IconButton(
                          tooltip: 'View Lyrics',
                          icon: Icon(
                            Icons.lyrics_rounded,
                            size: 20,
                            color: theme.preset.primary,
                          ),
                          onPressed: () => _showOfflineLyrics(s),
                        ),
                      IconButton(
                        tooltip: 'Play',
                        icon: Icon(
                          isCurrent
                              ? Icons.equalizer_rounded
                              : Icons.play_arrow_rounded,
                          color: isCurrent ? Colors.amberAccent : Colors.white,
                        ),
                        onPressed: () => _playOfflineQueue(songs, index),
                      ),
                      Builder(
                        builder: (btnCtx) => IconButton(
                          tooltip: 'Share',
                          icon: const Icon(Icons.share_rounded, size: 20),
                          onPressed: () => _shareSong(s, btnCtx),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Delete',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: Colors.redAccent,
                          size: 20,
                        ),
                        onPressed: () => _deleteSong(s),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SegmentButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.25)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : Colors.white12,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? Colors.white : Colors.white60,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: selected ? Colors.white : Colors.white60,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
