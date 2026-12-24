import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/audio_route_service.dart';
import '../core/lyrics_service.dart';
import '../core/palette_service.dart';
import '../core/permission_service.dart';
import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/audio_output_sheet.dart';
import '../widgets/equalizer_sheet.dart';
import '../widgets/neon_pulse_loader.dart';
import '../widgets/sleep_speed_sheet.dart';
import '../widgets/smart_marquee_text.dart';
import '../widgets/song_actions_sheet.dart';
import '../widgets/song_artwork.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with TickerProviderStateMixin {
  late final AnimationController _rotationController;
  late final AnimationController _needleController;
  final PageController _pageController = PageController();
  final ScrollController _lyricsScrollCtrl = ScrollController();

  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration?>? _durationSub;
  AudioPlayer? _boundAudio;

  bool _isBuffering = false;
  int _pageIndex = 0;

  // Embedded Instagram-style swipeable Original karaoke lyrics state
  List<LrcLine> _lyricsLines = const [];
  String? _rawLyricsText;
  bool _lyricsLoading = false;
  String? _loadedSongKey;
  int _lastScrolledLyricIdx = -1;
  int _syncOffsetMs = 0;
  final Map<int, GlobalKey> _lyricKeys = {};
  String? _paletteSongKey;
  AdaptivePalette? _dynamicPalette;

  void _syncPlayerPalette(Song song, ThemeProvider theme) {
    if (!theme.dynamicAlbumColors) return;
    final key = song.localImagePath ?? song.bestImage ?? song.id;
    if (_paletteSongKey == key) return;
    _paletteSongKey = key;

    final cached = PaletteService.instance.getCached(song);
    if (cached != null) {
      _dynamicPalette = cached;
      return;
    }
    _dynamicPalette = null;
    final fallback = AdaptivePalette(
      dominant: theme.preset.glowTop,
      accent: theme.preset.primary,
    );
    PaletteService.instance.extractForSong(song, fallback: fallback).then((
      pal,
    ) {
      if (!mounted || pal == null || _paletteSongKey != key) return;
      setState(() => _dynamicPalette = pal);
    });
  }

  GlobalKey _keyForLyricLine(int idx) =>
      _lyricKeys.putIfAbsent(idx, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    _needleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
      value: 0.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.read<PlayerProvider>();
    final audio = provider.audio;
    if (_boundAudio == audio) return;
    _boundAudio = audio;

    _playerStateSub?.cancel();
    _playerStateSub = audio.playerStateStream.listen((state) {
      final playing = state.playing;
      final processing = state.processingState;
      final buffering =
          processing == ProcessingState.buffering ||
          processing == ProcessingState.loading;

      if (mounted && _isBuffering != buffering) {
        setState(() => _isBuffering = buffering);
      } else {
        _isBuffering = buffering;
      }

      if (playing && !buffering) {
        _startRotation();
        _needleController.forward();
      } else {
        _needleController.reverse();
        _stopRotation();
      }
    });

    _durationSub?.cancel();
    _durationSub = audio.durationStream.listen((dur) {
      if (!mounted) return;
      if (dur != null &&
          dur.inSeconds > 12 &&
          _rawLyricsText != null &&
          _lyricsLines.isNotEmpty &&
          _lyricsLines.first.isEstimated) {
        final reparsed = LyricsService.instance.parseLines(
          _rawLyricsText!,
          totalDurationSeconds: dur.inSeconds,
        );
        if (mounted) {
          setState(() {
            _lyricsLines = reparsed;
            _lastScrolledLyricIdx = -1;
          });
          return;
        }
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _playerStateSub?.cancel();
    _durationSub?.cancel();
    _rotationController.dispose();
    _needleController.dispose();
    _pageController.dispose();
    _lyricsScrollCtrl.dispose();
    super.dispose();
  }

  void _ensureLyricsLoaded(Song song) {
    final key = song.id.isNotEmpty ? song.id : song.name;
    if (_loadedSongKey == key) return;
    _loadedSongKey = key;
    _lyricKeys.clear();
    _lyricsLines = const [];
    _rawLyricsText = null;
    _lastScrolledLyricIdx = -1;
    _syncOffsetMs = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadOriginalLyrics(song);
    });
  }

  Future<void> _loadOriginalLyrics(Song song) async {
    setState(() => _lyricsLoading = true);

    final offsetFuture = LyricsService.instance.getOffsetMsForSong(song);
    final rawFuture = LyricsService.instance.resolveLyricsForSong(song);
    final results = await Future.wait([rawFuture, offsetFuture]);
    if (!mounted) return;

    final raw = results[0] as String?;
    final offsetMs = results[1] as int;

    final durSecs =
        song.duration ?? context.read<PlayerProvider>().audio.duration?.inSeconds;
    final parsed = (raw != null && raw.trim().isNotEmpty)
        ? LyricsService.instance.parseLines(raw, totalDurationSeconds: durSecs)
        : const <LrcLine>[];

    _lyricKeys.clear();
    _lastScrolledLyricIdx = -1;
    setState(() {
      _rawLyricsText = raw;
      _syncOffsetMs = offsetMs;
      _lyricsLines = parsed;
      _lyricsLoading = false;
    });
  }

  Future<void> _nudgeSyncOffset(Song song, int deltaMs) async {
    final next = deltaMs == 0 ? 0 : (_syncOffsetMs + deltaMs).clamp(-10000, 10000);
    setState(() {
      _syncOffsetMs = next;
      _lastScrolledLyricIdx = -1;
    });
    await LyricsService.instance.setOffsetMsForSong(song, next);
  }

  Future<void> _copyLyrics(Song song) async {
    if (_lyricsLines.isEmpty) return;
    final plain = LyricsService.instance.toPlainText(_lyricsLines);
    await Clipboard.setData(ClipboardData(text: '${song.name}\n\n$plain'));
    if (!mounted) return;
    showAppSnackBar(
      context,
      'Original lyrics copied to clipboard',
      icon: Icons.copy_rounded,
    );
  }

  void _scrollLyricToCenter(int activeIdx) {
    if (activeIdx < 0 || activeIdx == _lastScrolledLyricIdx) return;

    final ctx = _lyricKeys[activeIdx]?.currentContext;
    if (ctx != null) {
      _lastScrolledLyricIdx = activeIdx;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.36,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    // Off-screen fallback: when swiping from Vinyl page mid-song or seeking far,
    // scroll ListView toward estimated row offset first so widget builds on next frame.
    if (_lyricsScrollCtrl.hasClients) {
      final pos = _lyricsScrollCtrl.position;
      final avgItemExtent = _lyricsLines.isNotEmpty
          ? ((pos.maxScrollExtent + pos.viewportDimension) / _lyricsLines.length)
                .clamp(42.0, 96.0)
          : 54.0;
      final targetOffset =
          (activeIdx * avgItemExtent - pos.viewportDimension * 0.35).clamp(
            0.0,
            pos.maxScrollExtent,
          );
      if ((pos.pixels - targetOffset).abs() > 24) {
        _lyricsScrollCtrl.jumpTo(targetOffset);
      }
    }
  }

  void _startRotation() {
    if (!_rotationController.isAnimating) _rotationController.repeat();
  }

  void _stopRotation() {
    if (_rotationController.isAnimating) {
      _rotationController.stop(canceled: false);
    }
  }

  Future<void> _onNext() => context.read<PlayerProvider>().next();

  Future<void> _onPrev() => context.read<PlayerProvider>().previous();

  Future<void> _downloadCurrent(Song song) async {
    final url = song.bestAudio;
    if (url == null || url.isEmpty) {
      showAppSnackBar(
        context,
        'No downloadable audio URL available.',
        icon: Icons.error_outline_rounded,
      );
      return;
    }

    await PermissionService.instance.ensureDownloadPermission();
    if (!mounted) return;
    final library = context.read<LibraryProvider>();
    final saved = await library.downloadSongWithProgress(song);
    if (!mounted) return;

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

  void _toggleLyricsPage() {
    if (!_pageController.hasClients) return;
    final target = _pageIndex == 1 ? 0 : 1;
    _pageController.animateToPage(
      target,
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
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
    if (parts.isEmpty) return 'Unknown Song';
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    final theme = context.watch<ThemeProvider>();
    final Song? current = provider.current;
    if (current != null) {
      _ensureLyricsLoaded(current);
      _syncPlayerPalette(current, theme);
    }
    final activePal = (theme.dynamicAlbumColors && current != null)
        ? _dynamicPalette
        : null;
    final activePrimary = activePal?.accent ?? theme.preset.primary;
    final activeSecondary = activePal?.dominant ?? theme.preset.secondary;

    if (provider.lastPlaybackError != null) {
      final errMsg = provider.lastPlaybackError!;
      provider.lastPlaybackError = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          showAppSnackBar(
            context,
            errMsg,
            icon: Icons.error_outline_rounded,
          );
        }
      });
    }

    final isLandscapeBar =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        toolbarHeight: isLandscapeBar ? 40 : 46,
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: const BackButton(color: Colors.white),
        title: current == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: _pageIndex == 0 ? 18 : 7,
                    height: 6,
                    decoration: BoxDecoration(
                      color: _pageIndex == 0
                          ? theme.preset.primary
                          : Colors.white30,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 5),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: _pageIndex == 1 ? 18 : 7,
                    height: 6,
                    decoration: BoxDecoration(
                      color: _pageIndex == 1
                          ? theme.preset.primary
                          : Colors.white30,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
        centerTitle: true,
        actions: [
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
                    : Colors.white70,
              ),
              onPressed: () => showAudioOutputSheet(context),
            ),
          ),
          if (current != null)
            IconButton(
              tooltip: _pageIndex == 1 ? 'Show Player' : 'Swipe / Live Lyrics',
              icon: Icon(
                Icons.lyrics_rounded,
                color: _pageIndex == 1
                    ? Colors.amberAccent
                    : (_lyricsLines.isNotEmpty ||
                          (current.lyrics != null &&
                              current.lyrics!.isNotEmpty))
                    ? theme.preset.primary
                    : Colors.white70,
              ),
              onPressed: _toggleLyricsPage,
            ),
          if (current != null)
            IconButton(
              tooltip: 'Favorite',
              icon: Icon(
                library.isManualFavorite(current.id)
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: library.isManualFavorite(current.id)
                    ? Colors.pinkAccent
                    : Colors.white,
              ),
              onPressed: () => library.toggleManualFavorite(current),
            ),
          if (current != null && !current.isLocal)
            library.isDownloading(current.id)
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: library.downloadProgressFor(current.id),
                            strokeWidth: 2.2,
                            color: Colors.purpleAccent,
                          ),
                          if (library.downloadProgressFor(current.id) != null)
                            Text(
                              '${(library.downloadProgressFor(current.id)! * 100).round()}%',
                              style: const TextStyle(
                                fontSize: 8,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                        ],
                      ),
                    ),
                  )
                : IconButton(
                    tooltip: library.isDownloaded(current)
                        ? 'Downloaded Offline'
                        : 'Download Song',
                    icon: Icon(
                      library.isDownloaded(current)
                          ? Icons.offline_pin_rounded
                          : Icons.download_rounded,
                      color: library.isDownloaded(current)
                          ? Colors.greenAccent
                          : Colors.white,
                    ),
                    onPressed: library.isDownloaded(current)
                        ? null
                        : () => _downloadCurrent(current),
                  ),
          IconButton(
            tooltip: 'Sleep Timer & Speed',
            icon: Icon(
              Icons.bedtime_rounded,
              color: (provider.hasSleepTimer || provider.playbackSpeed != 1.0)
                  ? Colors.amberAccent
                  : Colors.white70,
            ),
            onPressed: () => showSleepAndSpeedSheet(context),
          ),
          IconButton(
            tooltip: 'Shuffle',
            icon: Icon(
              provider.isShuffling ? Icons.shuffle_on_outlined : Icons.shuffle,
              color: provider.isShuffling ? Colors.amberAccent : Colors.white70,
            ),
            onPressed: () => context.read<PlayerProvider>().toggleShuffle(),
          ),
          IconButton(
            tooltip: 'Repeat Mode',
            icon: Icon(
              provider.loopMode == LoopMode.one ? Icons.repeat_one : Icons.repeat,
              color: provider.loopMode == LoopMode.off
                  ? Colors.white70
                  : Colors.amberAccent,
            ),
            onPressed: () => context.read<PlayerProvider>().cycleLoopMode(),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: current == null
          ? const Center(
              child: Text(
                'No song playing',
                style: TextStyle(color: Colors.white),
              ),
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                SongArtwork(
                  song: current,
                  width: double.infinity,
                  height: double.infinity,
                ),

                BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18.0, sigmaY: 18.0),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 500),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          activeSecondary.withValues(alpha: 0.52),
                          Colors.black.withValues(alpha: 0.56),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ),

                SafeArea(
                  child: LayoutBuilder(
                    builder: (ctx, box) {
                      final isLandscape = box.maxWidth > box.maxHeight;

                      final infoCard = _GlassCard(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SongArtwork(
                                song: current,
                                width: isLandscape ? 64 : 84,
                                height: isLandscape ? 64 : 84,
                                iconSize: isLandscape ? 30 : 36,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    current.name,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: isLandscape ? 15 : 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    maxLines: isLandscape ? 1 : 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    current.primaryArtists ??
                                        (current.primaryArtistsList.isNotEmpty
                                            ? current.primaryArtistsList
                                                  .map((a) => a.name)
                                                  .join(', ')
                                            : 'Unknown Artist'),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    height: 20,
                                    child: SmartMarqueeText(
                                      text: buildSongDescription(current),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              width: 68,
                              height: isLandscape ? 68 : 84,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.white12),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: BackdropFilter(
                                  filter: ImageFilter.blur(
                                    sigmaX: 8,
                                    sigmaY: 8,
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Tooltip(
                                        message: 'Open Playlist',
                                        child: IconButton(
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 38,
                                            minHeight: 38,
                                          ),
                                          onPressed: () =>
                                              _openQueueSheet(context),
                                          icon: const Icon(
                                            Icons.queue_music_rounded,
                                            color: Colors.white,
                                            size: 24,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        'Queue (${provider.queue.length})',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );

                      final discStage = Center(
                        child: LayoutBuilder(
                          builder: (ctx, constraints) {
                            final size =
                                math.min(
                                  constraints.maxWidth,
                                  constraints.maxHeight,
                                ) *
                                (isLandscape ? 0.84 : 0.72);
                            return SizedBox(
                              width: size,
                              height: size * 1.02,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Positioned.fill(
                                    child: Center(
                                      child: AnimatedBuilder(
                                        animation: _rotationController,
                                        builder: (_, _) {
                                          final pulse =
                                              0.5 +
                                              0.5 *
                                                  math.sin(
                                                    _rotationController.value *
                                                        4 *
                                                        math.pi,
                                                  );
                                          final activeGlow = provider
                                                  .audio
                                                  .playing
                                              ? (0.28 + pulse * 0.25)
                                              : 0.14;
                                          return Container(
                                            width: size * 0.98,
                                            height: size * 0.98,
                                              decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              gradient: RadialGradient(
                                                colors: [
                                                  activePrimary.withValues(
                                                    alpha: activeGlow,
                                                  ),
                                                  activeSecondary.withValues(
                                                    alpha: activeGlow * 0.65,
                                                  ),
                                                  Colors.transparent,
                                                ],
                                                radius: 0.9,
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                  _RotatingDisc(
                                    size: size * 0.88,
                                    song: current,
                                    rotationController: _rotationController,
                                  ),
                                  Positioned(
                                    right: size * 0.06,
                                    top: size * -0.02,
                                    child: AnimatedBuilder(
                                      animation: _needleController,
                                      builder: (context, child) {
                                        final angle =
                                            lerpDouble(
                                              -0.45,
                                              -0.02,
                                              _needleController.value,
                                            ) ??
                                            -0.45;
                                        return Transform.rotate(
                                          angle: angle,
                                          alignment: const FractionalOffset(
                                            0.15,
                                            0.12,
                                          ),
                                          child: child,
                                        );
                                      },
                                      child: _NeedleWidget(),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      );

                      final volumeRow = ValueListenableBuilder<double>(
                        valueListenable:
                            AudioRouteService.instance.volumeNotifier,
                        builder: (_, vol, _) => Row(
                          children: [
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              tooltip: 'Equalizer & Bass Boost',
                              icon: Icon(
                                Icons.equalizer_rounded,
                                size: 20,
                                color: theme.eqEnabled
                                    ? activePrimary
                                    : Colors.white70,
                              ),
                              onPressed: () => showEqualizerSheet(context),
                            ),
                            Icon(
                              vol <= 0.01
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_down_rounded,
                              size: 18,
                              color: Colors.white60,
                            ),
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6,
                                  ),
                                ),
                                child: Slider(
                                  value: vol,
                                  min: 0.0,
                                  max: 1.0,
                                  activeColor: activePrimary,
                                  inactiveColor: Colors.white24,
                                  onChanged: (v) => AudioRouteService.instance
                                      .setSystemVolume(v),
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.volume_up_rounded,
                              size: 18,
                              color: Colors.white60,
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              tooltip: 'Add to Custom Playlist',
                              icon: Icon(
                                Icons.playlist_add_rounded,
                                size: 21,
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                              onPressed: () =>
                                  showAddToPlaylistSheet(context, current),
                            ),
                          ],
                        ),
                      );

                      final playerStage = isLandscape
                          ? Padding(
                              padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                              child: Row(
                                children: [
                                  Expanded(flex: 4, child: discStage),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    flex: 6,
                                    child: Center(
                                      child: SingleChildScrollView(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            infoCard,
                                            const SizedBox(height: 6),
                                            _ProgressBar(
                                              audio: provider.audio,
                                              displayPosition:
                                                  provider.displayPosition,
                                              displayDuration:
                                                  provider.displayDuration,
                                              activeColor: activePrimary,
                                              onSeek: (pos) =>
                                                  provider.seek(pos),
                                            ),
                                            _ControlsRow(
                                              onPlayPause: () =>
                                                  provider.togglePlay(),
                                              onPrev: _onPrev,
                                              onNext: _onNext,
                                              audio: provider.audio,
                                            ),
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                  ),
                                              child: volumeRow,
                                            ),
                                            _buildSwipeLyricsHint(theme),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Column(
                              children: [
                                const SizedBox(height: 4),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                  ),
                                  child: infoCard,
                                ),
                                const SizedBox(height: 10),
                                Expanded(child: discStage),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                  ),
                                  child: _ProgressBar(
                                    audio: provider.audio,
                                    displayPosition: provider.displayPosition,
                                    displayDuration: provider.displayDuration,
                                    activeColor: activePrimary,
                                    onSeek: (pos) => provider.seek(pos),
                                  ),
                                ),
                                _ControlsRow(
                                  onPlayPause: () => provider.togglePlay(),
                                  onPrev: _onPrev,
                                  onNext: _onNext,
                                  audio: provider.audio,
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                  ),
                                  child: volumeRow,
                                ),
                                _buildSwipeLyricsHint(theme),
                                const SizedBox(height: 6),
                              ],
                            );

                      final lyricsPage = _buildEmbeddedLyricsPage(
                        current,
                        provider,
                        theme,
                        isLandscape: isLandscape,
                      );

                      return PageView(
                        controller: _pageController,
                        onPageChanged: (i) {
                          setState(() {
                            _pageIndex = i;
                            if (i == 1) _lastScrolledLyricIdx = -1;
                          });
                        },
                        children: [playerStage, lyricsPage],
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildSwipeLyricsHint(ThemeProvider theme) {
    return GestureDetector(
      onTap: _toggleLyricsPage,
      child: Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lyrics_rounded,
              size: 14,
              color: theme.preset.primary,
            ),
            const SizedBox(width: 5),
            const Text(
              'Swipe left for Live Lyrics',
              style: TextStyle(
                fontSize: 11,
                color: Colors.white60,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 3),
            const Icon(
              Icons.chevron_right_rounded,
              size: 15,
              color: Colors.white54,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmbeddedLyricsPage(
    Song song,
    PlayerProvider provider,
    ThemeProvider theme, {
    required bool isLandscape,
  }) {
    final activePal = theme.dynamicAlbumColors ? _dynamicPalette : null;
    final activePrimary = activePal?.accent ?? theme.preset.primary;
    final activeSecondary = activePal?.dominant ?? theme.preset.secondary;
    final hasTimestamps = _lyricsLines.any((l) => l.timestamp != null);
    final isAutoTimed = _lyricsLines.isNotEmpty && _lyricsLines.first.isEstimated;

    final statusAndActions = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 4,
      children: [
        if (_lyricsLines.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: (isAutoTimed ? Colors.amberAccent : Colors.greenAccent)
                  .withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: (isAutoTimed ? Colors.amberAccent : Colors.greenAccent)
                    .withValues(alpha: 0.45),
              ),
            ),
            child: Text(
              isAutoTimed ? 'AUTO SYNC' : 'ORIGINAL SYNC',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: isAutoTimed ? Colors.amberAccent : Colors.greenAccent,
              ),
            ),
          ),
        if (_lyricsLines.isNotEmpty && hasTimestamps)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => _nudgeSyncOffset(song, -500),
                  borderRadius: BorderRadius.circular(6),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    child: Text(
                      '-0.5s',
                      style: TextStyle(fontSize: 10, color: Colors.white70),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: _syncOffsetMs != 0
                      ? () => _nudgeSyncOffset(song, 0)
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      _syncOffsetMs == 0
                          ? 'Sync'
                          : '${_syncOffsetMs > 0 ? '+' : ''}${(_syncOffsetMs / 1000).toStringAsFixed(1)}s',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: _syncOffsetMs != 0
                            ? Colors.amberAccent
                            : Colors.white70,
                      ),
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => _nudgeSyncOffset(song, 500),
                  borderRadius: BorderRadius.circular(6),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    child: Text(
                      '+0.5s',
                      style: TextStyle(fontSize: 10, color: Colors.white70),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_lyricsLines.isNotEmpty)
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: 'Copy Lyrics',
            icon: const Icon(Icons.copy_rounded, size: 16, color: Colors.white70),
            onPressed: () => _copyLyrics(song),
          ),
      ],
    );

    final lyricsReader = _lyricsLoading
        ? Center(
            child: NeonPulseLoader(
              size: isLandscape ? 54 : 64,
              primaryColor: theme.preset.primary,
              secondaryColor: theme.preset.secondary,
              label: 'Loading original lyrics...',
              sublabel: 'Syncing beat timings',
            ),
          )
        : _lyricsLines.isEmpty
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.lyrics_outlined,
                  size: 42,
                  color: Colors.white38,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Original lyrics not found for this track yet.',
                  style: TextStyle(color: Colors.white70, fontSize: 13.5),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: () => _loadOriginalLyrics(song),
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Retry Lyrics'),
                ),
              ],
            ),
          )
        : StreamBuilder<Duration>(
            stream: provider.audio.positionStream,
            builder: (_, snap) {
              final pos = snap.data ?? provider.displayPosition;
              final effectivePosMs = pos.inMilliseconds + _syncOffsetMs + 150;
              final activeIdx = hasTimestamps
                  ? LyricsService.instance.activeLineIndex(
                      _lyricsLines,
                      pos,
                      syncOffsetMs: _syncOffsetMs,
                    )
                  : -1;
              if (activeIdx >= 0) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _scrollLyricToCenter(activeIdx);
                });
              }

              double fillRatio = 1.0;
              if (hasTimestamps && activeIdx >= 0) {
                final startMs =
                    _lyricsLines[activeIdx].timestamp?.inMilliseconds ?? 0;
                int endMs = startMs + 3600;
                for (var j = activeIdx + 1; j < _lyricsLines.length; j++) {
                  final nextTs = _lyricsLines[j].timestamp;
                  if (nextTs != null) {
                    endMs = nextTs.inMilliseconds;
                    break;
                  }
                }
                final span = (endMs - startMs).clamp(500, 12000);
                fillRatio = ((effectivePosMs - startMs) / span).clamp(0.05, 1.0);
              }

              return ListView.builder(
                controller: _lyricsScrollCtrl,
                padding: EdgeInsets.symmetric(
                  horizontal: isLandscape ? 8 : 6,
                  vertical: isLandscape ? 12 : 18,
                ),
                itemCount: _lyricsLines.length,
                itemBuilder: (ctx, i) {
                  final line = _lyricsLines[i];
                  final isActive = i == activeIdx;
                  final isPast = activeIdx >= 0 && i < activeIdx;

                  return GestureDetector(
                    key: _keyForLyricLine(i),
                    onTap: line.timestamp != null
                        ? () => provider.seek(line.timestamp!)
                        : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      margin: const EdgeInsets.symmetric(vertical: 3.5),
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: isActive ? 10 : 7,
                      ),
                      decoration: isActive
                          ? BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  activeSecondary.withValues(
                                    alpha: 0.36,
                                  ),
                                  activePrimary.withValues(alpha: 0.22),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: activePrimary.withValues(
                                  alpha: 0.65,
                                ),
                              ),
                            )
                          : null,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (isActive) ...[
                            const Icon(
                              Icons.equalizer_rounded,
                              size: 16,
                              color: Colors.amberAccent,
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: isActive
                                ? ShaderMask(
                                    blendMode: BlendMode.srcIn,
                                    shaderCallback: (bounds) => LinearGradient(
                                      colors: [
                                        Colors.amberAccent,
                                        activePrimary,
                                        Colors.white54,
                                      ],
                                      stops: [
                                        (fillRatio * 0.85).clamp(0.0, 1.0),
                                        fillRatio.clamp(0.0, 1.0),
                                        (fillRatio + 0.06).clamp(0.0, 1.0),
                                      ],
                                    ).createShader(bounds),
                                    child: Text(
                                      line.text,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: isLandscape ? 16.5 : 18,
                                        height: 1.35,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  )
                                : Text(
                                    line.text,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: isLandscape ? 14 : 15,
                                      height: 1.4,
                                      fontWeight: FontWeight.w500,
                                      color: isPast
                                          ? Colors.white38
                                          : Colors.white70,
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );

    if (isLandscape) {
      // Modern 2-Column Landscape Lyrics Studio:
      // Left: Track Info + Language Pills + Controls | Right: Full-Height Karaoke Reader
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 4,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SongArtwork(
                                    song: song,
                                    width: 52,
                                    height: 52,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        song.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        song.singers ??
                                            song.primaryArtists ??
                                            'Now Playing',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Colors.white60,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Back to Vinyl Player',
                                  onPressed: _toggleLyricsPage,
                                  icon: Icon(
                                    Icons.album_rounded,
                                    size: 20,
                                    color: theme.preset.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            statusAndActions,
                            const SizedBox(height: 6),
                            _ProgressBar(
                              audio: provider.audio,
                              displayPosition: provider.displayPosition,
                              displayDuration: provider.displayDuration,
                              activeColor: activePrimary,
                              onSeek: (pos) => provider.seek(pos),
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.skip_previous_rounded,
                                    color: Colors.white,
                                    size: 26,
                                  ),
                                  onPressed: _onPrev,
                                ),
                                const SizedBox(width: 8),
                                IconButton(
                                  padding: EdgeInsets.zero,
                                  icon: Icon(
                                    provider.audio.playing
                                        ? Icons.pause_circle_filled_rounded
                                        : Icons.play_circle_filled_rounded,
                                    color: theme.preset.primary,
                                    size: 40,
                                  ),
                                  onPressed: () => provider.togglePlay(),
                                ),
                                const SizedBox(width: 8),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.skip_next_rounded,
                                    color: Colors.white,
                                    size: 26,
                                  ),
                                  onPressed: _onNext,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 6,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.1),
                      ),
                    ),
                    child: lyricsReader,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Portrait Karaoke Lyrics View
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SongArtwork(song: song, width: 32, height: 32),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            song.singers ?? song.primaryArtists ?? 'Now Playing',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white60,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 26),
                      ),
                      onPressed: _toggleLyricsPage,
                      icon: const Icon(
                        Icons.album_rounded,
                        size: 16,
                        color: Colors.white70,
                      ),
                      label: const Text(
                        'Player',
                        style: TextStyle(fontSize: 11.5, color: Colors.white70),
                      ),
                    ),
                  ],
                ),
                if (_lyricsLines.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  statusAndActions,
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(child: lyricsReader),
          Row(
            children: [
              Expanded(
                child: _ProgressBar(
                  audio: provider.audio,
                  displayPosition: provider.displayPosition,
                  displayDuration: provider.displayDuration,
                  activeColor: activePrimary,
                  onSeek: (pos) => provider.seek(pos),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.skip_previous_rounded,
                  color: Colors.white,
                ),
                onPressed: _onPrev,
              ),
              IconButton(
                icon: Icon(
                  provider.audio.playing
                      ? Icons.pause_circle_filled_rounded
                      : Icons.play_circle_filled_rounded,
                  color: theme.preset.primary,
                  size: 36,
                ),
                onPressed: () => provider.togglePlay(),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                onPressed: _onNext,
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _openQueueSheet(BuildContext ctx) {
    showModalBottomSheet(
      context: ctx,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) {
        return Consumer<PlayerProvider>(
          builder: (context, prov, _) {
            final q = prov.queue;
            final curIndex = prov.queueIndex;
            return DraggableScrollableSheet(
              initialChildSize: 0.55,
              maxChildSize: 0.85,
              expand: false,
              builder: (context, scrollCtl) {
                return Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFF0E0E14),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                  ),
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Up Next (${q.length})',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (q.isNotEmpty)
                              TextButton(
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  prov.clearQueue();
                                },
                                child: const Text('Clear'),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ReorderableListView.builder(
                          scrollController: scrollCtl,
                          buildDefaultDragHandles: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          itemCount: q.length,
                          onReorderItem: (oldIndex, newIndex) =>
                              prov.moveQueueItem(oldIndex, newIndex),
                          itemBuilder: (ctx, i) {
                            final s = q[i];
                            final isCurrent = i == curIndex;
                            return Container(
                              key: ValueKey('q_${i}_${s.id}_${s.name}'),
                              decoration: const BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: Colors.white12,
                                    width: 0.5,
                                  ),
                                ),
                              ),
                              child: ListTile(
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: SongArtwork(
                                    song: s,
                                    width: 48,
                                    height: 48,
                                  ),
                                ),
                                title: Text(
                                  s.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isCurrent
                                        ? Colors.amberAccent
                                        : Colors.white,
                                    fontWeight: isCurrent
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                                subtitle: Text(
                                  s.primaryArtists ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white60),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    isCurrent
                                        ? const Icon(
                                            Icons.equalizer,
                                            color: Colors.amberAccent,
                                          )
                                        : IconButton(
                                            icon: const Icon(
                                              Icons.close,
                                              color: Colors.white38,
                                              size: 18,
                                            ),
                                            onPressed: () => prov.removeAt(i),
                                          ),
                                    ReorderableDragStartListener(
                                      index: i,
                                      child: const Padding(
                                        padding: EdgeInsets.only(left: 4),
                                        child: Icon(
                                          Icons.drag_handle_rounded,
                                          color: Colors.white38,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  prov.playAtIndex(i);
                                },
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _GlassCard extends StatelessWidget {
  final Widget child;

  const _GlassCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _RotatingDisc extends StatelessWidget {
  final double size;
  final Song song;
  final AnimationController rotationController;

  const _RotatingDisc({
    required this.size,
    required this.song,
    required this.rotationController,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: rotationController,
      builder: (ctx, child) {
        final angle = rotationController.value * 2 * math.pi;
        return Transform.rotate(angle: angle, child: child);
      },
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [Color(0xFF0A0A0A), Color(0xFF111111), Color(0xFF0A0A0A)],
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 16,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(size: Size(size, size), painter: _GroovePainter()),
            Container(
              width: size * 0.62,
              height: size * 0.62,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.grey[900],
                boxShadow: const [
                  BoxShadow(color: Colors.black54, blurRadius: 4),
                ],
              ),
              child: ClipOval(
                child: SongArtwork(
                  song: song,
                  iconSize: 48,
                ),
              ),
            ),
            Container(
              width: size * 0.06,
              height: size * 0.06,
              decoration: BoxDecoration(
                color: Colors.black,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white24, width: 1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NeedleWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 140,
      height: 180,
      child: Stack(
        alignment: Alignment.topLeft,
        children: [
          Positioned(
            left: 16,
            top: 20,
            child: Container(
              width: 6,
              height: 120,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(4),
                boxShadow: const [
                  BoxShadow(color: Colors.black45, blurRadius: 4),
                ],
              ),
            ),
          ),
          Positioned(
            left: 8,
            top: 6,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: Colors.black,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white24),
              ),
            ),
          ),
          Positioned(
            left: 16,
            top: 120,
            child: Container(
              width: 34,
              height: 18,
              decoration: BoxDecoration(
                color: Colors.blueGrey[900],
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Center(
                child: Icon(Icons.album, size: 12, color: Colors.white70),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroovePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white10
      ..strokeWidth = 0.6;
    for (
      double r = size.width * 0.1;
      r < size.width * 0.48;
      r += size.width * 0.03
    ) {
      canvas.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ProgressBar extends StatelessWidget {
  final AudioPlayer audio;
  final Duration displayPosition;
  final Duration displayDuration;
  final Color? activeColor;
  final Function(Duration) onSeek;

  const _ProgressBar({
    required this.audio,
    required this.onSeek,
    this.displayPosition = Duration.zero,
    this.displayDuration = Duration.zero,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration?>(
      stream: audio.positionStream,
      builder: (context, snapshotPos) {
        final pos = (snapshotPos.hasData &&
                audio.processingState != ProcessingState.idle)
            ? snapshotPos.data!
            : displayPosition;
        final total = audio.duration ?? displayDuration;
        final maxSeconds = total.inSeconds > 0
            ? total.inSeconds.toDouble()
            : 1.0;
        final curSeconds = pos.inSeconds.toDouble().clamp(0.0, maxSeconds);

        return Column(
          children: [
            Slider.adaptive(
              min: 0.0,
              max: maxSeconds,
              activeColor: activeColor,
              value: curSeconds <= maxSeconds ? curSeconds : maxSeconds,
              onChanged: (v) => onSeek(Duration(seconds: v.toInt())),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _fmt(Duration(seconds: curSeconds.toInt())),
                    style: const TextStyle(color: Colors.white70),
                  ),
                  Text(
                    _fmt(total),
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static String _fmt(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}

class _ControlsRow extends StatelessWidget {
  final VoidCallback onPlayPause;
  final Future<void> Function() onPrev;
  final Future<void> Function() onNext;
  final AudioPlayer audio;

  const _ControlsRow({
    required this.onPlayPause,
    required this.onPrev,
    required this.onNext,
    required this.audio,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
            onPressed: onPrev,
            iconSize: 40,
            tooltip: 'Previous',
          ),
          const SizedBox(width: 18),
          FloatingActionButton(
            backgroundColor: Colors.white,
            onPressed: onPlayPause,
            child: StreamBuilder<PlayerState>(
              stream: audio.playerStateStream,
              builder: (ctx, snap) {
                final playing = snap.data?.playing ?? false;
                final processing = snap.data?.processingState;
                if (processing == ProcessingState.loading ||
                    processing == ProcessingState.buffering) {
                  return const SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.black,
                    ),
                  );
                }
                return Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: Colors.black,
                  size: 36,
                );
              },
            ),
          ),
          const SizedBox(width: 18),
          IconButton(
            icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
            onPressed: onNext,
            iconSize: 40,
            tooltip: 'Next',
          ),
        ],
      ),
    );
  }
}
