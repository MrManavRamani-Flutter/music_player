import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:marquee/marquee.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/audio_route_service.dart';
import '../core/permission_service.dart';
import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/search_provider.dart';
import '../widgets/audio_output_sheet.dart';
import '../widgets/category_chips.dart';
import '../widgets/song_artwork.dart';
import '../widgets/song_tile.dart';
import 'download_screen.dart';
import 'favorites_screen.dart';
import 'player_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _listScrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<SearchProvider>().syncFromApiInBackground());
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        if (mounted) {
          unawaited(PermissionService.instance.requestPostStartupPermissions());
        }
      });
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _listScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _downloadSong(Song s) async {
    final audioUrl = s.bestAudio;
    if (audioUrl == null || audioUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No downloadable audio URL found.')),
      );
      return;
    }

    await PermissionService.instance.ensureDownloadPermission();
    if (!mounted) return;
    final library = context.read<LibraryProvider>();
    final saved = await library.downloadSongWithProgress(s);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved != null
              ? 'Downloaded "${s.name}" offline'
              : 'Failed to download "${s.name}"',
        ),
        action: saved != null
            ? SnackBarAction(
                label: 'View',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const DownloadScreen()),
                  );
                },
              )
            : null,
      ),
    );
  }

  String _formatBytesKb(int bytes) =>
      '${(bytes / 1024).toStringAsFixed(1)} KB';

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchProvider>();
    final player = context.watch<PlayerProvider>();
    final library = context.watch<LibraryProvider>();

    if (library.lastAutoDownloadedMessage != null) {
      final msg = library.lastAutoDownloadedMessage!;
      library.clearAutoDownloadMessage();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
        );
      });
    }

    final favs = library.priorityFavorites;

    return Scaffold(
      floatingActionButton: player.current == null
          ? FloatingActionButton.extended(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const DownloadScreen()),
                );
              },
              icon: const Icon(Icons.download_done_rounded),
              label: const Text('Downloads'),
            )
          : null,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF3E1263), Color(0xFF160424)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Top header + Favorites & Downloads shortcuts
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    const Icon(
                      Icons.graphic_eq_rounded,
                      color: Colors.purpleAccent,
                      size: 28,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Friend Music',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    ValueListenableBuilder<AudioRouteInfo>(
                      valueListenable: AudioRouteService.instance.routeNotifier,
                      builder: (_, route, _) => IconButton(
                        tooltip: 'Audio Output (${route.currentDevice})',
                        icon: Icon(
                          route.isBluetoothConnected
                              ? Icons.bluetooth_audio_rounded
                              : route.isHeadphonesConnected
                              ? Icons.headphones_rounded
                              : Icons.volume_up_rounded,
                          color: route.isBluetoothConnected
                              ? Colors.lightBlueAccent
                              : Colors.white,
                        ),
                        onPressed: () => showAudioOutputSheet(context),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Favorites & Most Played',
                      icon: Badge(
                        isLabelVisible: favs.isNotEmpty,
                        label: Text('${favs.length}'),
                        child: const Icon(
                          Icons.favorite_rounded,
                          color: Colors.pinkAccent,
                        ),
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const FavoritesScreen(),
                          ),
                        );
                      },
                    ),
                    IconButton(
                      tooltip: 'Downloaded Songs',
                      icon: const Icon(Icons.library_music_rounded),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const DownloadScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),

              // Search Bar
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Row(
                  children: [
                    Expanded(child: _buildSearch(search)),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Refresh',
                      icon: const Icon(Icons.refresh_rounded),
                      onPressed: () => search.refresh(),
                    ),
                  ],
                ),
              ),

              // Category Chips
              CategoryChips(
                selectedCategory: search.query,
                onSelect: (cat) {
                  _searchCtrl.text = cat;
                  if (_listScrollCtrl.hasClients) {
                    _listScrollCtrl.jumpTo(0);
                  }
                  search.searchNow(cat);
                },
              ),

              // Real API background refresh / chunked retrieval progress bar
              if (search.isBackgroundRefreshing || search.isRetrievingChunks)
                _buildApiProgressBanner(search),

              // Default 25 Trending Offline Sync real progress bar
              if (library.isSyncingTrendingOffline)
                _buildTrendingOfflineSyncBanner(library),

              // Quick Priority Favorites Strip
              if (favs.isNotEmpty) _buildQuickFavoritesStrip(favs, library),

              const SizedBox(height: 6),

              // Song List
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => search.refresh(),
                  child: Builder(
                    builder: (_) {
                      if (search.loading && search.songs.isEmpty) {
                        return _buildInitialApiProgress(search);
                      }
                      if (search.error != null && search.songs.isEmpty) {
                        return ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            const SizedBox(height: 110),
                            Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.wifi_off_rounded,
                                    size: 48,
                                    color: Colors.white54,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    search.error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      FilledButton.icon(
                                        onPressed: () => search.refresh(),
                                        icon: const Icon(Icons.refresh),
                                        label: const Text('Retry'),
                                      ),
                                      if (library.downloadedSongs.isNotEmpty)
                                        OutlinedButton.icon(
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    const DownloadScreen(),
                                              ),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.offline_pin_rounded,
                                          ),
                                          label: Text(
                                            'Offline Songs (${library.downloadedSongs.length})',
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      }
                      if (search.songs.isEmpty) {
                        return ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: const [
                            SizedBox(height: 140),
                            Center(
                              child: Text(
                                'Search for songs, artists, or pick a category',
                                style: TextStyle(color: Colors.white70),
                              ),
                            ),
                          ],
                        );
                      }

                      return NotificationListener<ScrollNotification>(
                        onNotification: (notification) {
                          if (notification.metrics.pixels >=
                              notification.metrics.maxScrollExtent - 240) {
                            search.loadMore();
                          }
                          return false;
                        },
                        child: ListView.builder(
                          controller: _listScrollCtrl,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          itemCount:
                              search.songs.length +
                              ((search.loadingMore || search.hasMore) ? 1 : 0),
                          itemBuilder: (ctx, i) {
                            if (i >= search.songs.length) {
                              if (search.loadingMore) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  child: Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CircularProgressIndicator(
                                          value: search.receiveFraction,
                                        ),
                                        if (search.receivePercentage != null) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            'Loading more... ${search.receivePercentage}%',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Colors.white60,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              }
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Center(
                                  child: OutlinedButton.icon(
                                    onPressed: search.loadMore,
                                    icon: const Icon(Icons.expand_more_rounded),
                                    label: const Text('Load more songs'),
                                  ),
                                ),
                              );
                            }

                            final s = search.songs[i];
                            final isCurrent = player.current?.id == s.id;
                            final isDownloading = library.isDownloading(s.id);
                            final downloadProgress = library
                                .downloadProgressFor(s.id);

                            return SongTile(
                              song: s,
                              isPlaying: isCurrent,
                              isDownloading: isDownloading,
                              downloadProgress: downloadProgress,
                              isDownloaded: library.isDownloaded(s),
                              isFavorite: library.isManualFavorite(s.id),
                              playCount: library.playCountFor(s.id),
                              onFavoriteToggle: () =>
                                  library.toggleManualFavorite(s),
                              onTap: () async {
                                final playerProv = context
                                    .read<PlayerProvider>();
                                final nav = Navigator.of(context);
                                await playerProv.setQueue(
                                  List<Song>.from(search.songs),
                                  startIndex: i,
                                  play: true,
                                );
                                if (!mounted) return;
                                nav.push(
                                  MaterialPageRoute(
                                    builder: (_) => const PlayerScreen(),
                                  ),
                                );
                              },
                              onDownload: () => _downloadSong(s),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ),

              if (player.current != null) _buildMiniPlayer(player),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInitialApiProgress(SearchProvider search) {
    final pct = search.receivePercentage;
    final bytesText = search.receivedBytes > 0
        ? (search.totalBytes > 0
              ? '${_formatBytesKb(search.receivedBytes)} / ${_formatBytesKb(search.totalBytes)}'
              : '${_formatBytesKb(search.receivedBytes)} received')
        : 'Connecting to server...';

    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 32),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 56,
              height: 56,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    value: search.receiveFraction,
                    strokeWidth: 3.5,
                    color: Colors.purpleAccent,
                    backgroundColor: Colors.white12,
                  ),
                  if (pct != null)
                    Text(
                      '$pct%',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              pct != null ? 'Fetching songs... $pct%' : 'Fetching songs...',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              bytesText,
              style: const TextStyle(fontSize: 12.5, color: Colors.white60),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildApiProgressBanner(SearchProvider search) {
    final pct = search.receivePercentage;
    final label = search.isRetrievingChunks
        ? (pct != null
              ? 'Loading tracks (${search.songs.length}/${SearchProvider.targetInitialCount}) • $pct%'
              : 'Loaded ${search.songs.length} tracks • fetching more...')
        : (pct != null
              ? 'Updating library • $pct%'
              : (search.receivedBytes > 0
                    ? 'Updating library • ${_formatBytesKb(search.receivedBytes)}'
                    : 'Refreshing library...'));

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: search.receiveFraction,
              minHeight: 3,
              color: Colors.purpleAccent,
              backgroundColor: Colors.white12,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.white60),
          ),
        ],
      ),
    );
  }

  Widget _buildTrendingOfflineSyncBanner(LibraryProvider library) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.deepPurpleAccent.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.purpleAccent.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.offline_bolt_rounded,
            size: 18,
            color: Colors.amberAccent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Saving top trending offline: ${library.trendingCompletedCount}/${library.trendingTotalCount} (${library.trendingSyncPercent}%)',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: library.trendingSyncProgress,
                    minHeight: 4,
                    color: Colors.amberAccent,
                    backgroundColor: Colors.white12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: 'Stop offline sync',
            icon: const Icon(Icons.close, size: 16, color: Colors.white70),
            onPressed: library.cancelTrendingSync,
          ),
        ],
      ),
    );
  }

  Widget _buildQuickFavoritesStrip(
    List<Song> favs,
    LibraryProvider library,
  ) {
    final top = favs.take(10).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Your Top Favorites',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const FavoritesScreen()),
                ),
                child: const Text(
                  'See all',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Colors.purpleAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 62,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: top.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (ctx, i) {
              final s = top[i];
              final count = library.playCountFor(s.id);
              return GestureDetector(
                onTap: () async {
                  final nav = Navigator.of(context);
                  await context.read<PlayerProvider>().setQueue(
                    List<Song>.from(favs),
                    startIndex: i,
                    play: true,
                  );
                  if (!mounted) return;
                  nav.push(
                    MaterialPageRoute(builder: (_) => const PlayerScreen()),
                  );
                },
                child: Container(
                  width: 185,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SongArtwork(
                          song: s,
                          width: 46,
                          height: 46,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              count > 0 ? 'Played ${count}x' : 'Favorite',
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.amberAccent,
                              ),
                            ),
                          ],
                        ),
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

  Widget _buildSearch(SearchProvider provider) {
    return TextField(
      controller: _searchCtrl,
      onChanged: provider.setQuery,
      textInputAction: TextInputAction.search,
      onSubmitted: provider.searchNow,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: 'Search songs, artists...',
        hintStyle: const TextStyle(color: Colors.white54),
        prefixIcon: const Icon(Icons.search_rounded, color: Colors.white70),
        suffixIcon: _searchCtrl.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white70),
                onPressed: () {
                  _searchCtrl.clear();
                  provider.clearSearch();
                },
              )
            : null,
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.08),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  String buildSongDescription(Song s) {
    final parts = <String>[];
    if (s.name.isNotEmpty) parts.add(s.name);
    if (s.albumName != null && s.albumName!.isNotEmpty) {
      parts.add('Album: ${s.albumName}');
    }
    if (s.singers != null && s.singers!.isNotEmpty) {
      parts.add('Singer: ${s.singers}');
    }
    if (s.language != null && s.language!.isNotEmpty) {
      final lang = s.language![0].toUpperCase() + s.language!.substring(1);
      parts.add('Lang: $lang');
    }
    if (s.releaseYear != null && s.releaseYear!.isNotEmpty) {
      parts.add('Year: ${s.releaseYear}');
    }
    return parts.isEmpty ? 'Unknown Song' : parts.join(' • ');
  }

  Widget _buildMiniPlayer(PlayerProvider player) {
    final s = player.current!;
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PlayerScreen()),
      ),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF7B1FA2), Color(0xFF4A148C)],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SongArtwork(
                song: s,
                width: 44,
                height: 44,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 20,
                    child: Marquee(
                      text: buildSongDescription(s),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: Colors.white,
                      ),
                      velocity: 35.0,
                      blankSpace: 50.0,
                      pauseAfterRound: const Duration(seconds: 1),
                      startPadding: 10.0,
                    ),
                  ),
                  Text(
                    s.singers ?? s.primaryArtists ?? s.albumName ?? '-',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(
                player.audio.playing
                    ? Icons.pause_circle_filled_rounded
                    : Icons.play_circle_filled_rounded,
                color: Colors.white,
                size: 34,
              ),
              onPressed: () => player.togglePlay(),
            ),
            IconButton(
              icon: const Icon(
                Icons.skip_next_rounded,
                color: Colors.white,
                size: 28,
              ),
              onPressed: () => player.next(),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> hasInternet() async {
  final results = await Connectivity().checkConnectivity();
  return results.isNotEmpty && !results.contains(ConnectivityResult.none);
}
