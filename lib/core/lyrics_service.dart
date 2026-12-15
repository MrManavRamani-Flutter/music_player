import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:translator/translator.dart';

import '../model/song.dart';
import 'download_service.dart';

enum LyricsLanguage {
  original('Original'),
  hinglish('Hinglish'),
  hindi('Hindi'),
  english('English');

  final String label;
  const LyricsLanguage(this.label);
}

class LrcLine {
  final Duration? timestamp;
  final String text;

  const LrcLine({required this.timestamp, required this.text});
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

  final GoogleTranslator _translator = GoogleTranslator();
  final Map<String, String> _rawLyricsCache = {};
  final Map<String, String> _translatedCache = {};

  static final RegExp _lrcLineRegex = RegExp(
    r'^\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)$',
  );
  static final RegExp _devanagariRegex = RegExp(r'[\u0900-\u097F]');
  static final RegExp _romanHindiWordsRegex = RegExp(
    r'\b(hai|hain|nahi|nahin|tum|main|mein|dil|pyaar|pyar|ishq|zindagi|mera|meri|mere|tera|teri|tere|kya|kyun|kyon|ko|ke|ki|se|hum|humko|aaj|raat|khwab|yaad|saath|sath|hona|chahu|chahe|jaane|mile|bina|sanam|jaan|rab|khuda|mohabbat|aankhein|naina)\b',
    caseSensitive: false,
  );

  bool _isAlreadyRomanHindi(String rawLyrics, String? songLanguage) {
    final matches = _romanHindiWordsRegex.allMatches(rawLyrics).length;
    if (matches >= 2) return true;
    final lang = songLanguage?.trim().toLowerCase() ?? '';
    if (matches >= 1 &&
        (lang.contains('hindi') ||
            lang.contains('punjabi') ||
            lang.contains('urdu') ||
            lang.contains('hinglish'))) {
      return true;
    }
    return false;
  }

  /// Cleans song title by stripping "(From ...)" or "[Remix]" tags for better match rates.
  String _cleanTitle(String raw) {
    return raw
        .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Auto-fetches synced LRC or plain lyrics from LRCLIB, falling back to JioSaavn.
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
      if (res.statusCode == 200 && res.data is List && (res.data as List).isNotEmpty) {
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

    // 3. Fallback to JioSaavn lyrics endpoint if song ID is valid
    if (song.id.isNotEmpty && song.hasLyrics) {
      final jioLyrics = await DownloadService.fetchCleanLyrics(song.id);
      if (jioLyrics != null && jioLyrics.isNotEmpty) {
        _rawLyricsCache[cacheKey] = jioLyrics;
        return jioLyrics;
      }
    }

    return null;
  }

  /// Parses raw LRC or plain text into LrcLine entries.
  List<LrcLine> parseLines(String raw) {
    final lines = raw.split('\n');
    final result = <LrcLine>[];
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
    return result;
  }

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

  /// Converts lyrics (preserving LRC timestamps!) to Original, Hinglish, Hindi, or English.
  Future<String> convertLyricsLanguage(
    String cacheId,
    String rawLyrics,
    LyricsLanguage target, {
    String? songLanguage,
  }) async {
    if (target == LyricsLanguage.original) return rawLyrics;

    final key = '${cacheId}_${target.name}';
    if (_translatedCache.containsKey(key)) {
      return _translatedCache[key]!;
    }

    final lines = rawLyrics.split('\n');
    final timestamps = <String>[];
    final bodies = <String>[];

    for (final line in lines) {
      final match = _lrcLineRegex.firstMatch(line.trim());
      if (match != null) {
        final frac = match.group(3) != null ? '.${match.group(3)}' : '';
        timestamps.add('[${match.group(1)}:${match.group(2)}$frac] ');
        bodies.add(match.group(4)?.trim() ?? '');
      } else {
        timestamps.add('');
        bodies.add(line.trim());
      }
    }

    final hasDevanagari = _devanagariRegex.hasMatch(rawLyrics);
    List<String> convertedBodies;

    if (target == LyricsLanguage.hinglish) {
      if (hasDevanagari) {
        convertedBodies = bodies.map(transliterateDevanagariToHinglish).toList();
      } else if (_isAlreadyRomanHindi(rawLyrics, songLanguage)) {
        // Already clean Romanized Hindi/Hinglish — keep exact phrasing!
        convertedBodies = bodies;
      } else {
        // Foreign/English lyrics -> translate to Hindi, then transliterate to Hinglish
        final hiBodies = await _translateBatch(bodies, 'hi');
        convertedBodies = hiBodies
            .map(transliterateDevanagariToHinglish)
            .toList();
      }
    } else if (target == LyricsLanguage.hindi) {
      if (hasDevanagari) {
        convertedBodies = bodies;
      } else {
        convertedBodies = await _translateBatch(bodies, 'hi');
      }
    } else {
      // English
      convertedBodies = await _translateBatch(bodies, 'en');
    }

    final buffer = StringBuffer();
    for (var i = 0; i < bodies.length; i++) {
      final body = i < convertedBodies.length ? convertedBodies[i] : bodies[i];
      if (body.isEmpty && timestamps[i].isEmpty) continue;
      buffer.writeln('${timestamps[i]}$body');
    }

    final result = buffer.toString().trim();
    _translatedCache[key] = result;
    return result;
  }

  Future<List<String>> _translateBatch(
    List<String> bodies,
    String targetLang,
  ) async {
    const int chunkSize = 25;
    final output = List<String>.from(bodies);
    final nonEmptyIndices = <int>[];
    for (var i = 0; i < bodies.length; i++) {
      if (bodies[i].trim().isNotEmpty) nonEmptyIndices.add(i);
    }

    for (var start = 0; start < nonEmptyIndices.length; start += chunkSize) {
      final sliceIndices = nonEmptyIndices.sublist(
        start,
        (start + chunkSize).clamp(0, nonEmptyIndices.length),
      );
      final joined = sliceIndices.map((idx) => bodies[idx]).join('\n');
      try {
        final translation = await _translator.translate(joined, to: targetLang);
        final parts = translation.text.split('\n');
        for (var j = 0; j < sliceIndices.length && j < parts.length; j++) {
          output[sliceIndices[j]] = parts[j].trim();
        }
      } catch (e) {
        debugPrint('Translation batch error: $e');
      }
    }
    return output;
  }

  /// Transliterates Hindi Devanagari script into readable Roman Hinglish.
  static String transliterateDevanagariToHinglish(String input) {
    if (input.isEmpty || !_devanagariRegex.hasMatch(input)) return input;

    const vowels = <String, String>{
      'अ': 'a',
      'आ': 'aa',
      'इ': 'i',
      'ई': 'ee',
      'उ': 'u',
      'ऊ': 'oo',
      'ऋ': 'ri',
      'ए': 'e',
      'ऐ': 'ai',
      'ओ': 'o',
      'औ': 'au',
      'अं': 'an',
      'अः': 'ah',
    };

    const matras = <String, String>{
      'ा': 'aa',
      'ि': 'i',
      'ी': 'ee',
      'ु': 'u',
      'ू': 'oo',
      'ृ': 'ri',
      'े': 'e',
      'ै': 'ai',
      'ो': 'o',
      'ौ': 'au',
      'ं': 'n',
      'ँ': 'n',
      'ः': 'h',
    };

    const consonants = <String, String>{
      'क': 'k',
      'ख': 'kh',
      'ग': 'g',
      'घ': 'gh',
      'ङ': 'ng',
      'च': 'ch',
      'छ': 'chh',
      'ज': 'j',
      'झ': 'jh',
      'ञ': 'ny',
      'ट': 't',
      'ठ': 'th',
      'ड': 'd',
      'ढ': 'dh',
      'ण': 'n',
      'त': 't',
      'थ': 'th',
      'द': 'd',
      'ध': 'dh',
      'न': 'n',
      'प': 'p',
      'फ': 'ph',
      'ब': 'b',
      'भ': 'bh',
      'म': 'm',
      'य': 'y',
      'र': 'r',
      'ल': 'l',
      'व': 'v',
      'श': 'sh',
      'ष': 'sh',
      'स': 's',
      'ह': 'h',
      'क़': 'q',
      'ख़': 'kh',
      'ग़': 'gh',
      'ज़': 'z',
      'ड़': 'r',
      'ढ़': 'rh',
      'फ़': 'f',
      'य़': 'y',
    };

    const halant = '्';
    const nukta = '़';

    final out = StringBuffer();
    final runes = input.runes.toList();

    for (var i = 0; i < runes.length; i++) {
      final ch = String.fromCharCode(runes[i]);

      if (vowels.containsKey(ch)) {
        out.write(vowels[ch]);
        continue;
      }

      if (matras.containsKey(ch)) {
        out.write(matras[ch]);
        continue;
      }

      if (ch == halant || ch == nukta) {
        continue;
      }

      if (consonants.containsKey(ch)) {
        var base = consonants[ch]!;
        // Check nukta immediately following consonant
        if (i + 1 < runes.length && String.fromCharCode(runes[i + 1]) == nukta) {
          final combined = '$ch$nukta';
          if (consonants.containsKey(combined)) {
            base = consonants[combined]!;
            i++;
          }
        }
        out.write(base);

        // Look ahead for halant or matra
        final next = (i + 1 < runes.length)
            ? String.fromCharCode(runes[i + 1])
            : '';
        if (next == halant || matras.containsKey(next)) {
          continue;
        }

        // Schwa deletion at word end
        final isWordEnd = next.isEmpty || !(_devanagariRegex.hasMatch(next));
        if (!isWordEnd) {
          out.write('a');
        }
        continue;
      }

      out.write(ch);
    }

    final text = out.toString();
    if (text.isEmpty) return text;
    return text[0].toUpperCase() + text.substring(1);
  }
}

