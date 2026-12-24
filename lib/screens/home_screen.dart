import 'dart:async';
import 'dart:ui';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/audio_route_service.dart';
import '../core/palette_service.dart';
import '../core/permission_service.dart';
import '../data/category_catalog.dart';
import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/search_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/audio_output_sheet.dart';
import '../widgets/neon_pulse_loader.dart';
import '../widgets/playlists_hub_view.dart';
import '../widgets/smart_marquee_text.dart';
import '../widgets/song_actions_sheet.dart';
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
  bool _navCollapsed = false;
  String? _miniPaletteKey;
  AdaptivePalette? _miniPalette;

  void _syncMiniPalette(Song song, ThemeProvider theme) {
    if (!theme.dynamicAlbumColors) return;
    final key = song.localImagePath ?? song.bestImage ?? song.id;
    if (_miniPaletteKey == key) return;
    _miniPaletteKey = key;

    final cached = PaletteService.instance.getCached(song);
    if (cached != null) {
      _miniPalette = cached;
      return;
    }
    _miniPalette = null;
    final fallback = AdaptivePalette(
      dominant: theme.preset.glowTop,
      accent: theme.preset.primary,
    );
    PaletteService.instance
        .extractForSong(song, fallback: fallback)
        .then((pal) {
          if (!mounted || pal == null || _miniPaletteKey != key) return;
          setState(() => _miniPalette = pal);
        });
  }

  void _setNavCollapsed(bool collapsed) {
    if (_navCollapsed == collapsed) return;
    setState(() => _navCollapsed = collapsed);
    context.read<ThemeProvider>().setNavCollapsed(collapsed);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final search = context.read<SearchProvider>();
      final q = search.query.trim();
      if (q.isNotEmpty &&
          q.toLowerCase() != 'trending' &&
          _searchCtrl.text != q) {
        _searchCtrl.text = q;
      }
      unawaited(search.syncFromApiInBackground());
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
      showAppSnackBar(
        context,
        'No downloadable audio URL found.',
        icon: Icons.error_outline_rounded,
      );
      return;
    }

    await PermissionService.instance.ensureDownloadPermission();
    if (!mounted) return;
    final library = context.read<LibraryProvider>();
    final saved = await library.downloadSongWithProgress(s);
    if (!mounted) return;

    showAppSnackBar(
      context,
      saved != null
          ? 'Downloaded "${s.name}" offline'
          : 'Failed to download "${s.name}"',
      icon: saved != null
          ? Icons.offline_pin_rounded
          : Icons.error_outline_rounded,
      action: saved != null
          ? SnackBarAction(
              label: 'Offline',
              onPressed: () => setState(() => _tabIndex = 3),
            )
          : null,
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
        if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
        showAppSnackBar(
          context,
          msg,
          icon: Icons.offline_pin_rounded,
        );
      });
    }

    final favs = library.priorityFavorites;
    final offlineCount = library.downloadedSongs.length;
    final activeDownCount = library.activeDownloads.length;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    final tabContent = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollUpdateNotification &&
            notification.metrics.axis == Axis.vertical &&
            (notification.scrollDelta ?? 0) > 6 &&
            notification.metrics.pixels > 36 &&
            !_navCollapsed) {
          _setNavCollapsed(true);
        }
        return false;
      },
      child: IndexedStack(
        index: _tabIndex,
        children: [
          _buildDiscoverTab(
            search,
            player,
            library,
            favs,
            theme,
            isLandscape: isLandscape,
          ),
          PlaylistsHubView(
            activeQuery: search.query,
            onSelectPlaylist: _selectCategoryAndOpenFeed,
          ),
          const FavoritesBody(),
          const DownloadsBody(),
        ],
      ),
    );

    if (isLandscape) {
      // 3-Column Full-Height Rotated Layout:
      // LEFT (Top-to-Bottom Header Rail) | MIDDLE (Data + MiniPlayer) | RIGHT (Top-to-Bottom Nav Rail)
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
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildLandscapeLeftHeaderRail(theme),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(child: tabContent),
                      if (player.current != null)
                        Positioned(
                          left: 10,
                          right: 10,
                          bottom: 6,
                          child: _buildMiniPlayer(
                            player,
                            theme,
                            compact: true,
                          ),
                        ),
                      if (_navCollapsed)
                        Positioned(
                          right: 10,
                          bottom: player.current != null ? 74 : 14,
                          child: _buildSideNavRestoreButton(
                            favs.length,
                            offlineCount + activeDownCount,
                            theme,
                          ),
                        ),
                    ],
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: _navCollapsed
                      ? const SizedBox.shrink()
                      : _buildLandscapeRightNavRail(
                          favs.length,
                          offlineCount + activeDownCount,
                          theme,
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    }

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
              // Ultra-slim Floating Frosted Glass AppBar
              _buildHeader(theme),

              // Body extends cleanly behind the Floating Glass Bottom Dock
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: tabContent),

                    // Floating Mini-Player + Auto-Hide Frosted Bottom Nav Dock
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (player.current != null)
                            _buildMiniPlayer(player, theme),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 240),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, anim) => SizeTransition(
                              sizeFactor: anim,
                              alignment: Alignment.bottomCenter,
                              child: FadeTransition(opacity: anim, child: child),
                            ),
                            child: _navCollapsed
                                ? const SizedBox(
                                    key: ValueKey('nav-hidden'),
                                    height: 8,
                                  )
                                : _buildBottomNav(
                                    favs.length,
                                    offlineCount + activeDownCount,
                                    theme,
                                    key: const ValueKey('nav-visible'),
                                  ),
                          ),
                        ],
                      ),
                    ),

                    // Sleek Side Floating Button when Bottom Nav is collapsed on scroll
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutBack,
                      right: _navCollapsed ? 12 : -84,
                      bottom: player.current != null ? 92 : 24,
                      child: SafeArea(
                        top: false,
                        child: _buildSideNavRestoreButton(
                          favs.length,
                          offlineCount + activeDownCount,
                          theme,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLandscapeLeftHeaderRail(ThemeProvider theme) {
    return Container(
      width: 78,
      margin: const EdgeInsets.fromLTRB(6, 6, 4, 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.11),
                  Colors.white.withValues(alpha: 0.04),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.16),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            theme.preset.primary,
                            theme.preset.secondary,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: theme.preset.primary.withValues(alpha: 0.45),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.graphic_eq_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _headerTitle(),
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
                ValueListenableBuilder<AudioRouteInfo>(
                  valueListenable: AudioRouteService.instance.routeNotifier,
                  builder: (_, route, _) => InkWell(
                    onTap: () => showAudioOutputSheet(context),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 4,
                      ),
                      decoration: BoxDecoration(
                        color: route.isBluetoothConnected
                            ? Colors.lightBlueAccent.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: route.isBluetoothConnected
                              ? Colors.lightBlueAccent.withValues(alpha: 0.55)
                              : Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            route.isBluetoothConnected
                                ? Icons.bluetooth_audio_rounded
                                : route.isHeadphonesConnected
                                ? Icons.headphones_rounded
                                : Icons.volume_up_rounded,
                            size: 18,
                            color: route.isBluetoothConnected
                                ? Colors.lightBlueAccent
                                : Colors.white70,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            route.currentDevice,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  ),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.15),
                      ),
                    ),
                    child: const Icon(
                      Icons.settings_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLandscapeRightNavRail(
    int favCount,
    int offlineCount,
    ThemeProvider theme,
  ) {
    return Container(
      width: 74,
      margin: const EdgeInsets.fromLTRB(4, 6, 6, 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  (theme.amoledBlack ? Colors.black : const Color(0xFF1A0D2E))
                      .withValues(alpha: 0.8),
                  (theme.amoledBlack ? Colors.black : const Color(0xFF0E0719))
                      .withValues(alpha: 0.88),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.16),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _NavItem(
                  icon: Icons.explore_rounded,
                  label: 'Discover',
                  selected: _tabIndex == 0,
                  compact: true,
                  accent: theme.preset.primary,
                  secondary: theme.preset.secondary,
                  onTap: () => setState(() => _tabIndex = 0),
                ),
                _NavItem(
                  icon: Icons.grid_view_rounded,
                  label: 'Playlists',
                  selected: _tabIndex == 1,
                  compact: true,
                  accent: theme.preset.primary,
                  secondary: theme.preset.secondary,
                  onTap: () => setState(() => _tabIndex = 1),
                ),
                _NavItem(
                  icon: Icons.favorite_rounded,
                  label: 'Favorites',
                  badgeCount: favCount,
                  selected: _tabIndex == 2,
                  compact: true,
                  accent: theme.preset.primary,
                  secondary: theme.preset.secondary,
                  onTap: () => setState(() => _tabIndex = 2),
                ),
                _NavItem(
                  icon: Icons.offline_pin_rounded,
                  label: 'Offline',
                  badgeCount: offlineCount,
                  selected: _tabIndex == 3,
                  compact: true,
                  accent: theme.preset.primary,
                  secondary: theme.preset.secondary,
                  onTap: () => setState(() => _tabIndex = 3),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Hide Navigation Rail',
                  icon: const Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.white60,
                    size: 20,
                  ),
                  onPressed: () => _setNavCollapsed(true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeProvider theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.11),
                  Colors.white.withValues(alpha: 0.04),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.16),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [theme.preset.primary, theme.preset.secondary],
                    ),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(
                        color: theme.preset.primary.withValues(alpha: 0.45),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.graphic_eq_rounded,
                    color: Colors.white,
                    size: 17,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _headerTitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                      color: Colors.white,
                    ),
                  ),
                ),
                // Live Audio Output Device Glass Pill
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
                            ? Colors.lightBlueAccent.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: route.isBluetoothConnected
                              ? Colors.lightBlueAccent.withValues(alpha: 0.55)
                              : Colors.white.withValues(alpha: 0.16),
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
                            size: 15,
                            color: route.isBluetoothConnected
                                ? Colors.lightBlueAccent
                                : Colors.white70,
                          ),
                          const SizedBox(width: 5),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 72),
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
                InkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  ),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.15),
                      ),
                    ),
                    child: const Icon(
                      Icons.settings_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDiscoverTab(
    SearchProvider search,
    PlayerProvider player,
    LibraryProvider library,
    List<Song> favs,
    ThemeProvider theme, {
    bool isLandscape = false,
  }) {
    final activeLower = search.query.trim().toLowerCase();
    final activeTitle = search.query.trim().isEmpty
        ? 'Discover Music'
        : search.query.trim();

    final scrollableHeaderItems = <Widget>[
      Padding(
        padding: EdgeInsets.symmetric(horizontal: isLandscape ? 10 : 16),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ...CategoryCatalog.quickPicks.map((item) {
              final isSelected = activeLower == item.query.trim().toLowerCase();
              return GestureDetector(
                onTap: () => _selectCategoryAndOpenFeed(item.query),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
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
                      Icon(item.icon, size: 13, color: Colors.white),
                      const SizedBox(width: 5),
                      Text(
                        item.title,
                        style: TextStyle(
                          fontSize: 11.5,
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
            GestureDetector(
              onTap: () => setState(() => _tabIndex = 1),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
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
                      size: 13,
                      color: Colors.amberAccent,
                    ),
                    SizedBox(width: 5),
                    Text(
                      'All Vibes',
                      style: TextStyle(
                        fontSize: 11.5,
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
      if (search.isBackgroundRefreshing || search.isRetrievingChunks)
        _buildApiProgressBanner(search),
      if (library.isSyncingTrendingOffline)
        _buildTrendingOfflineSyncBanner(library),
      if (search.songs.isNotEmpty)
        Padding(
          padding: EdgeInsets.fromLTRB(
            isLandscape ? 10 : 16,
            8,
            isLandscape ? 10 : 16,
            4,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${activeTitle[0].toUpperCase()}${activeTitle.substring(1)} • ${search.songs.length} Tracks',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              InkWell(
                onTap: () {
                  final nav = Navigator.of(context);
                  unawaited(
                    context.read<PlayerProvider>().playMix(
                      List<Song>.from(search.songs),
                    ),
                  );
                  nav.push(
                    MaterialPageRoute(builder: (_) => const PlayerScreen()),
                  );
                },
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 4,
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
                        size: 15,
                        color: Colors.white,
                      ),
                      SizedBox(width: 3),
                      Text(
                        'Play Mix',
                        style: TextStyle(
                          fontSize: 11,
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
    ];

    final songListPane = RefreshIndicator(
      onRefresh: () => search.refresh(),
      child: Builder(
        builder: (_) {
          if (search.loading && search.songs.isEmpty) {
            return _buildInitialApiProgress(search, theme);
          }
          if (search.error != null && search.songs.isEmpty) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                ...scrollableHeaderItems,
                SizedBox(height: isLandscape ? 24 : 80),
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
                              onPressed: () => setState(() => _tabIndex = 3),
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
              children: [
                ...scrollableHeaderItems,
                SizedBox(height: isLandscape ? 32 : 110),
                const Center(
                  child: Text(
                    'Search songs or explore Playlists & Vibes',
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            );
          }

          final bottomPad = isLandscape
              ? (player.current != null ? 78.0 : 20.0)
              : (player.current != null
                    ? (_navCollapsed ? 96.0 : 168.0)
                    : (_navCollapsed ? 32.0 : 104.0));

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
              padding: EdgeInsets.fromLTRB(
                isLandscape ? 10 : 16,
                4,
                isLandscape ? 10 : 16,
                bottomPad,
              ),
              itemCount:
                  1 +
                  search.songs.length +
                  ((search.loadingMore || search.hasMore) ? 1 : 0),
              itemBuilder: (ctx, rawIdx) {
                if (rawIdx == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: scrollableHeaderItems,
                    ),
                  );
                }

                final i = rawIdx - 1;
                if (i >= search.songs.length) {
                  if (search.loadingMore) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Center(
                        child: NeonPulseLoader(
                          size: 46,
                          primaryColor: theme.preset.primary,
                          secondaryColor: theme.preset.secondary,
                          progress: search.receiveFraction,
                          sublabel: search.receivePercentage != null
                              ? 'Loading more... ${search.receivePercentage}%'
                              : 'Loading more songs...',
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
                final downloadProgress = library.downloadProgressFor(s.id);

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
                  onLongPress: () => showSongActionsSheet(
                    context,
                    s,
                    onOpenPlayer: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const PlayerScreen()),
                    ),
                  ),
                  onTap: () {
                    final playerProv = context.read<PlayerProvider>();
                    final nav = Navigator.of(context);
                    unawaited(
                      playerProv.setQueue(
                        List<Song>.from(search.songs),
                        startIndex: i,
                        play: true,
                      ),
                    );
                    nav.push(
                      MaterialPageRoute(builder: (_) => const PlayerScreen()),
                    );
                  },
                  onDownload: () => _downloadSong(s),
                );
              },
            ),
          );
        },
      ),
    );

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            isLandscape ? 10 : 16,
            isLandscape ? 4 : 2,
            isLandscape ? 10 : 16,
            4,
          ),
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
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                  onPressed: () => search.refresh(),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: songListPane),
      ],
    );
  }

  Widget _buildInitialApiProgress(
    SearchProvider search,
    ThemeProvider theme,
  ) {
    final pct = search.receivePercentage;
    final bytesText = search.receivedBytes > 0
        ? (search.totalBytes > 0
              ? '${_formatBytesKb(search.receivedBytes)} / ${_formatBytesKb(search.totalBytes)}'
              : '${_formatBytesKb(search.receivedBytes)} received')
        : 'Tuning into music stage...';

    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 90),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 32),
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 24),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                ),
              ),
              child: NeonPulseLoader(
                size: 82,
                primaryColor: theme.preset.primary,
                secondaryColor: theme.preset.secondary,
                progress: search.receiveFraction,
                label: pct != null ? 'Fetching songs' : 'Fetching songs...',
                sublabel: bytesText,
              ),
            ),
          ),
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

  Widget _buildMiniPlayer(
    PlayerProvider player,
    ThemeProvider theme, {
    bool compact = false,
  }) {
    final s = player.current!;
    _syncMiniPalette(s, theme);
    final dynPal = theme.dynamicAlbumColors ? _miniPalette : null;
    final gradStart = dynPal?.dominant ?? theme.preset.glowTop;
    final gradMid = dynPal != null
        ? Color.lerp(dynPal.dominant, dynPal.accent, 0.45)!
        : theme.preset.secondary;
    final gradEnd = dynPal?.accent ?? theme.preset.primary;

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PlayerScreen()),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          compact ? 0 : 14,
          compact ? 0 : 2,
          compact ? 0 : 14,
          compact ? 0 : 4,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(compact ? 18 : 20),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    gradStart.withValues(alpha: 0.88),
                    gradMid.withValues(alpha: 0.80),
                    gradEnd.withValues(alpha: 0.78),
                  ],
                ),
                borderRadius: BorderRadius.circular(compact ? 18 : 20),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.2),
                ),
                boxShadow: [
                  BoxShadow(
                    color: gradEnd.withValues(alpha: 0.35),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      compact ? 8 : 10,
                      compact ? 5 : 7,
                      6,
                      compact ? 5 : 7,
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SongArtwork(
                            song: s,
                            width: compact ? 36 : 42,
                            height: compact ? 36 : 42,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                height: 18,
                                child: SmartMarqueeText(
                                  text: _buildSongDescription(s),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              Text(
                                s.singers ??
                                    s.primaryArtists ??
                                    s.albumName ??
                                    '-',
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
                          visualDensity: compact
                              ? VisualDensity.compact
                              : VisualDensity.standard,
                          icon: Icon(
                            player.audio.playing
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_filled_rounded,
                            color: Colors.white,
                            size: compact ? 28 : 32,
                          ),
                          onPressed: () => player.togglePlay(),
                        ),
                        IconButton(
                          visualDensity: compact
                              ? VisualDensity.compact
                              : VisualDensity.standard,
                          icon: Icon(
                            Icons.skip_next_rounded,
                            color: Colors.white,
                            size: compact ? 22 : 25,
                          ),
                          onPressed: () => player.next(),
                        ),
                      ],
                    ),
                  ),
                  StreamBuilder<Duration?>(
                    stream: player.audio.positionStream,
                    builder: (_, snap) {
                      final pos =
                          (snap.data ?? player.displayPosition).inMilliseconds;
                      final total = player.displayDuration.inMilliseconds;
                      final ratio = total > 0
                          ? (pos / total).clamp(0.0, 1.0)
                          : 0.0;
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
        ),
      ),
    );
  }

  Widget _buildSideNavRestoreButton(
    int favCount,
    int offlineCount,
    ThemeProvider theme,
  ) {
    IconData tabIcon;
    int badge = 0;
    switch (_tabIndex) {
      case 1:
        tabIcon = Icons.grid_view_rounded;
        break;
      case 2:
        tabIcon = Icons.favorite_rounded;
        badge = favCount;
        break;
      case 3:
        tabIcon = Icons.offline_pin_rounded;
        badge = offlineCount;
        break;
      default:
        tabIcon = Icons.explore_rounded;
    }

    return Tooltip(
      message: 'Show Navigation Bar',
      child: GestureDetector(
        onTap: () => _setNavCollapsed(false),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    theme.preset.primary.withValues(alpha: 0.88),
                    theme.preset.secondary.withValues(alpha: 0.88),
                  ],
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.35),
                ),
                boxShadow: [
                  BoxShadow(
                    color: theme.preset.primary.withValues(alpha: 0.45),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Badge(
                    isLabelVisible: badge > 0,
                    label: Text('$badge'),
                    child: Icon(tabIcon, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.keyboard_arrow_up_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNav(
    int favCount,
    int offlineCount,
    ThemeProvider theme, {
    bool compact = false,
    Key? key,
  }) {
    final navCard = ClipRRect(
      borderRadius: BorderRadius.circular(compact ? 22 : 28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6 : 8,
            vertical: compact ? 4 : 6,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                (theme.amoledBlack ? Colors.black : const Color(0xFF1A0D2E))
                    .withValues(alpha: 0.78),
                (theme.amoledBlack ? Colors.black : const Color(0xFF0E0719))
                    .withValues(alpha: 0.85),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(compact ? 22 : 28),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.16),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavItem(
                icon: Icons.explore_rounded,
                label: 'Discover',
                selected: _tabIndex == 0,
                compact: compact,
                accent: theme.preset.primary,
                secondary: theme.preset.secondary,
                onTap: () => setState(() => _tabIndex = 0),
              ),
              _NavItem(
                icon: Icons.grid_view_rounded,
                label: 'Playlists',
                selected: _tabIndex == 1,
                compact: compact,
                accent: theme.preset.primary,
                secondary: theme.preset.secondary,
                onTap: () => setState(() => _tabIndex = 1),
              ),
              _NavItem(
                icon: Icons.favorite_rounded,
                label: 'Favorites',
                badgeCount: favCount,
                selected: _tabIndex == 2,
                compact: compact,
                accent: theme.preset.primary,
                secondary: theme.preset.secondary,
                onTap: () => setState(() => _tabIndex = 2),
              ),
              _NavItem(
                icon: Icons.offline_pin_rounded,
                label: 'Offline',
                badgeCount: offlineCount,
                selected: _tabIndex == 3,
                compact: compact,
                accent: theme.preset.primary,
                secondary: theme.preset.secondary,
                onTap: () => setState(() => _tabIndex = 3),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Hide Navigation Bar',
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Colors.white60,
                  size: 20,
                ),
                onPressed: () => _setNavCollapsed(true),
              ),
            ],
          ),
        ),
      ),
    );

    if (compact) {
      return KeyedSubtree(key: key, child: navCard);
    }

    return SafeArea(
      key: key,
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: navCard,
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool compact;
  final int badgeCount;
  final Color accent;
  final Color secondary;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.secondary,
    required this.onTap,
    this.compact = false,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : Colors.white54;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 14,
          vertical: compact ? 4 : 7,
        ),
        decoration: BoxDecoration(
          gradient: selected
              ? LinearGradient(
                  colors: [
                    accent.withValues(alpha: 0.78),
                    secondary.withValues(alpha: 0.78),
                  ],
                )
              : null,
          borderRadius: BorderRadius.circular(22),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Badge(
              isLabelVisible: badgeCount > 0,
              label: Text('$badgeCount'),
              child: Icon(icon, color: color, size: compact ? 18 : 21),
            ),
            if (!compact) const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: compact ? 9.5 : 10.5,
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
