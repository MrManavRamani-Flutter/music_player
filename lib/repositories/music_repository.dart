import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_service.dart';
import '../core/result.dart';
import '../model/song.dart';

class MusicRepository {
  final ApiService _api = ApiService.instance;

  static const String _lastQueryKey = 'last_query';
  static const String _cachedSongsKey = 'cached_default_songs';
  static const String _queryCachePrefix = 'cached_query_songs_v1_';

  Future<Result<List<Song>>> searchSongs(
    String q, {
    int page = 0,
    int limit = 20,
    CancelToken? cancelToken,
    void Function(ApiProgress progress)? onProgress,
    bool useCache = true,
  }) async {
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

      final songs = rawList.map((r) {
        final m = r is String
            ? Map<String, dynamic>.from(jsonDecode(r) as Map)
            : Map<String, dynamic>.from(r as Map);
        return Song.fromJson(m);
      }).toList();
      return Result.success(songs);
    } catch (e) {
      return Result.error('Failed to parse songs: $e');
    }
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

  Future<void> cacheDefaultSongs(List<Song> songs) async {
    if (songs.isEmpty) return;
    final sp = await SharedPreferences.getInstance();
    final encoded = jsonEncode(songs.take(30).map((s) => s.toJson()).toList());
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
    final encoded = jsonEncode(songs.take(30).map((s) => s.toJson()).toList());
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
