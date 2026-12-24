import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_service.dart';
import '../core/result.dart';
import '../model/song.dart';

class SearchResultPage {
  final List<Song> songs;
  final int total;
  final String? matchedPlaylistId;

  const SearchResultPage({
    required this.songs,
    this.total = 0,
    this.matchedPlaylistId,
  });
}

class CachedFeedResult {
  final List<Song> songs;
  final String? matchedPlaylistId;
  final DateTime? cachedAt;

  const CachedFeedResult({
    required this.songs,
    this.matchedPlaylistId,
    this.cachedAt,
  });

  bool isFresh({Duration maxAge = const Duration(minutes: 10)}) {
    if (songs.isEmpty || cachedAt == null) return false;
    return DateTime.now().difference(cachedAt!) < maxAge;
  }
}

class MusicRepository {
  final ApiService _api = ApiService.instance;

  static const String _lastQueryKey = 'last_query';
  static const String _cachedSongsKey = 'cached_default_songs';
  static const String _queryCachePrefix = 'cached_query_songs_v1_';
  static const int _maxDiskFeedCaches = 24;

  static final Map<String, CachedFeedResult> _feedMemCache = {};

  List<Song> _parseSongsList(dynamic rawList) {
    if (rawList is! List) return [];
    final out = <Song>[];
    for (final r in rawList) {
      try {
        final m = r is String
            ? Map<String, dynamic>.from(jsonDecode(r) as Map)
            : Map<String, dynamic>.from(r as Map);
        out.add(Song.fromJson(m));
      } catch (_) {}
    }
    return out;
  }

  bool _looksPlaylistLikeQuery(String q) {
    final lower = q.trim().toLowerCase();
    return lower.contains('top ') ||
        lower.contains('best of') ||
        lower.contains('superhits') ||
        lower.contains('trending today') ||
        lower.contains('non-stop') ||
        lower.contains('mix');
  }

  /// Searches songs with 1-based pagination and parallel Playlist resolution
  /// so chart/mood tabs (like "India Superhits Top 50", "Trending Today")
  /// return 20 songs quickly without slow sequential round-trips.
  Future<Result<SearchResultPage>> searchSongsRich(
    String q, {
    int page = 1,
    int limit = 20,
    String? playlistId,
    CancelToken? cancelToken,
    void Function(ApiProgress progress)? onProgress,
    bool useCache = true,
  }) async {
    // If this query is already backed by a playlist ID, paginate the playlist directly
    if (playlistId != null && playlistId.isNotEmpty) {
      final plRes = await _api.getPlaylistById(
        playlistId,
        page: page,
        limit: limit,
        cancelToken: cancelToken,
        onProgress: onProgress,
        useCache: useCache,
      );
      if (!plRes.ok) return Result.error(plRes.error ?? 'Unknown error');
      final data = plRes.value?['data'];
      final songs = data is Map ? _parseSongsList(data['songs']) : <Song>[];
      final total = data is Map
          ? (int.tryParse(data['songCount']?.toString() ?? '') ?? songs.length)
          : songs.length;
      return Result.success(
        SearchResultPage(
          songs: songs,
          total: total,
          matchedPlaylistId: playlistId,
        ),
      );
    }

    // For curated chart/playlist queries on page 1, prefetch playlist search
    // in parallel with song search to eliminate sequential latency.
    Future<Result<Map<String, dynamic>>>? parallelPlaylistSearch;
    if (page <= 1 && _looksPlaylistLikeQuery(q)) {
      parallelPlaylistSearch = _api.searchPlaylists(
        q,
        page: 1,
        limit: 3,
        cancelToken: cancelToken,
        useCache: useCache,
      );
    }

    final res = await _api.searchSongs(
      q,
      page: page,
      limit: limit,
      cancelToken: cancelToken,
      onProgress: onProgress,
      useCache: useCache,
    );

    if (!res.ok) {
      // Fallback: if song search errored but playlist search succeeded, still recover!
      if (parallelPlaylistSearch != null) {
        final plRes = await parallelPlaylistSearch;
        if (plRes.ok && plRes.value != null) {
          final plSongs = await _extractPlaylistSongs(
            plRes.value!,
            cancelToken: cancelToken,
            onProgress: onProgress,
            useCache: useCache,
          );
          if (plSongs != null && plSongs.songs.isNotEmpty) {
            return Result.success(plSongs);
          }
        }
      }
      return Result.error(res.error ?? 'Unknown error');
    }

    try {
      final data = res.value!['data'];
      if (data == null) return Result.error('No data found');
      final rawList = data is Map
          ? (data['results'] as List? ?? const [])
          : (data is List ? data : const []);
      final total = data is Map
          ? (int.tryParse(data['total']?.toString() ?? '') ?? rawList.length)
          : rawList.length;

      var songs = _parseSongsList(rawList);
      String? resolvedPlaylistId;

      if (page <= 1 && songs.length < 10) {
        final plSearch =
            await (parallelPlaylistSearch ??
                _api.searchPlaylists(
                  q,
                  page: 1,
                  limit: 3,
                  cancelToken: cancelToken,
                  useCache: useCache,
                ));
        if (plSearch.ok && plSearch.value != null) {
          final plPage = await _extractPlaylistSongs(
            plSearch.value!,
            cancelToken: cancelToken,
            onProgress: onProgress,
            useCache: useCache,
          );
          if (plPage != null && plPage.songs.isNotEmpty) {
            resolvedPlaylistId = plPage.matchedPlaylistId;
            final seen = songs.map((s) => s.id).toSet();
            songs = [
              ...songs,
              ...plPage.songs.where((s) => !seen.contains(s.id)),
            ];
          }
        }

        // If still under 10 songs and we have at least 1 seed song, enrich with suggestions
        if (songs.isNotEmpty && songs.length < 10) {
          final sugRes = await getSongSuggestions(
            songs.first.id,
            limit: 15,
            cancelToken: cancelToken,
          );
          if (sugRes.ok && sugRes.value != null) {
            final seen = songs.map((s) => s.id).toSet();
            songs = [
              ...songs,
              ...sugRes.value!.where((s) => !seen.contains(s.id)),
            ];
          }
        }
      }

      return Result.success(
        SearchResultPage(
          songs: songs,
          total: total > songs.length ? total : songs.length,
          matchedPlaylistId: resolvedPlaylistId,
        ),
      );
    } catch (e) {
      return Result.error('Failed to parse songs: $e');
    }
  }

  Future<SearchResultPage?> _extractPlaylistSongs(
    Map<String, dynamic> plSearchRoot, {
    CancelToken? cancelToken,
    void Function(ApiProgress progress)? onProgress,
    bool useCache = true,
  }) async {
    final plData = plSearchRoot['data'];
    final plResults = plData is Map
        ? (plData['results'] as List? ?? const [])
        : const [];
    if (plResults.isEmpty || plResults.first is! Map) return null;

    final firstPl = Map<String, dynamic>.from(plResults.first as Map);
    final plId = firstPl['id']?.toString();
    if (plId == null || plId.isEmpty) return null;

    final plDetail = await _api.getPlaylistById(
      plId,
      page: 1,
      limit: 20,
      cancelToken: cancelToken,
      onProgress: onProgress,
      useCache: useCache,
    );
    if (!plDetail.ok || plDetail.value == null) return null;
    final detailData = plDetail.value!['data'];
    if (detailData is! Map) return null;

    final plSongs = _parseSongsList(detailData['songs']);
    final total =
        int.tryParse(detailData['songCount']?.toString() ?? '') ??
        plSongs.length;
    return SearchResultPage(
      songs: plSongs,
      total: total,
      matchedPlaylistId: plId,
    );
  }

  Future<Result<List<Song>>> searchSongs(
    String q, {
    int page = 1,
    int limit = 20,
    CancelToken? cancelToken,
    void Function(ApiProgress progress)? onProgress,
    bool useCache = true,
  }) async {
    final res = await searchSongsRich(
      q,
      page: page,
      limit: limit,
      cancelToken: cancelToken,
      onProgress: onProgress,
      useCache: useCache,
    );
    if (!res.ok) return Result.error(res.error ?? 'Unknown error');
    return Result.success(res.value!.songs);
  }

  Future<Result<Song>> getSongById(
    String id, {
    CancelToken? cancelToken,
  }) async {
    final res = await _api.getSongById(id, cancelToken: cancelToken);
    if (!res.ok) return Result.error(res.error ?? 'Unknown error');
    try {
      final d = res.value!['data'];
      Map<String, dynamic> map;
      if (d is List && d.isNotEmpty) {
        map = Map<String, dynamic>.from(d.first as Map);
      } else if (d is Map) {
        map = Map<String, dynamic>.from(d);
      } else {
        return Result.error('Song details unavailable');
      }
      return Result.success(Song.fromJson(map));
    } catch (e) {
      return Result.error('Failed to parse song details: $e');
    }
  }

  Future<Result<List<Song>>> getSongSuggestions(
    String id, {
    int limit = 10,
    CancelToken? cancelToken,
  }) async {
    final res = await _api.getSongSuggestions(
      id,
      limit: limit,
      cancelToken: cancelToken,
    );
    if (!res.ok) return Result.error(res.error ?? 'Unknown error');
    try {
      final rawData = res.value!['data'] ?? res.value!;
      final suggestions = <Song>[];
      if (rawData is List) {
        for (final item in rawData) {
          if (item is Map) {
            suggestions.add(Song.fromJson(Map<String, dynamic>.from(item)));
          } else if (item is String) {
            final decoded = jsonDecode(item);
            if (decoded is Map) {
              suggestions.add(Song.fromJson(Map<String, dynamic>.from(decoded)));
            }
          }
        }
      } else if (rawData is Map) {
        suggestions.add(Song.fromJson(Map<String, dynamic>.from(rawData)));
      }
      return Result.success(suggestions);
    } catch (e) {
      return Result.error('Failed to parse suggestions: $e');
    }
  }

  Future<void> cacheLastQuery(String q) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_lastQueryKey, q);
  }

  Future<String?> getLastQuery() async {
    final sp = await SharedPreferences.getInstance();
    return sp.getString(_lastQueryKey);
  }

  Map<String, dynamic> _stripLocalPaths(Song s) {
    final j = s.toJson();
    j['localPath'] = null;
    j['localImagePath'] = null;
    return j;
  }

  String _safeCacheSlug(String query) {
    final norm = query.trim().toLowerCase();
    final slug = norm.replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return '${slug}_${norm.hashCode.abs()}';
  }

  Future<Directory> _getFeedCacheDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/feed_cache_v1');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> cacheDefaultSongs(List<Song> songs) async {
    if (songs.isEmpty) return;
    await cacheSongsForQuery('trending', songs);
    try {
      final sp = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        songs.take(20).map(_stripLocalPaths).toList(),
      );
      await sp.setString(_cachedSongsKey, encoded);
    } catch (_) {}
  }

  Future<List<Song>> getCachedDefaultSongs() async {
    final fileFeed = await getCachedFeedForQuery('trending');
    if (fileFeed.songs.isNotEmpty) return fileFeed.songs;

    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_cachedSongsKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return _parseSongsList(decoded);
      }
    } catch (_) {}
    return [];
  }

  Future<void> cacheSongsForQuery(
    String query,
    List<Song> songs, {
    String? playlistId,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || songs.isEmpty) return;
    final norm = trimmed.toLowerCase();
    final capped = songs.take(30).toList();
    final now = DateTime.now();

    _feedMemCache[norm] = CachedFeedResult(
      songs: capped,
      matchedPlaylistId: playlistId,
      cachedAt: now,
    );

    try {
      final dir = await _getFeedCacheDir();
      final file = File('${dir.path}/${_safeCacheSlug(norm)}.json');
      final payload = jsonEncode({
        'cachedAt': now.millisecondsSinceEpoch,
        'playlistId': playlistId,
        'songs': capped.map(_stripLocalPaths).toList(),
      });
      await file.writeAsString(payload);
      unawaited(_pruneFeedCacheDir(dir));
    } catch (_) {}
  }

  Future<void> _pruneFeedCacheDir(Directory dir) async {
    try {
      final files = await dir
          .list()
          .where((e) => e is File && e.path.endsWith('.json'))
          .cast<File>()
          .toList();
      if (files.length <= _maxDiskFeedCaches) return;
      final stats = await Future.wait(
        files.map((f) async => MapEntry(f, await f.lastModified())),
      );
      stats.sort((a, b) => b.value.compareTo(a.value));
      for (var i = _maxDiskFeedCaches; i < stats.length; i++) {
        await stats[i].key.delete();
      }
    } catch (_) {}
  }

  Future<CachedFeedResult> getCachedFeedForQuery(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const CachedFeedResult(songs: []);
    final norm = trimmed.toLowerCase();

    final mem = _feedMemCache[norm];
    if (mem != null && mem.songs.isNotEmpty) {
      return mem;
    }

    try {
      final dir = await _getFeedCacheDir();
      final file = File('${dir.path}/${_safeCacheSlug(norm)}.json');
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final songs = _parseSongsList(decoded['songs']);
            if (songs.isNotEmpty) {
              final ms = decoded['cachedAt'] as int?;
              final plId = decoded['playlistId']?.toString();
              final res = CachedFeedResult(
                songs: songs,
                matchedPlaylistId: (plId != null && plId.isNotEmpty)
                    ? plId
                    : null,
                cachedAt: ms != null
                    ? DateTime.fromMillisecondsSinceEpoch(ms)
                    : null,
              );
              _feedMemCache[norm] = res;
              return res;
            }
          }
        }
      }
    } catch (_) {}

    // Migrate & clean legacy SharedPreferences entry if present so startup prefs stay slim
    try {
      final sp = await SharedPreferences.getInstance();
      final legacyKey = '$_queryCachePrefix$norm';
      final raw = sp.getString(legacyKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        await sp.remove(legacyKey);
        if (decoded is List) {
          final songs = _parseSongsList(decoded);
          if (songs.isNotEmpty) {
            unawaited(cacheSongsForQuery(trimmed, songs));
            return CachedFeedResult(songs: songs);
          }
        }
      }
    } catch (_) {}

    return const CachedFeedResult(songs: []);
  }

  Future<List<Song>> getCachedSongsForQuery(String query) async {
    final res = await getCachedFeedForQuery(query);
    return res.songs;
  }
}
