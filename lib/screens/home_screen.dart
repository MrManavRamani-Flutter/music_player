import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:marquee/marquee.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/audio_route_service.dart';
import '../core/permission_service.dart';
import '../data/category_catalog.dart';
import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/search_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/audio_output_sheet.dart';
import '../widgets/playlists_hub_view.dart';
import '../widgets/song_artwork.dart';
import '../widgets/song_tile.dart';
import 'download_screen.dart';
import 'favorites_screen.dart';
import 'player_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _listScrollCtrl = ScrollController();
  int _tabIndex = 0;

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
                label: 'Offline',
                onPressed: () => setState(() => _tabIndex = 3),
              )
            : null,
      ),
    );
  }

  void _selectCategoryAndOpenFeed(String query) {
    _searchCtrl.text = query;
    setState(() => _tabIndex = 0);
    if (_listScrollCtrl.hasClients) {
      _listScrollCtrl.jumpTo(0);
    }
    context.read<SearchProvider>().searchNow(query);
  }

  String _formatBytesKb(int bytes) =>
      '${(bytes / 1024).toStringAsFixed(1)} KB';

  String _headerTitle() {
    switch (_tabIndex) {
      case 1:
        return 'Playlists & Vibes';
      case 2:
        return 'Top Favorites';
      case 3:
        return 'Offline Vault';
      case 0:
      default:
        return 'Friend Music';
    }
  }

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchProvider>();
    final player = context.watch<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    final theme = context.watch<ThemeProvider>();

    if (library.lastAutoDownloadedMessage != null) {
      final msg = library.lastAutoDownloadedMessage!;
      library.clearAutoDownloadMessage();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      });
    }

    final favs = library.priorityFavorites;
    final offlineCount = library.downloadedSongs.length;
    final activeDownCount = library.activeDownloads.length;

    return Scaffold(
      backgroundColor: theme.scaffoldBackground,
      body: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.8, -0.9),
            radius: 1.4,
            colors: theme.backgroundGradient,
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Concert Stage Header
              _buildHeader(theme),

              // Active Tab Content
              Expanded(
                child: IndexedStack(
                  index: _tabIndex,
                  children: [
                    _buildDiscoverTab(search, player, library, favs, theme),
                    PlaylistsHubView(
                      activeQuery: search.query,
                      onSelectPlaylist: _selectCategoryAndOpenFeed,
                    ),
                    const FavoritesBody(),
                    const DownloadsBody(),
                  ],
                ),
              ),

              // Floating Live Mini-Player Dock
              if (player.current != null) _buildMiniPlayer(player, theme),

              // Sleek 4-Tab Glass Bottom Navigation Bar
              _buildBottomNav(
                favs.length,
                offlineCount + activeDownCount,
                theme,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeProvider theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [theme.preset.primary, theme.preset.secondary],
              ),
              borderRadius: BorderRadius.circular(11),
              boxShadow: [
                BoxShadow(
                  color: theme.preset.primary.withValues(alpha: 0.4),
                  blurRadius: 12,
                ),
              ],
            ),
            child: const Icon(
              Icons.graphic_eq_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _headerTitle(),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                    color: Colors.white,
                  ),
                ),
                if (_tabIndex == 0)
                  const Text(
                    'Live Stream • Smart Offline Sync',
                    style: TextStyle(fontSize: 11, color: Colors.white54),
                  ),
              ],
            ),
          ),
          // Live Audio Output Device Pill
          ValueListenableBuilder<AudioRouteInfo>(
            valueListenable: AudioRouteService.instance.routeNotifier,
            builder: (_, route, _) => InkWell(
              onTap: () => showAudioOutputSheet(context),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: route.isBluetoothConnected
                      ? Colors.lightBlueAccent.withValues(alpha: 0.16)
                      : Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: route.isBluetoothConnected
                        ? Colors.lightBlueAccent.withValues(alpha: 0.5)
                        : Colors.white12,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      route.isBluetoothConnected
                          ? Icons.bluetooth_audio_rounded
                          : route.isHeadphonesConnected
                          ? Icons.headphones_rounded
                          : Icons.volume_up_rounded,
                      size: 16,
                      color: route.isBluetoothConnected
                          ? Colors.lightBlueAccent
                          : Colors.white70,
                    ),
                    const SizedBox(width: 5),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 74),
                      child: Text(
                        route.currentDevice,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Settings & Themes',
            icon: const Icon(Icons.settings_rounded, color: Colors.white70),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiscoverTab(
    SearchProvider search,
    PlayerProvider player,
    LibraryProvider library,
    List<Song> favs,
    ThemeProvider theme,
  ) {
    final activeLower = search.query.trim().toLowerCase();
    final activeTitle = search.query.trim().isEmpty
        ? 'Discover Music'
        : search.query.trim();

    return Column(
      children: [
        // Search Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Row(
            children: [
              Expanded(child: _buildSearch(search)),
              const SizedBox(width: 8),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                  onPressed: () => search.refresh(),
                ),
              ),
            ],
          ),
        ),

        // Compact Smart Vibe Switcher (No endless horizontal scroll!)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              ...CategoryCatalog.quickPicks.map((item) {
                final isSelected =
                    activeLower == item.query.trim().toLowerCase();
                return GestureDetector(
                  onTap: () => _selectCategoryAndOpenFeed(item.query),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      gradient: isSelected
                          ? LinearGradient(colors: item.gradient)
                          : null,
                      color: isSelected
                          ? null
                          : Colors.white.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isSelected
                            ? Colors.white.withValues(alpha: 0.5)
                            : Colors.white12,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(item.icon, size: 14, color: Colors.white),
                        const SizedBox(width: 5),
                        Text(
                          item.title,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              // "All Playlists" button -> switches directly to 2-col Playlists Hub
              GestureDetector(
                onTap: () => setState(() => _tabIndex = 1),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.purpleAccent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.purpleAccent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.grid_view_rounded,
                        size: 14,
                        color: Colors.amberAccent,
                      ),
                      SizedBox(width: 5),
                      Text(
                        'All Vibes',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.amberAccent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Real API background refresh / chunked retrieval progress bar
        if (search.isBackgroundRefreshing || search.isRetrievingChunks)
          _buildApiProgressBanner(search),

        // Default Trending Offline Sync banner
        if (library.isSyncingTrendingOffline)
          _buildTrendingOfflineSyncBanner(library),

        // Active Feed Hero Bar ("Now Browsing: ... • Play All")
        if (search.songs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${activeTitle[0].toUpperCase()}${activeTitle.substring(1)} • ${search.songs.length} Tracks',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () async {
                    final nav = Navigator.of(context);
                    await context.read<PlayerProvider>().setQueue(
                      List<Song>.from(search.songs),
                      startIndex: 0,
                      play: true,
                    );
                    if (!mounted) return;
                    nav.push(
                      MaterialPageRoute(builder: (_) => const PlayerScreen()),
                    );
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [theme.preset.primary, theme.preset.secondary],
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.play_arrow_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                        SizedBox(width: 3),
                        Text(
                          'Play Mix',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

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
                      const SizedBox(height: 100),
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
                              style: const TextStyle(color: Colors.white70),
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
                                    onPressed: () =>
                                        setState(() => _tabIndex = 3),
                                    icon: const Icon(Icons.offline_pin_rounded),
                                    label: Text(
                                      'Offline (${library.downloadedSongs.length})',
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
                      SizedBox(height: 130),
                      Center(
                        child: Text(
                          'Search songs or explore Playlists & Vibes',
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
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                    itemCount:
                        search.songs.length +
                        ((search.loadingMore || search.hasMore) ? 1 : 0),
                    itemBuilder: (ctx, i) {
                      if (i >= search.songs.length) {
                        if (search.loadingMore) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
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
                          padding: const EdgeInsets.symmetric(vertical: 12),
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
                      final downloadProgress = library.downloadProgressFor(
                        s.id,
                      );

                      return SongTile(
                        song: s,
                        indexBadge: i + 1,
                        isPlaying: isCurrent,
                        isDownloading: isDownloading,
                        downloadProgress: downloadProgress,
                        isDownloaded: library.isDownloaded(s),
                        isFavorite: library.isManualFavorite(s.id),
                        playCount: library.playCountFor(s.id),
                        onFavoriteToggle: () => library.toggleManualFavorite(s),
                        onTap: () async {
                          final playerProv = context.read<PlayerProvider>();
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
      ],
    );
  }

  Widget _buildInitialApiProgress(SearchProvider search) {
    final pct = search.receivePercentage;
    final bytesText = search.receivedBytes > 0
        ? (search.totalBytes > 0
              ? '${_formatBytesKb(search.receivedBytes)} / ${_formatBytesKb(search.totalBytes)}'
              : '${_formatBytesKb(search.receivedBytes)} received')
        : 'Connecting to music stage...';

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
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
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
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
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
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => library.setAutoSyncTrendingEnabled(false),
            child: const Text(
              'Stop',
              style: TextStyle(
                fontSize: 11.5,
                color: Colors.amberAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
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
        hintText: 'Search songs, artists, lyrics...',
        hintStyle: const TextStyle(color: Colors.white54, fontSize: 13.5),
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
        contentPadding: const EdgeInsets.symmetric(vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  String _buildSongDescription(Song s) {
    final parts = <String>[];
    if (s.name.isNotEmpty) parts.add(s.name);
    if (s.albumName != null && s.albumName!.isNotEmpty) {
      parts.add('Album: ${s.albumName}');
    }
    if (s.singers != null && s.singers!.isNotEmpty) {
      parts.add('Singer: ${s.singers}');
    }
    return parts.isEmpty ? 'Unknown Song' : parts.join(' • ');
  }

  Widget _buildMiniPlayer(PlayerProvider player, ThemeProvider theme) {
    final s = player.current!;
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PlayerScreen()),
      ),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [theme.preset.glowTop, theme.preset.secondary, theme.preset.primary],
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: theme.preset.primary.withValues(alpha: 0.4),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SongArtwork(song: s, width: 44, height: 44),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: 19,
                            child: Marquee(
                              text: _buildSongDescription(s),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13.5,
                                color: Colors.white,
                              ),
                              velocity: 35.0,
                              blankSpace: 50.0,
                              pauseAfterRound: const Duration(seconds: 1),
                              startPadding: 8.0,
                            ),
                          ),
                          Text(
                            s.singers ?? s.primaryArtists ?? s.albumName ?? '-',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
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
                        size: 26,
                      ),
                      onPressed: () => player.next(),
                    ),
                  ],
                ),
              ),
              // Live real-time progress bar on mini-player
              StreamBuilder<Duration?>(
                stream: player.audio.positionStream,
                builder: (_, snap) {
                  final pos = snap.data?.inMilliseconds ?? 0;
                  final total = player.audio.duration?.inMilliseconds ?? 0;
                  final ratio = total > 0 ? (pos / total).clamp(0.0, 1.0) : 0.0;
                  return LinearProgressIndicator(
                    value: ratio,
                    minHeight: 2.5,
                    color: Colors.amberAccent,
                    backgroundColor: Colors.black26,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNav(int favCount, int offlineCount, ThemeProvider theme) {
    return Container(
      decoration: BoxDecoration(
        color: (theme.amoledBlack ? Colors.black : const Color(0xFF0E0719))
            .withValues(alpha: 0.96),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavItem(
                icon: Icons.explore_rounded,
                label: 'Discover',
                selected: _tabIndex == 0,
                onTap: () => setState(() => _tabIndex = 0),
              ),
              _NavItem(
                icon: Icons.grid_view_rounded,
                label: 'Playlists',
                selected: _tabIndex == 1,
                onTap: () => setState(() => _tabIndex = 1),
              ),
              _NavItem(
                icon: Icons.favorite_rounded,
                label: 'Favorites',
                badgeCount: favCount,
                selected: _tabIndex == 2,
                onTap: () => setState(() => _tabIndex = 2),
              ),
              _NavItem(
                icon: Icons.offline_pin_rounded,
                label: 'Offline',
                badgeCount: offlineCount,
                selected: _tabIndex == 3,
                onTap: () => setState(() => _tabIndex = 3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.amberAccent : Colors.white54;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? Colors.purpleAccent.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Badge(
              isLabelVisible: badgeCount > 0,
              label: Text('$badgeCount'),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                color: color,
              ),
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
