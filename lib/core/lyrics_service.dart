import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  static const String _offsetPrefix = 'lyrics_offset_ms_v1_';

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      headers: const {'User-Agent': 'FriendMusicApp/1.0'},
    ),
  );

  final Map<String, String> _rawLyricsCache = {};

  static final RegExp _lrcTagRegex = RegExp(
    r'\[(\d{1,2}):(\d{2})(?:[\.:](\d{1,3}))?\]',
  );
  static final RegExp _offsetTagRegex = RegExp(
    r'^\[offset:\s*([+-]?\d+)\s*\]$',
    caseSensitive: false,
  );
  static final RegExp _metaTagRegex = RegExp(
    r'^\[(ar|ti|al|au|by|length|re|ve):.*\]$',
    caseSensitive: false,
  );

  static bool hasSyncedTimestamps(String? raw) =>
      raw != null && _lrcTagRegex.hasMatch(raw);

  String _cleanTitle(String raw) {
    return raw
        .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<int> getOffsetMsForSong(Song song) async {
    final key = song.id.isNotEmpty ? song.id : song.name;
    try {
      final sp = await SharedPreferences.getInstance();
      return sp.getInt('$_offsetPrefix$key') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> setOffsetMsForSong(Song song, int offsetMs) async {
    final key = song.id.isNotEmpty ? song.id : song.name;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt('$_offsetPrefix$key', offsetMs.clamp(-10000, 10000));
    } catch (_) {}
  }

  /// Auto-fetches original synced LRC or plain lyrics from LRCLIB, falling back to JioSaavn.
  /// If cached `song.lyrics` only contains plain text (no `[mm:ss]` tags), still tries
  /// LRCLIB to upgrade to true synced timestamps cleanly.
  Future<String?> resolveLyricsForSong(Song song) async {
    final existing = song.lyrics?.trim();
    if (existing != null && existing.isNotEmpty && hasSyncedTimestamps(existing)) {
      return existing;
    }

    final cacheKey = song.id.isNotEmpty ? song.id : song.name;
    final memCached = _rawLyricsCache[cacheKey];
    if (memCached != null && hasSyncedTimestamps(memCached)) {
      return memCached;
    }

    final cleanName = _cleanTitle(song.name);
    final artist = _cleanTitle(
      song.singers ?? song.primaryArtists ?? '',
    ).split(',').first.trim();
    String? plainFallback =
        (existing != null && existing.isNotEmpty) ? existing : memCached;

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
        if (synced != null && synced.isNotEmpty) {
          _rawLyricsCache[cacheKey] = synced;
          return synced;
        }
        if ((plainFallback == null || plainFallback.isEmpty) &&
            plain != null &&
            plain.isNotEmpty) {
          plainFallback = plain;
        }
      }
    } catch (e) {
      debugPrint('LRCLIB get skipped: $e');
    }

    // 2. Try fuzzy LRCLIB `/api/search`, scoring synced results by duration match
    // so remix / live / short versions don't drift behind or ahead of the track.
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
        final syncedItems = list
            .where((item) => (item['syncedLyrics']?.toString().trim() ?? '').isNotEmpty)
            .toList();

        Map? bestSynced;
        if (syncedItems.isNotEmpty) {
          if (song.duration != null && song.duration! > 0) {
            syncedItems.sort((a, b) {
              final da = (a['duration'] as num?)?.toDouble() ?? 9999.0;
              final db = (b['duration'] as num?)?.toDouble() ?? 9999.0;
              return (da - song.duration!).abs().compareTo(
                (db - song.duration!).abs(),
              );
            });
            final closestDur = (syncedItems.first['duration'] as num?)?.toDouble();
            // Reject synced versions differing by > 18s (e.g., radio edit vs extended cut)
            if (closestDur == null || (closestDur - song.duration!).abs() <= 18) {
              bestSynced = syncedItems.first;
            }
          } else {
            bestSynced = syncedItems.first;
          }
        }

        if (bestSynced != null) {
          final synced = bestSynced['syncedLyrics']!.toString().trim();
          _rawLyricsCache[cacheKey] = synced;
          return synced;
        }

        if (plainFallback == null || plainFallback.isEmpty) {
          final firstPlain = list.first['plainLyrics']?.toString().trim();
          if (firstPlain != null && firstPlain.isNotEmpty) {
            plainFallback = firstPlain;
          }
        }
      }
    } catch (e) {
      debugPrint('LRCLIB search skipped: $e');
    }

    // 3. Fallback to JioSaavn original lyrics endpoint if still missing
    if ((plainFallback == null || plainFallback.isEmpty) &&
        song.id.isNotEmpty &&
        song.hasLyrics) {
      final jioLyrics = await DownloadService.fetchCleanLyrics(song.id);
      if (jioLyrics != null && jioLyrics.isNotEmpty) {
        plainFallback = jioLyrics;
      }
    }

    if (plainFallback != null && plainFallback.isNotEmpty) {
      _rawLyricsCache[cacheKey] = plainFallback;
      return plainFallback;
    }

    return null;
  }

  /// Parses raw LRC (including `[offset:ms]` and multi-timestamp lines like `[00:20.00][01:30.00] Chorus`)
  /// or plain original lyrics into chronologically sorted [LrcLine] entries.
  /// For untimed plain lyrics, estimates realistic vocal pacing weighted by line length
  /// instead of stretching slowly across instrumental intros/outros.
  List<LrcLine> parseLines(String raw, {int? totalDurationSeconds}) {
    final lines = raw.split('\n');
    final timed = <LrcLine>[];
    final untimed = <LrcLine>[];
    int offsetTagMs = 0;

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      final offsetMatch = _offsetTagRegex.firstMatch(trimmed);
      if (offsetMatch != null) {
        offsetTagMs = int.tryParse(offsetMatch.group(1)!) ?? 0;
        continue;
      }
      if (_metaTagRegex.hasMatch(trimmed)) continue;

      final matches = _lrcTagRegex.allMatches(trimmed).toList();
      if (matches.isNotEmpty) {
        final cleanText = trimmed.replaceAll(_lrcTagRegex, '').trim();
        if (cleanText.isEmpty) continue;

        for (final match in matches) {
          final min = int.tryParse(match.group(1)!) ?? 0;
          final sec = int.tryParse(match.group(2)!) ?? 0;
          final fracStr = match.group(3) ?? '0';
          final ms = int.tryParse(fracStr.padRight(3, '0').substring(0, 3)) ?? 0;
          final rawMs = (min * 60 + sec) * 1000 + ms - offsetTagMs;
          timed.add(
            LrcLine(
              timestamp: Duration(milliseconds: rawMs < 0 ? 0 : rawMs),
              text: cleanText,
            ),
          );
        }
      } else {
        untimed.add(LrcLine(timestamp: null, text: trimmed));
      }
    }

    if (timed.isNotEmpty) {
      timed.sort(
        (a, b) => (a.timestamp ?? Duration.zero).compareTo(
          b.timestamp ?? Duration.zero,
        ),
      );
      return timed;
    }

    if (untimed.isEmpty) return const [];

    // Estimate realistic vocal pacing for plain text without timestamps:
    // keep per-line spans in natural vocal range (~1.8s–4.8s weighted by word length)
    // instead of over-stretching across long instrumental intros/outros.
    final int leadInMs =
        (totalDurationSeconds != null && totalDurationSeconds > 20)
        ? (totalDurationSeconds * 45).clamp(2500, 6500)
        : 3000;

    final rawWeights = <int>[];
    for (final l in untimed) {
      final words = l.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
      final estMs = (1100 + words * 390).clamp(1800, 4800);
      rawWeights.add(estMs);
    }

    final totalNaturalMs = rawWeights.fold<int>(0, (s, w) => s + w);
    double scale = 1.0;
    if (totalDurationSeconds != null && totalDurationSeconds > 20) {
      final maxVocalBudgetMs =
          ((totalDurationSeconds * 1000) - leadInMs - 5000).clamp(8000, 600000);
      if (totalNaturalMs > maxVocalBudgetMs) {
        scale = maxVocalBudgetMs / totalNaturalMs;
      } else {
        // Gentle expansion at most 1.18x so plain verses don't drag far behind the singer
        final minBudget = (totalDurationSeconds * 680).round();
        if (totalNaturalMs < minBudget) {
          scale = (minBudget / totalNaturalMs).clamp(1.0, 1.18);
        }
      }
    }

    int cursorMs = leadInMs;
    final estimated = <LrcLine>[];
    for (var i = 0; i < untimed.length; i++) {
      estimated.add(
        LrcLine(
          timestamp: Duration(milliseconds: cursorMs),
          text: untimed[i].text,
          isEstimated: true,
        ),
      );
      cursorMs += (rawWeights[i] * scale).round();
    }
    return estimated;
  }

  /// Extracts clean plain text (stripping LRC timestamps) for copy/share actions.
  String toPlainText(List<LrcLine> lines) =>
      lines.map((l) => l.text).where((t) => t.isNotEmpty).join('\n');

  /// Finds the index of the active lyric line for [position] + optional [syncOffsetMs].
  /// Includes a slight +150ms anticipation lead so highlights align with audio output.
  int activeLineIndex(
    List<LrcLine> lines,
    Duration position, {
    int syncOffsetMs = 0,
  }) {
    final effectiveMs = position.inMilliseconds + syncOffsetMs + 150;
    final effectivePos = Duration(milliseconds: effectiveMs < 0 ? 0 : effectiveMs);
    int active = -1;
    for (var i = 0; i < lines.length; i++) {
      final ts = lines[i].timestamp;
      if (ts != null && ts <= effectivePos) {
        active = i;
      }
    }
    return active;
  }
}
