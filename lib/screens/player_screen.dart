import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:just_audio/just_audio.dart';
import 'package:marquee/marquee.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/audio_route_service.dart';
import '../core/permission_service.dart';
import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../widgets/audio_output_sheet.dart';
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

  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration?>? _durationSub;

  bool _isBuffering = false;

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

    _playerStateSub?.cancel();
    _playerStateSub = audio.playerStateStream.listen((state) {
      final playing = state.playing;
      final processing = state.processingState;
      final buffering =
          processing == ProcessingState.buffering ||
          processing == ProcessingState.loading;

      if (mounted) {
        setState(() => _isBuffering = buffering);
      }

      if (playing && !_isBuffering) {
        _startRotation();
        _needleController.forward();
      } else {
        _needleController.reverse();
        _stopRotation();
      }
    });

    _durationSub?.cancel();
    _durationSub = audio.durationStream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _playerStateSub?.cancel();
    _durationSub?.cancel();
    _rotationController.dispose();
    _needleController.dispose();
    super.dispose();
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No downloadable audio URL available.')),
      );
      return;
    }

    await PermissionService.instance.ensureDownloadPermission();
    if (!mounted) return;
    final library = context.read<LibraryProvider>();
    final saved = await library.downloadSongWithProgress(song);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved != null
              ? 'Downloaded "${song.name}" offline'
              : 'Failed to download "${song.name}"',
        ),
      ),
    );
  }

  void _openLyricsSheet(BuildContext ctx, Song song) {
    final playerProv = ctx.read<PlayerProvider>();
    showModalBottomSheet<void>(
      context: ctx,
      backgroundColor: const Color(0xFF140C1F),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollCtrl) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                song.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              Text(
                song.singers ?? song.primaryArtists ?? 'Lyrics',
                style: const TextStyle(fontSize: 13, color: Colors.white60),
              ),
              const Divider(color: Colors.white12, height: 24),
              Expanded(
                child: FutureBuilder<String?>(
                  future: playerProv.fetchLyricsForCurrent(),
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting &&
                        (song.lyrics == null || song.lyrics!.isEmpty)) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final text = snap.data ?? song.lyrics;
                    if (text == null || text.trim().isEmpty) {
                      return const Center(
                        child: Text(
                          'Lyrics not available for this song.',
                          style: TextStyle(color: Colors.white60),
                        ),
                      );
                    }
                    return SingleChildScrollView(
                      controller: scrollCtrl,
                      child: Text(
                        text,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.65,
                          color: Colors.white,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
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
    if (parts.isEmpty) return 'Unknown Song';
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    final Song? current = provider.current;
    final bool loading = provider.loading;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: const BackButton(color: Colors.white),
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
              tooltip: 'Lyrics',
              icon: Icon(
                Icons.lyrics_rounded,
                color: (current.lyrics != null && current.lyrics!.isNotEmpty)
                    ? Colors.purpleAccent
                    : Colors.white70,
              ),
              onPressed: () => _openLyricsSheet(context, current),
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
                  child: Container(color: Colors.black.withValues(alpha: 0.45)),
                ),

                SafeArea(
                  child: Column(
                    children: [
                      const SizedBox(height: 12),

                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: _GlassCard(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: SongArtwork(
                                  song: current,
                                  width: 84,
                                  height: 84,
                                  iconSize: 36,
                                ),
                              ),

                              const SizedBox(width: 12),

                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      current.name,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 6),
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
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      height: 20,
                                      child: Marquee(
                                        text: buildSongDescription(current),
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                        velocity: 34.0,
                                        blankSpace: 50.0,
                                        pauseAfterRound: const Duration(
                                          seconds: 1,
                                        ),
                                        startPadding: 6.0,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Container(
                                width: 72,
                                height: 84,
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
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Tooltip(
                                          message: 'Open Playlist',
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 44,
                                              minHeight: 44,
                                            ),
                                            onPressed: () =>
                                                _openQueueSheet(context),
                                            icon: const Icon(
                                              Icons.queue_music_rounded,
                                              color: Colors.white,
                                              size: 26,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Queue (${provider.queue.length})',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 10.5,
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
                        ),
                      ),

                      const SizedBox(height: 18),

                      Expanded(
                        child: Center(
                          child: LayoutBuilder(
                            builder: (ctx, constraints) {
                              final size =
                                  math.min(
                                    constraints.maxWidth,
                                    constraints.maxHeight,
                                  ) *
                                  0.72;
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
                                                    const Color(
                                                      0xFFFF2E93,
                                                    ).withValues(
                                                      alpha: activeGlow,
                                                    ),
                                                    const Color(
                                                      0xFF7C4DFF,
                                                    ).withValues(
                                                      alpha: activeGlow * 0.6,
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
                        ),
                      ),

                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: _ProgressBar(
                          audio: provider.audio,
                          onSeek: (pos) => provider.seek(pos),
                        ),
                      ),

                      _ControlsRow(
                        onPlayPause: () => provider.togglePlay(),
                        onPrev: () async {
                          if (loading) return;
                          await _onPrev();
                        },
                        onNext: () async {
                          if (loading) return;
                          await _onNext();
                        },
                        audio: provider.audio,
                      ),

                      const SizedBox(height: 6),

                      // System / Buds Volume Slider
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: ValueListenableBuilder<double>(
                          valueListenable:
                              AudioRouteService.instance.volumeNotifier,
                          builder: (_, vol, _) => Row(
                            children: [
                              Icon(
                                vol <= 0.01
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_down_rounded,
                                size: 20,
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
                                    activeColor: Colors.purpleAccent,
                                    inactiveColor: Colors.white24,
                                    onChanged: (v) => AudioRouteService
                                        .instance
                                        .setSystemVolume(v),
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.volume_up_rounded,
                                size: 20,
                                color: Colors.white60,
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 12),
                    ],
                  ),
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
                        child: ListView.separated(
                          controller: scrollCtl,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          itemCount: q.length,
                          separatorBuilder: (_, _) =>
                              const Divider(color: Colors.white12, height: 8),
                          itemBuilder: (ctx, i) {
                            final s = q[i];
                            final isCurrent = i == curIndex;
                            return ListTile(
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
                              trailing: isCurrent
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
                              onTap: () {
                                Navigator.of(ctx).pop();
                                prov.playAtIndex(i);
                              },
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
  final Function(Duration) onSeek;

  const _ProgressBar({required this.audio, required this.onSeek});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration?>(
      stream: audio.positionStream,
      builder: (context, snapshotPos) {
        final pos = snapshotPos.data ?? Duration.zero;
        final total = audio.duration ?? Duration.zero;
        final maxSeconds = total.inSeconds > 0
            ? total.inSeconds.toDouble()
            : 1.0;
        final curSeconds = pos.inSeconds.toDouble().clamp(0.0, maxSeconds);

        return Column(
          children: [
            Slider.adaptive(
              min: 0.0,
              max: maxSeconds,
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
