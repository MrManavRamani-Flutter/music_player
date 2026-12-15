import 'dart:convert';
import 'package:dio/dio.dart';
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

class MusicRepository {
  final ApiService _api = ApiService.instance;

  static const String _lastQueryKey = 'last_query';
  static const String _cachedSongsKey = 'cached_default_songs';
  static const String _queryCachePrefix = 'cached_query_songs_v1_';

  List<Song> _parseSongsList(dynamic rawList) {
    if (rawList is! List) return [];
    return rawList.map((r) {
      final m = r is String
          ? Map<String, dynamic>.from(jsonDecode(r) as Map)
          : Map<String, dynamic>.from(r as Map);
      return Song.fromJson(m);
    }).toList();
  }

  /// Searches songs with 1-based pagination and automatic Playlist + Suggestions
  /// fallback so chart/mood tabs (like "India Superhits Top 50", "Trending Today")
  /// always return 10–20+ songs instead of 0 or 1.
  Future<Result<SearchResultPage>> searchSongsRich(
    String q, {
    int page = 1,
    int limit = 10,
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

    final res = await _api.searchSongs(
      q,
      page: page,
      limit: limit,
      cancelToken: cancelToken,
      onProgress: onProgress,
      useCache: useCache,
    );
    if (!res.ok) return Result.error(res.error ?? 'Unknown error');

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

      // Smart fallback on page 1 when `/search/songs` returns fewer than 8 songs
      // (common for playlist/chart names like "India Superhits Top 50" or "Trending Today")
      if (page <= 1 && songs.length < 8) {
        final plSearch = await _api.searchPlaylists(
          q,
          page: 1,
          limit: 3,
          cancelToken: cancelToken,
          useCache: useCache,
        );
        if (plSearch.ok && plSearch.value != null) {
          final plData = plSearch.value!['data'];
          final plResults = plData is Map
              ? (plData['results'] as List? ?? const [])
              : const [];
          if (plResults.isNotEmpty && plResults.first is Map) {
            final firstPl = Map<String, dynamic>.from(plResults.first as Map);
            final plId = firstPl['id']?.toString();
            if (plId != null && plId.isNotEmpty) {
              final plDetail = await _api.getPlaylistById(
                plId,
                page: 1,
                limit: 20,
                cancelToken: cancelToken,
                onProgress: onProgress,
                useCache: useCache,
              );
              if (plDetail.ok && plDetail.value != null) {
                final detailData = plDetail.value!['data'];
                if (detailData is Map) {
                  final plSongs = _parseSongsList(detailData['songs']);
                  if (plSongs.isNotEmpty) {
                    resolvedPlaylistId = plId;
                    final seen = songs.map((s) => s.id).toSet();
                    songs = [
                      ...songs,
                      ...plSongs.where((s) => !seen.contains(s.id)),
                    ];
                  }
                }
              }
            }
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

  Future<void> cacheDefaultSongs(List<Song> songs) async {
    if (songs.isEmpty) return;
    final sp = await SharedPreferences.getInstance();
    final encoded = jsonEncode(
      songs.take(30).map(_stripLocalPaths).toList(),
    );
    await sp.setString(_cachedSongsKey, encoded);
  }

  Future<List<Song>> getCachedDefaultSongs() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_cachedSongsKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => Song.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  String _queryKey(String query) =>
      '$_queryCachePrefix${query.trim().toLowerCase()}';

  Future<void> cacheSongsForQuery(String query, List<Song> songs) async {
    if (query.trim().isEmpty || songs.isEmpty) return;
    final sp = await SharedPreferences.getInstance();
    final encoded = jsonEncode(
      songs.take(30).map(_stripLocalPaths).toList(),
    );
    await sp.setString(_queryKey(query), encoded);
  }

  Future<List<Song>> getCachedSongsForQuery(String query) async {
    if (query.trim().isEmpty) return [];
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_queryKey(query));
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => Song.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (_) {}
    return [];
  }
}
