import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/download_service.dart';
import '../model/song.dart';
import '../providers/player_provider.dart';
import 'player_screen.dart';

class DownloadScreen extends StatefulWidget {
  const DownloadScreen({super.key});

  @override
  State<DownloadScreen> createState() => _DownloadScreenState();
}

class _DownloadScreenState extends State<DownloadScreen> {
  List<File> songs = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    loadDownloads();
  }

  Future<void> loadDownloads() async {
    setState(() => loading = true);
    final files = await DownloadService.getDownloadedSongs();
    if (!mounted) return;
    setState(() {
      songs = files;
      loading = false;
    });
  }

  String readableSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(1)} MB';
  }

  String _displayName(File file) {
    final raw = file.uri.pathSegments.last;
    return raw.replaceAll(RegExp(r'\.mp3$', caseSensitive: false), '');
  }

  Future<void> _playOfflineQueue(int startIndex) async {
    final localSongs = songs
        .map(
          (f) => Song.local(
            id: f.path,
            name: _displayName(f),
            filePath: f.path,
          ),
        )
        .toList();

    final player = context.read<PlayerProvider>();
    final nav = Navigator.of(context);
    await player.setQueue(localSongs, startIndex: startIndex, play: true);
    if (!mounted) return;
    nav.push(MaterialPageRoute(builder: (_) => const PlayerScreen()));
  }

  Future<void> _deleteSong(File file) async {
    final deleted = await DownloadService.deleteSong(file.path);
    if (!mounted) return;
    if (deleted) {
      await loadDownloads();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted "${_displayName(file)}"')),
      );
    }
  }

  Future<void> _shareSong(String path, BuildContext btnContext) async {
    final box = btnContext.findRenderObject() as RenderBox?;
    final origin = box != null
        ? box.localToGlobal(Offset.zero) & box.size
        : null;

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        text: 'Check out this song!',
        sharePositionOrigin: origin,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Downloaded Songs'), centerTitle: true),
      body: RefreshIndicator(
        onRefresh: loadDownloads,
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : songs.isEmpty
            ? ListView(
                children: const [
                  SizedBox(height: 180),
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
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: songs.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final file = songs[index];
                  final name = _displayName(file);

                  return Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    child: ListTile(
                      onTap: () => _playOfflineQueue(index),
                      leading: CircleAvatar(
                        backgroundColor: Colors.deepPurpleAccent.withValues(
                          alpha: 0.35,
                        ),
                        child: const Icon(
                          Icons.music_note,
                          color: Colors.white,
                        ),
                      ),
                      title: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: FutureBuilder<int>(
                        future: file.length(),
                        builder: (_, snap) {
                          if (!snap.hasData) return const SizedBox();
                          return Text(
                            readableSize(snap.data!),
                            style: const TextStyle(color: Colors.white60),
                          );
                        },
                      ),
                      trailing: Wrap(
                        spacing: 2,
                        children: [
                          IconButton(
                            tooltip: 'Play',
                            icon: const Icon(Icons.play_arrow_rounded),
                            onPressed: () => _playOfflineQueue(index),
                          ),
                          Builder(
                            builder: (btnCtx) => IconButton(
                              tooltip: 'Share',
                              icon: const Icon(Icons.share_rounded),
                              onPressed: () => _shareSong(file.path, btnCtx),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.redAccent,
                            ),
                            onPressed: () => _deleteSong(file),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
