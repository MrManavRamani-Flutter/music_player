import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../model/song.dart';
import 'download_service.dart';

class LrcLine {
  final Duration? timestamp;
  final String text;
  final bool isEstimated;

  const LrcLine({
    required this.timestamp,
    required this.text,
    this.isEstimated = false,
  });
}

class LyricsService {
  LyricsService._();

  static final LyricsService instance = LyricsService._();

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      headers: const {'User-Agent': 'FriendMusicApp/1.0'},
    ),
  );

  final Map<String, String> _rawLyricsCache = {};

  static final RegExp _lrcLineRegex = RegExp(
    r'^\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)$',
  );

  String _cleanTitle(String raw) {
    return raw
        .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Auto-fetches original synced LRC or plain lyrics from LRCLIB, falling back to JioSaavn.
  Future<String?> resolveLyricsForSong(Song song) async {
    if (song.lyrics != null && song.lyrics!.trim().isNotEmpty) {
      return song.lyrics;
    }

    final cacheKey = song.id.isNotEmpty ? song.id : song.name;
    if (_rawLyricsCache.containsKey(cacheKey)) {
      return _rawLyricsCache[cacheKey];
    }

    final cleanName = _cleanTitle(song.name);
    final artist = _cleanTitle(
      song.singers ?? song.primaryArtists ?? '',
    ).split(',').first.trim();

    // 1. Try exact LRCLIB `/api/get`
    try {
      final res = await _dio.get<dynamic>(
        'https://lrclib.net/api/get',
        queryParameters: {
          'track_name': cleanName,
          if (artist.isNotEmpty) 'artist_name': artist,
          if (song.albumName != null && song.albumName!.isNotEmpty)
            'album_name': _cleanTitle(song.albumName!),
          if (song.duration != null && song.duration! > 0)
            'duration': song.duration,
        },
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (res.statusCode == 200 && res.data is Map) {
        final data = res.data as Map;
        final synced = data['syncedLyrics']?.toString().trim();
        final plain = data['plainLyrics']?.toString().trim();
        final picked = (synced != null && synced.isNotEmpty)
            ? synced
            : (plain != null && plain.isNotEmpty ? plain : null);
        if (picked != null) {
          _rawLyricsCache[cacheKey] = picked;
          return picked;
        }
      }
    } catch (e) {
      debugPrint('LRCLIB get skipped: $e');
    }

    // 2. Try fuzzy LRCLIB `/api/search`
    try {
      final q = artist.isNotEmpty ? '$cleanName $artist' : cleanName;
      final res = await _dio.get<dynamic>(
        'https://lrclib.net/api/search',
        queryParameters: {'q': q},
      );
      if (res.statusCode == 200 &&
          res.data is List &&
          (res.data as List).isNotEmpty) {
        final list = (res.data as List).whereType<Map>().toList();
        Map? best;
        for (final item in list) {
          final s = item['syncedLyrics']?.toString().trim();
          if (s != null && s.isNotEmpty) {
            best = item;
            break;
          }
        }
        best ??= list.first;
        final synced = best['syncedLyrics']?.toString().trim();
        final plain = best['plainLyrics']?.toString().trim();
        final picked = (synced != null && synced.isNotEmpty)
            ? synced
            : (plain != null && plain.isNotEmpty ? plain : null);
        if (picked != null) {
          _rawLyricsCache[cacheKey] = picked;
          return picked;
        }
      }
    } catch (e) {
      debugPrint('LRCLIB search skipped: $e');
    }

    // 3. Fallback to JioSaavn original lyrics endpoint if available
    if (song.id.isNotEmpty && song.hasLyrics) {
      final jioLyrics = await DownloadService.fetchCleanLyrics(song.id);
      if (jioLyrics != null && jioLyrics.isNotEmpty) {
        _rawLyricsCache[cacheKey] = jioLyrics;
        return jioLyrics;
      }
    }

    return null;
  }

  /// Parses raw LRC or plain original lyrics into [LrcLine] entries.
  /// If original lyrics have no timestamps, automatically generates smooth
  /// estimated karaoke timings across [totalDurationSeconds] so live fill &
  /// auto-scroll work seamlessly on every song.
  List<LrcLine> parseLines(String raw, {int? totalDurationSeconds}) {
    final lines = raw.split('\n');
    final result = <LrcLine>[];
    bool hasAnyRealTs = false;

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final match = _lrcLineRegex.firstMatch(trimmed);
      if (match != null) {
        final min = int.tryParse(match.group(1)!) ?? 0;
        final sec = int.tryParse(match.group(2)!) ?? 0;
        final fracStr = match.group(3) ?? '0';
        final ms = int.tryParse(fracStr.padRight(3, '0').substring(0, 3)) ?? 0;
        final text = match.group(4)?.trim() ?? '';
        if (text.isNotEmpty) {
          hasAnyRealTs = true;
          result.add(
            LrcLine(
              timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
              text: text,
            ),
          );
        }
      } else {
        result.add(LrcLine(timestamp: null, text: trimmed));
      }
    }

    if (!hasAnyRealTs && result.isNotEmpty) {
      final usableSeconds =
          (totalDurationSeconds != null && totalDurationSeconds > 12)
          ? (totalDurationSeconds - 8)
          : (result.length * 4);
      final leadInMs = 3500;
      final spanMs = ((usableSeconds * 1000) / result.length).clamp(2200, 9000);
      return [
        for (var i = 0; i < result.length; i++)
          LrcLine(
            timestamp: Duration(milliseconds: (leadInMs + i * spanMs).round()),
            text: result[i].text,
            isEstimated: true,
          ),
      ];
    }

    return result;
  }

  /// Extracts clean plain text (stripping LRC timestamps) for copy/share actions.
  String toPlainText(List<LrcLine> lines) =>
      lines.map((l) => l.text).where((t) => t.isNotEmpty).join('\n');

  /// Finds the index of the active lyric line for [position].
  int activeLineIndex(List<LrcLine> lines, Duration position) {
    int active = -1;
    for (var i = 0; i < lines.length; i++) {
      final ts = lines[i].timestamp;
      if (ts != null && ts <= position) {
        active = i;
      }
    }
    return active;
  }
}
