import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../model/song.dart';

/// Displays the permanent local thumbnail file if available offline,
/// otherwise falls back to CachedNetworkImage or a music icon placeholder.
/// Avoids synchronous filesystem `existsSync()` inside `build()` to keep Android scrolling smooth.
class SongArtwork extends StatelessWidget {
  final Song song;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double iconSize;

  static final Set<String> _brokenLocalPaths = {};

  const SongArtwork({
    required this.song,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.iconSize = 28,
    super.key,
  });

  int? _decodeExtent(BuildContext context, double? logical) {
    if (logical == null || !logical.isFinite || logical <= 0) return null;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return (logical * dpr).round().clamp(120, 960);
  }

  @override
  Widget build(BuildContext context) {
    final targetW = _decodeExtent(context, width);
    final targetH = _decodeExtent(context, height);

    final localThumb = song.localImagePath;
    if (localThumb != null &&
        localThumb.isNotEmpty &&
        !_brokenLocalPaths.contains(localThumb)) {
      return Image.file(
        File(localThumb),
        width: width,
        height: height,
        fit: fit,
        cacheWidth: targetW,
        cacheHeight: targetH,
        errorBuilder: (_, _, _) {
          _brokenLocalPaths.add(localThumb);
          return _buildNetworkOrPlaceholder(targetW, targetH);
        },
      );
    }

    return _buildNetworkOrPlaceholder(targetW, targetH);
  }

  Widget _buildNetworkOrPlaceholder(int? targetW, int? targetH) {
    final url = song.bestImage;
    if (url != null && url.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: url,
        width: width,
        height: height,
        fit: fit,
        memCacheWidth: targetW,
        memCacheHeight: targetH,
        fadeInDuration: const Duration(milliseconds: 140),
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
