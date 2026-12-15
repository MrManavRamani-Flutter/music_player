import 'package:material_ui/material_ui.dart';

import '../model/song.dart';
import 'song_artwork.dart';

class SongTile extends StatelessWidget {
  final Song song;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDownload;
  final VoidCallback? onFavoriteToggle;
  final bool isPlaying;
  final bool isDownloading;
  final double? downloadProgress;
  final bool isDownloaded;
  final bool isFavorite;
  final int playCount;
  final int? indexBadge;

  const SongTile({
    required this.song,
    this.onTap,
    this.onLongPress,
    this.onDownload,
    this.onFavoriteToggle,
    this.isPlaying = false,
    this.isDownloading = false,
    this.downloadProgress,
    this.isDownloaded = false,
    this.isFavorite = false,
    this.playCount = 0,
    this.indexBadge,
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

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        gradient: isPlaying
            ? const LinearGradient(
                colors: [Color(0xFF4A148C), Color(0xFF280B4B)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              )
            : null,
        color: isPlaying ? null : Colors.white.withValues(alpha: 0.055),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isPlaying
              ? Colors.purpleAccent.withValues(alpha: 0.85)
              : Colors.white.withValues(alpha: 0.08),
          width: isPlaying ? 1.4 : 1.0,
        ),
        boxShadow: isPlaying
            ? [
                BoxShadow(
                  color: Colors.purpleAccent.withValues(alpha: 0.28),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 74),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                if (indexBadge != null)
                  SizedBox(
                    width: 30,
                    child: Center(
                      child: Text(
                        indexBadge!.toString().padLeft(2, '0'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: isPlaying
                              ? Colors.amberAccent
                              : Colors.white38,
                        ),
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SongArtwork(
                    song: song,
                    width: 58,
                    height: 58,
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
                              size: 14,
                              color: Colors.greenAccent,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: Text(
                              song.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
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
                      const SizedBox(height: 3),
                      Text(
                        subtitleParts.isNotEmpty
                            ? subtitleParts.join(' • ')
                            : '-',
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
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
                      color: isFavorite ? Colors.pinkAccent : Colors.white38,
                      size: 19,
                    ),
                    onPressed: onFavoriteToggle,
                    tooltip: 'Favorite',
                  ),
                if (isDownloading)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: SizedBox(
                      width: 30,
                      height: 30,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: downloadProgress,
                            strokeWidth: 2.3,
                            color: Colors.purpleAccent,
                            backgroundColor: Colors.white12,
                          ),
                          if (downloadProgress != null)
                            Text(
                              '${(downloadProgress! * 100).round()}%',
                              style: const TextStyle(
                                fontSize: 8,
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
                      color: Colors.white60,
                      size: 20,
                    ),
                    onPressed: onDownload,
                    tooltip: 'Download',
                  ),
                IconButton(
                  onPressed: onTap,
                  icon: Icon(
                    isPlaying
                        ? Icons.equalizer_rounded
                        : Icons.play_circle_fill_rounded,
                    color: isPlaying
                        ? Colors.amberAccent
                        : Colors.purpleAccent.withValues(alpha: 0.9),
                    size: 28,
                  ),
                  tooltip: 'Play',
                ),
                const SizedBox(width: 4),
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }
}
