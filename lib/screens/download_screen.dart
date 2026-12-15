import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../model/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../widgets/song_artwork.dart';
import 'player_screen.dart';

class DownloadScreen extends StatelessWidget {
  const DownloadScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final songs = context.watch<LibraryProvider>().downloadedSongs;
    return Scaffold(
      appBar: AppBar(
        title: Text('Downloaded Songs (${songs.length})'),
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
    final deleted = await context.read<LibraryProvider>().deleteDownloadedSong(
      song,
    );
    if (!mounted) return;
    if (deleted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted "${song.name}"')),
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
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF140C1F),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        expand: false,
        builder: (ctx, scrollCtrl) => Padding(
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
              if ((song.singers ?? song.primaryArtists) != null)
                Text(
                  song.singers ?? song.primaryArtists!,
                  style: const TextStyle(fontSize: 13, color: Colors.white60),
                ),
              const Divider(color: Colors.white12, height: 24),
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollCtrl,
                  child: Text(
                    song.lyrics ?? 'No lyrics stored for this track.',
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.6,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final songs = library.downloadedSongs;

    return RefreshIndicator(
      onRefresh: library.refreshDownloadedIndex,
      child: songs.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 160),
                Center(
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
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${songs.length} Offline Tracks',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white70,
                        ),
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
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                    itemCount: songs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final s = songs[index];
                      final isCurrent =
                          player.current?.id == s.id ||
                          player.current?.localPath == s.localPath;
                      final file = s.localPath != null
                          ? File(s.localPath!)
                          : null;
                      final hasLyrics =
                          s.lyrics != null && s.lyrics!.isNotEmpty;

                      return Container(
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? Colors.deepPurpleAccent.withValues(alpha: 0.22)
                              : Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isCurrent
                                ? Colors.purpleAccent.withValues(alpha: 0.65)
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
                            child: SongArtwork(
                              song: s,
                              width: 52,
                              height: 52,
                            ),
                          ),
                          title: Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: isCurrent
                                  ? Colors.amberAccent
                                  : Colors.white,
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
                                        if (!snap.hasData) {
                                          return const SizedBox();
                                        }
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
                                          color: Colors.purpleAccent.withValues(
                                            alpha: 0.2,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: const Text(
                                          'Lyrics',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: Colors.purpleAccent,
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
                                  icon: const Icon(
                                    Icons.lyrics_rounded,
                                    size: 20,
                                    color: Colors.purpleAccent,
                                  ),
                                  onPressed: () => _showOfflineLyrics(s),
                                ),
                              IconButton(
                                tooltip: 'Play',
                                icon: Icon(
                                  isCurrent
                                      ? Icons.equalizer_rounded
                                      : Icons.play_arrow_rounded,
                                  color: isCurrent
                                      ? Colors.amberAccent
                                      : Colors.white,
                                ),
                                onPressed: () => _playOfflineQueue(songs, index),
                              ),
                              Builder(
                                builder: (btnCtx) => IconButton(
                                  tooltip: 'Share',
                                  icon: const Icon(
                                    Icons.share_rounded,
                                    size: 20,
                                  ),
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
            ),
    );
  }
}
