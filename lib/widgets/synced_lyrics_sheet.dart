import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/lyrics_service.dart';
import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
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

  LyricsLanguage _language = LyricsLanguage.hinglish;
  String? _rawLyrics;
  String? _displayLyrics;
  bool _loading = true;
  bool _translating = false;
  int _lastAutoScrolledIdx = -1;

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
    final raw = await LyricsService.instance.resolveLyricsForSong(widget.song);
    if (!mounted) return;
    _rawLyrics = raw;
    if (raw != null && raw.isNotEmpty) {
      context.read<LibraryProvider>().saveSongLyrics(widget.song, raw);
      await _applyLanguage(_language);
    } else {
      setState(() {
        _displayLyrics = null;
        _loading = false;
      });
    }
  }

  Future<void> _applyLanguage(LyricsLanguage lang) async {
    final raw = _rawLyrics;
    if (raw == null || raw.isEmpty) {
      setState(() {
        _language = lang;
        _loading = false;
      });
      return;
    }

    setState(() {
      _language = lang;
      _translating = true;
    });

    final cacheId = widget.song.id.isNotEmpty
        ? widget.song.id
        : widget.song.name;
    final converted = await LyricsService.instance.convertLyricsLanguage(
      cacheId,
      raw,
      lang,
      songLanguage: widget.song.language,
    );

    if (!mounted) return;
    _lineKeys.clear();
    _lastAutoScrolledIdx = -1;
    setState(() {
      _displayLyrics = converted;
      _loading = false;
      _translating = false;
    });
  }

  void _maybeAutoScroll(int activeIdx) {
    if (activeIdx < 0 || activeIdx == _lastAutoScrolledIdx) return;
    _lastAutoScrolledIdx = activeIdx;
    final ctx = _lineKeys[activeIdx]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.35,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final theme = context.watch<ThemeProvider>();
    final isCurrentSong =
        player.current?.id == widget.song.id ||
        player.current?.name == widget.song.name;

    final lines = (_displayLyrics != null && _displayLyrics!.isNotEmpty)
        ? LyricsService.instance.parseLines(_displayLyrics!)
        : const <LrcLine>[];
    final hasTimestamps = lines.any((l) => l.timestamp != null);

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
                            'Auto Synced Lyrics',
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
                if (hasTimestamps && isCurrentSong)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.greenAccent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.greenAccent.withValues(alpha: 0.5),
                      ),
                    ),
                    child: const Text(
                      'LIVE SYNC',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Colors.greenAccent,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // Language Switcher: Original / Hinglish / Hindi / English
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: LyricsLanguage.values.map((lang) {
                  final sel = _language == lang;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(lang.label),
                      selected: sel,
                      selectedColor: theme.preset.primary.withValues(
                        alpha: 0.45,
                      ),
                      backgroundColor: Colors.white.withValues(alpha: 0.06),
                      onSelected: (_) => _applyLanguage(lang),
                    ),
                  );
                }).toList(),
              ),
            ),

            const Divider(color: Colors.white12, height: 18),

            Expanded(
              child: _loading || _translating
                  ? Center(
                      child: NeonPulseLoader(
                        size: 64,
                        primaryColor: theme.preset.primary,
                        secondaryColor: theme.preset.secondary,
                        label: _translating
                            ? 'Converting to ${_language.label}...'
                            : 'Fetching synced lyrics...',
                      ),
                    )
                  : lines.isEmpty
                  ? const Center(
                      child: Text(
                        'Lyrics not available for this track (instrumental or unlisted).',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white60),
                      ),
                    )
                  : StreamBuilder<Duration?>(
                      stream: isCurrentSong
                          ? player.audio.positionStream
                          : const Stream.empty(),
                      builder: (context, snap) {
                        final pos = snap.data ?? Duration.zero;
                        final activeIdx = (hasTimestamps && isCurrentSong)
                            ? LyricsService.instance.activeLineIndex(lines, pos)
                            : -1;
                        if (activeIdx >= 0) {
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => _maybeAutoScroll(activeIdx),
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

