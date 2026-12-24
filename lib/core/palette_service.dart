import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../model/song.dart' show Song;

class AdaptivePalette {
  final Color dominant;
  final Color accent;

  const AdaptivePalette({required this.dominant, required this.accent});
}

/// Fast, zero-dependency album art color extractor using downscaled 24x24 RGBA pixels.
class PaletteService {
  PaletteService._();

  static final PaletteService instance = PaletteService._();

  static const int _maxCache = 60;
  final Map<String, AdaptivePalette> _cache = {};
  final Map<String, Future<AdaptivePalette?>> _inFlight = {};

  String _keyForSong(Song song) {
    final local = song.localImagePath;
    if (local != null && local.isNotEmpty) return 'file:$local';
    final net = song.bestImage;
    if (net != null && net.isNotEmpty) return 'net:$net';
    return 'id:${song.id}';
  }

  AdaptivePalette? getCached(Song? song) {
    if (song == null) return null;
    return _cache[_keyForSong(song)];
  }

  Future<AdaptivePalette?> extractForSong(
    Song song, {
    required AdaptivePalette fallback,
  }) async {
    final key = _keyForSong(song);
    final cached = _cache[key];
    if (cached != null) return cached;

    if (_inFlight.containsKey(key)) {
      return _inFlight[key];
    }

    final future = _computePalette(song, key, fallback).whenComplete(() {
      _inFlight.remove(key);
    });
    _inFlight[key] = future;
    return future;
  }

  Future<AdaptivePalette?> _computePalette(
    Song song,
    String key,
    AdaptivePalette fallback,
  ) async {
    try {
      ImageProvider? baseProvider;
      final local = song.localImagePath;
      if (local != null && local.isNotEmpty && File(local).existsSync()) {
        baseProvider = FileImage(File(local));
      } else {
        final net = song.bestImage;
        if (net != null && net.isNotEmpty) {
          baseProvider = CachedNetworkImageProvider(net);
        }
      }
      if (baseProvider == null) return null;

      final resized = ResizeImage(baseProvider, width: 24, height: 24);
      final uiImage = await _loadUiImage(
        resized,
      ).timeout(const Duration(seconds: 3));
      if (uiImage == null) return null;

      final byteData = await uiImage.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      uiImage.dispose();
      if (byteData == null) return null;

      final extracted = extractFromRgbaBytes(byteData, fallback: fallback);
      if (_cache.length >= _maxCache && !_cache.containsKey(key)) {
        _cache.remove(_cache.keys.first);
      }
      _cache[key] = extracted;
      return extracted;
    } catch (_) {
      return null;
    }
  }

  Future<ui.Image?> _loadUiImage(ImageProvider provider) {
    final completer = Completer<ui.Image?>();
    final stream = provider.resolve(const ImageConfiguration());
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.complete(info.image.clone());
        }
        info.dispose();
      },
      onError: (Object error, StackTrace? st) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      },
    );
    stream.addListener(listener);
    return completer.future;
  }

  /// Extracts a high-contrast dark [dominant] backdrop and vibrant [accent] glow
  /// directly from raw RGBA pixel bytes.
  static AdaptivePalette extractFromRgbaBytes(
    ByteData rgbaBytes, {
    required AdaptivePalette fallback,
  }) {
    final length = rgbaBytes.lengthInBytes;
    if (length < 4) return fallback;

    double bestDomScore = -1.0;
    double bestAccentScore = -1.0;
    HSVColor? bestDomHsv;
    HSVColor? bestAccentHsv;

    final Map<int, int> hueBuckets = {};

    for (var offset = 0; offset + 3 < length; offset += 4) {
      final r = rgbaBytes.getUint8(offset);
      final g = rgbaBytes.getUint8(offset + 1);
      final b = rgbaBytes.getUint8(offset + 2);
      final a = rgbaBytes.getUint8(offset + 3);
      if (a < 120) continue;

      final hsv = HSVColor.fromColor(Color.fromARGB(255, r, g, b));
      final bucket = (hsv.hue / 24).floor();
      hueBuckets[bucket] = (hueBuckets[bucket] ?? 0) + 1;
    }

    for (var offset = 0; offset + 3 < length; offset += 4) {
      final r = rgbaBytes.getUint8(offset);
      final g = rgbaBytes.getUint8(offset + 1);
      final b = rgbaBytes.getUint8(offset + 2);
      final a = rgbaBytes.getUint8(offset + 3);
      if (a < 120) continue;

      final hsv = HSVColor.fromColor(Color.fromARGB(255, r, g, b));
      final bucket = (hsv.hue / 24).floor();
      final bucketWeight = (hueBuckets[bucket] ?? 1) / 30.0;

      // Dominant favors rich saturated tones without pure black/white extremes
      final lumaPenalty = (hsv.value < 0.12 || hsv.value > 0.92) ? 0.35 : 1.0;
      final domScore =
          (bucketWeight * 0.8 + hsv.saturation * 1.4) * lumaPenalty;
      if (domScore > bestDomScore) {
        bestDomScore = domScore;
        bestDomHsv = hsv;
      }

      // Accent strongly favors vibrant saturation + brightness
      final accentScore =
          hsv.saturation * 2.2 + hsv.value * 0.9 + bucketWeight * 0.3;
      if (accentScore > bestAccentScore) {
        bestAccentScore = accentScore;
        bestAccentHsv = hsv;
      }
    }

    if (bestDomHsv == null || bestAccentHsv == null) {
      return fallback;
    }

    final tunedDominant = HSVColor.fromAHSV(
      1.0,
      bestDomHsv.hue,
      bestDomHsv.saturation.clamp(0.32, 0.82),
      bestDomHsv.value.clamp(0.20, 0.42),
    ).toColor();

    final tunedAccent = HSVColor.fromAHSV(
      1.0,
      bestAccentHsv.hue,
      bestAccentHsv.saturation.clamp(0.55, 0.95),
      bestAccentHsv.value.clamp(0.75, 0.98),
    ).toColor();

    return AdaptivePalette(dominant: tunedDominant, accent: tunedAccent);
  }
}
