import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../model/song.dart';

class SongTile extends StatelessWidget {
  final Song song;
  final VoidCallback? onTap;
  final VoidCallback? onDownload;
  final VoidCallback? onFavoriteToggle;
  final bool isPlaying;
  final bool isDownloading;
  final double? downloadProgress;
  final bool isDownloaded;
  final bool isFavorite;
  final int playCount;

  const SongTile({
    required this.song,
    this.onTap,
    this.onDownload,
    this.onFavoriteToggle,
    this.isPlaying = false,
    this.isDownloading = false,
    this.downloadProgress,
    this.isDownloaded = false,
    this.isFavorite = false,
    this.playCount = 0,
    super.key,
  });

  String _formatDuration(int? seconds) {
    if (seconds == null || seconds <= 0) return '';
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final subtitleParts = <String>[];
    final artist = song.singers ?? song.primaryArtists;
    if (artist != null && artist.isNotEmpty) subtitleParts.add(artist);
    final dur = _formatDuration(song.duration);
    if (dur.isNotEmpty) subtitleParts.add(dur);
    if (playCount > 0) subtitleParts.add('${playCount}x');

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: isPlaying
          ? Colors.deepPurpleAccent.withValues(alpha: 0.22)
          : Colors.white.withValues(alpha: 0.07),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isPlaying
              ? Colors.purpleAccent.withValues(alpha: 0.65)
              : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 80,
          child: Row(
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(14),
                  bottomLeft: Radius.circular(14),
                ),
                child: (song.bestImage != null && song.bestImage!.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: song.bestImage!,
                        width: 80,
                        height: 80,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => Container(
                          width: 80,
                          height: 80,
                          color: Colors.grey[850],
                          child: const Icon(
                            Icons.music_note,
                            color: Colors.white38,
                          ),
                        ),
                        errorWidget: (_, _, _) => Container(
                          width: 80,
                          height: 80,
                          color: Colors.grey[850],
                          child: const Icon(
                            Icons.music_note,
                            color: Colors.white38,
                          ),
                        ),
                      )
                    : Container(
                        width: 80,
                        height: 80,
                        color: Colors.grey[850],
                        child: const Icon(
                          Icons.music_note,
                          color: Colors.white54,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (isDownloaded) ...[
                          const Icon(
                            Icons.offline_pin_rounded,
                            size: 15,
                            color: Colors.greenAccent,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            song.name,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                              color: isPlaying
                                  ? Colors.amberAccent
                                  : Colors.white,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitleParts.isNotEmpty
                          ? subtitleParts.join(' • ')
                          : '-',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (onFavoriteToggle != null)
                IconButton(
                  icon: Icon(
                    isFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: isFavorite ? Colors.pinkAccent : Colors.white54,
                    size: 20,
                  ),
                  onPressed: onFavoriteToggle,
                  tooltip: 'Favorite',
                ),
              if (isDownloading)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: downloadProgress,
                          strokeWidth: 2.5,
                          color: Colors.purpleAccent,
                          backgroundColor: Colors.white12,
                        ),
                        if (downloadProgress != null)
                          Text(
                            '${(downloadProgress! * 100).round()}%',
                            style: const TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              else if (onDownload != null && !isDownloaded)
                IconButton(
                  icon: const Icon(
                    Icons.download_rounded,
                    color: Colors.white70,
                  ),
                  onPressed: onDownload,
                  tooltip: 'Download',
                ),
              IconButton(
                onPressed: onTap,
                icon: Icon(
                  isPlaying
                      ? Icons.equalizer_rounded
                      : Icons.play_circle_outline_rounded,
                  color: isPlaying ? Colors.amberAccent : Colors.white,
                ),
                tooltip: 'Play',
              ),
              const SizedBox(width: 2),
            ],
          ),
        ),
      ),
    );
  }
}
