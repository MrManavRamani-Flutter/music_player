import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/lyrics_service.dart';
import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
import 'app_snackbar.dart';
import 'neon_pulse_loader.dart';

Future<void> showSyncedLyricsSheet(BuildContext context, Song song) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF140C1F),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _SyncedLyricsSheetBody(song: song),
  );
}

class _SyncedLyricsSheetBody extends StatefulWidget {
  final Song song;

  const _SyncedLyricsSheetBody({required this.song});

  @override
  State<_SyncedLyricsSheetBody> createState() => _SyncedLyricsSheetBodyState();
}

class _SyncedLyricsSheetBodyState extends State<_SyncedLyricsSheetBody> {
  final ScrollController _scrollCtrl = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};

  String? _rawLyrics;
  bool _loading = true;
  int _lastAutoScrolledIdx = -1;
  int _syncOffsetMs = 0;

  GlobalKey _keyForLine(int idx) =>
      _lineKeys.putIfAbsent(idx, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _loadInitialLyrics();
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitialLyrics() async {
    setState(() => _loading = true);
    final results = await Future.wait([
      LyricsService.instance.resolveLyricsForSong(widget.song),
      LyricsService.instance.getOffsetMsForSong(widget.song),
    ]);
    if (!mounted) return;
    final raw = results[0] as String?;
    final offsetMs = results[1] as int;
    if (raw != null && raw.isNotEmpty) {
      context.read<LibraryProvider>().saveSongLyrics(widget.song, raw);
    }
    _lineKeys.clear();
    _lastAutoScrolledIdx = -1;
    setState(() {
      _rawLyrics = raw;
      _syncOffsetMs = offsetMs;
      _loading = false;
    });
  }

  Future<void> _nudgeSyncOffset(int deltaMs) async {
    final next = deltaMs == 0 ? 0 : (_syncOffsetMs + deltaMs).clamp(-10000, 10000);
    setState(() {
      _syncOffsetMs = next;
      _lastAutoScrolledIdx = -1;
    });
    await LyricsService.instance.setOffsetMsForSong(widget.song, next);
  }

  void _maybeAutoScroll(int activeIdx, int totalLines) {
    if (activeIdx < 0 || activeIdx == _lastAutoScrolledIdx) return;
    final ctx = _lineKeys[activeIdx]?.currentContext;
    if (ctx != null) {
      _lastAutoScrolledIdx = activeIdx;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.35,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    if (_scrollCtrl.hasClients && totalLines > 0) {
      final pos = _scrollCtrl.position;
      final avgExtent = ((pos.maxScrollExtent + pos.viewportDimension) / totalLines)
          .clamp(40.0, 96.0);
      final targetOffset =
          (activeIdx * avgExtent - pos.viewportDimension * 0.34).clamp(
            0.0,
            pos.maxScrollExtent,
          );
      if ((pos.pixels - targetOffset).abs() > 24) {
        _scrollCtrl.jumpTo(targetOffset);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final theme = context.watch<ThemeProvider>();
    final isCurrentSong =
        player.current?.id == widget.song.id ||
        player.current?.name == widget.song.name;

    final durSecs =
        widget.song.duration ??
        (isCurrentSong ? player.audio.duration?.inSeconds : null);
    final lines = (_rawLyrics != null && _rawLyrics!.isNotEmpty)
        ? LyricsService.instance.parseLines(
            _rawLyrics!,
            totalDurationSeconds: durSecs,
          )
        : const <LrcLine>[];
    final hasTimestamps = lines.any((l) => l.timestamp != null);
    final isEstimated = lines.isNotEmpty && lines.first.isEstimated;

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      expand: false,
      builder: (ctx, _) => Padding(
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
            Row(
              children: [
                Icon(Icons.lyrics_rounded, color: theme.preset.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.song.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        widget.song.singers ??
                            widget.song.primaryArtists ??
                            'Original Lyrics',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.white60,
                        ),
                      ),
                    ],
                  ),
                ),
                if (lines.isNotEmpty)
                  IconButton(
                    tooltip: 'Copy Lyrics',
                    icon: const Icon(
                      Icons.copy_rounded,
                      size: 19,
                      color: Colors.white70,
                    ),
                    onPressed: () async {
                      final plain = LyricsService.instance.toPlainText(lines);
                      await Clipboard.setData(
                        ClipboardData(text: '${widget.song.name}\n\n$plain'),
                      );
                      if (ctx.mounted) {
                        showAppSnackBar(
                          ctx,
                          'Original lyrics copied',
                          icon: Icons.copy_rounded,
                        );
                      }
                    },
                  ),
              ],
            ),
            if (hasTimestamps && isCurrentSong) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () => _nudgeSyncOffset(-500),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              '-0.5s',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: _syncOffsetMs != 0
                              ? () => _nudgeSyncOffset(0)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: Text(
                              _syncOffsetMs == 0
                                  ? 'Sync'
                                  : '${_syncOffsetMs > 0 ? '+' : ''}${(_syncOffsetMs / 1000).toStringAsFixed(1)}s',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: _syncOffsetMs != 0
                                    ? Colors.amberAccent
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: () => _nudgeSyncOffset(500),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              '+0.5s',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: (isEstimated
                              ? Colors.amberAccent
                              : Colors.greenAccent)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: (isEstimated
                                ? Colors.amberAccent
                                : Colors.greenAccent)
                            .withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      isEstimated ? 'AUTO SYNC' : 'LIVE SYNC',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: isEstimated
                            ? Colors.amberAccent
                            : Colors.greenAccent,
                      ),
                    ),
                  ),
                ],
              ),
            ],

            const Divider(color: Colors.white12, height: 18),

            Expanded(
              child: _loading
                  ? Center(
                      child: NeonPulseLoader(
                        size: 64,
                        primaryColor: theme.preset.primary,
                        secondaryColor: theme.preset.secondary,
                        label: 'Fetching original lyrics...',
                      ),
                    )
                  : lines.isEmpty
                  ? const Center(
                      child: Text(
                        'Original lyrics not available for this track.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white60),
                      ),
                    )
                  : StreamBuilder<Duration?>(
                      stream: isCurrentSong
                          ? player.audio.positionStream
                          : const Stream.empty(),
                      builder: (context, snap) {
                        final pos = snap.data ?? player.displayPosition;
                        final activeIdx = (hasTimestamps && isCurrentSong)
                            ? LyricsService.instance.activeLineIndex(
                                lines,
                                pos,
                                syncOffsetMs: _syncOffsetMs,
                              )
                            : -1;
                        if (activeIdx >= 0) {
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => _maybeAutoScroll(activeIdx, lines.length),
                          );
                        }

                        return ListView.builder(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: lines.length,
                          itemBuilder: (_, i) {
                            final line = lines[i];
                            final isActive = i == activeIdx;

                            return GestureDetector(
                              key: _keyForLine(i),
                              onTap: (line.timestamp != null && isCurrentSong)
                                  ? () => player.seek(line.timestamp!)
                                  : null,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                  horizontal: 10,
                                ),
                                margin: const EdgeInsets.only(bottom: 4),
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? theme.preset.primary.withValues(
                                          alpha: 0.16,
                                        )
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  line.text,
                                  style: TextStyle(
                                    fontSize: isActive ? 17.5 : 15,
                                    height: 1.45,
                                    fontWeight: isActive
                                        ? FontWeight.bold
                                        : FontWeight.w400,
                                    color: isActive
                                        ? Colors.amberAccent
                                        : (activeIdx >= 0 && i < activeIdx
                                              ? Colors.white54
                                              : Colors.white.withValues(
                                                  alpha: 0.88,
                                                )),
                                  ),
                                ),
                              ),
                            );
                          },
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
