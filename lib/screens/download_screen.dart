import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/app_snackbar.dart';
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
        toolbarHeight: 46,
        title: Text(
          'Offline Vault (${songs.length})',
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
        ),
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
  // 0 = Downloading (Left), 1 = Downloaded (Right)
  int _subTab = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final lib = context.read<LibraryProvider>();
      if (lib.activeDownloads.isNotEmpty) {
        setState(() => _subTab = 0);
      }
      lib.refreshDownloadedIndex();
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
      showAppSnackBar(
        context,
        'Deleted "${song.name}" everywhere',
        icon: Icons.delete_sweep_rounded,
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

  Widget _buildAutoSyncCard(LibraryProvider library, ThemeProvider theme) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.preset.secondary.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0.04),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: library.autoSyncTrendingEnabled
              ? theme.preset.primary.withValues(alpha: 0.35)
              : Colors.white.withValues(alpha: 0.1),
        ),
      ),
      child: Row(
        children: [
          Icon(
            library.isSyncingTrendingOffline
                ? Icons.downloading_rounded
                : library.autoSyncTrendingEnabled
                ? Icons.offline_bolt_rounded
                : Icons.pause_circle_outline_rounded,
            size: 20,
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
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  library.autoSyncTrendingEnabled
                      ? 'Tap Stop anytime to pause'
                      : 'Paused — Resume picks up where stopped',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: Colors.white54,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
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

    return RefreshIndicator(
      onRefresh: library.refreshDownloadedIndex,
      child: Column(
        children: [
          // Ultra-compact Segmented Toggle: LEFT = Downloading, RIGHT = Downloaded
          Padding(
            padding: EdgeInsets.fromLTRB(
              isLandscape ? 10 : 16,
              4,
              isLandscape ? 10 : 16,
              6,
            ),
            child: Row(
              children: [
                Expanded(
                  child: _SegmentButton(
                    label: 'Downloading (${active.length})',
                    icon: Icons.downloading_rounded,
                    selected: _subTab == 0,
                    accent: theme.preset.primary,
                    onTap: () => setState(() => _subTab = 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SegmentButton(
                    label: 'Downloaded (${songs.length})',
                    icon: Icons.offline_pin_rounded,
                    selected: _subTab == 1,
                    accent: theme.preset.secondary,
                    onTap: () => setState(() => _subTab = 1),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _subTab == 0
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
                  ),
          ),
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
        padding: EdgeInsets.fromLTRB(
          isLandscape ? 10 : 16,
          4,
          isLandscape ? 10 : 16,
          isLandscape ? 80 : (theme.navCollapsed ? 92 : 140),
        ),
        children: [
          _buildAutoSyncCard(library, theme),
          SizedBox(height: isLandscape ? 24 : 80),
          Center(
            child: Column(
              children: [
                const Icon(
                  Icons.cloud_done_rounded,
                  size: 48,
                  color: Colors.white38,
                ),
                const SizedBox(height: 10),
                Text(
                  library.autoSyncTrendingEnabled
                      ? 'No active downloads right now'
                      : 'Auto-download is paused',
                  style: const TextStyle(color: Colors.white70, fontSize: 15),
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
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        isLandscape ? 10 : 16,
        4,
        isLandscape ? 10 : 16,
        isLandscape ? 82 : (theme.navCollapsed ? 92 : 168),
      ),
      itemCount: active.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (ctx, i) {
        if (i == 0) return _buildAutoSyncCard(library, theme);
        final item = active[i - 1];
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
        padding: EdgeInsets.fromLTRB(
          isLandscape ? 10 : 16,
          4,
          isLandscape ? 10 : 16,
          isLandscape ? 80 : (theme.navCollapsed ? 92 : 140),
        ),
        children: [
          _buildAutoSyncCard(library, theme),
          SizedBox(height: isLandscape ? 24 : 90),
          const Center(
            child: Column(
              children: [
                Icon(
                  Icons.download_for_offline_outlined,
                  size: 52,
                  color: Colors.white38,
                ),
                SizedBox(height: 10),
                Text(
                  'No songs downloaded yet',
                  style: TextStyle(color: Colors.white70, fontSize: 15.5),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        isLandscape ? 10 : 16,
        4,
        isLandscape ? 10 : 16,
        isLandscape ? 82 : (theme.navCollapsed ? 92 : 168),
      ),
      itemCount: songs.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 9),
      itemBuilder: (context, idx) {
        if (idx == 0) {
          return Column(
            children: [
              _buildAutoSyncCard(library, theme),
              Row(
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
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white70,
                        ),
                      );
                    },
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => _playOfflineQueue(songs, 0),
                    icon: const Icon(Icons.play_arrow_rounded, size: 17),
                    label: const Text(
                      'Play Offline',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          );
        }

        final index = idx - 1;
        final s = songs[index];
        final isCurrent =
            player.current?.id == s.id ||
            player.current?.localPath == s.localPath;
        final file = s.localPath != null ? File(s.localPath!) : null;
        final hasLyrics = s.lyrics != null && s.lyrics!.isNotEmpty;

        return Container(
          decoration: BoxDecoration(
            gradient: isCurrent
                ? LinearGradient(
                    colors: [
                      theme.preset.secondary.withValues(alpha: 0.34),
                      theme.preset.primary.withValues(alpha: 0.16),
                    ],
                  )
                : null,
            color: isCurrent ? null : Colors.white.withValues(alpha: 0.055),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: isCurrent
                  ? theme.preset.primary.withValues(alpha: 0.85)
                  : Colors.white.withValues(alpha: 0.09),
            ),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 2,
            ),
            onTap: () => _playOfflineQueue(songs, index),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SongArtwork(song: s, width: 50, height: 50),
            ),
            title: Text(
              s.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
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
                      fontSize: 11.5,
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
                              fontSize: 11,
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
                            color: theme.preset.primary.withValues(alpha: 0.2),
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
                    visualDensity: VisualDensity.compact,
                    tooltip: 'View Lyrics',
                    icon: Icon(
                      Icons.lyrics_rounded,
                      size: 19,
                      color: theme.preset.primary,
                    ),
                    onPressed: () => _showOfflineLyrics(s),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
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
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Share',
                    icon: const Icon(Icons.share_rounded, size: 19),
                    onPressed: () => _shareSong(s, btnCtx),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Delete',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.redAccent,
                    size: 19,
                  ),
                  onPressed: () => _deleteSong(s),
                ),
              ],
            ),
          ),
        );
      },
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
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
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
