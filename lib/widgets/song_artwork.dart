import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../model/song.dart';

/// Displays the permanent local thumbnail file if available offline,
/// otherwise falls back to CachedNetworkImage or a music icon placeholder.
class SongArtwork extends StatelessWidget {
  final Song song;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double iconSize;

  const SongArtwork({
    required this.song,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.iconSize = 28,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final localThumb = song.localImagePath;
    if (localThumb != null &&
        localThumb.isNotEmpty &&
        File(localThumb).existsSync()) {
      return Image.file(
        File(localThumb),
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => _placeholder(),
      );
    }

    final url = song.bestImage;
    if (url != null && url.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: url,
        width: width,
        height: height,
        fit: fit,
        placeholder: (_, _) => _placeholder(),
        errorWidget: (_, _, _) => _placeholder(),
      );
    }

    return _placeholder();
  }

  Widget _placeholder() {
    return Container(
      width: width,
      height: height,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF2D124D), Color(0xFF160B29)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Icon(
        Icons.music_note_rounded,
        color: Colors.white60,
        size: iconSize,
      ),
    );
  }
}

