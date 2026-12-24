import 'dart:async';
import 'dart:developer';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'result.dart';

class ApiProgress {
  final int receivedBytes;
  final int totalBytes;

  const ApiProgress(this.receivedBytes, this.totalBytes);

  /// Returns real fraction 0.0..1.0 if server provided Content-Length (> 0),
  /// otherwise null (chunked transfer encoding).
  double? get fraction =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;

  int? get percentage => fraction != null ? (fraction! * 100).round() : null;
}

class _CacheEntry {
  final Map<String, dynamic> data;
  final DateTime expiresAt;

  _CacheEntry(this.data, this.expiresAt);

  bool get isValid => DateTime.now().isBefore(expiresAt);
}

class ApiService {
  ApiService._private() {
    _dio = Dio(
      BaseOptions(
        baseUrl: _base,
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 14),
        sendTimeout: const Duration(seconds: 8),
        persistentConnection: true,
        headers: const {
          'Accept': 'application/json',
          'Accept-Encoding': 'gzip, deflate',
          'Content-Type': 'application/json',
        },
      ),
    );
  }

  static final ApiService instance = ApiService._private();

  static const String _base = 'https://jiosaavn-api-s7bt.onrender.com/api';
  late final Dio _dio;

  final Map<String, _CacheEntry> _memoryCache = {};
  static const int _maxCacheEntries = 80;
  static const Duration _defaultCacheTtl = Duration(minutes: 15);

  String _cacheKey(String path, Map<String, dynamic>? query) {
    if (query == null || query.isEmpty) return path;
    final sorted = query.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final qs = sorted.map((e) => '${e.key}=${e.value}').join('&');
    return '$path?$qs';
  }

  void clearCache() => _memoryCache.clear();

  /// Fire-and-forget warmup ping on app startup to wake the backend early.
  void warmUp() {
    unawaited(
      _dio
          .get<dynamic>(
            '/search/songs',
            queryParameters: const {'query': 'trending', 'page': 1, 'limit': 1},
          )
          .catchError((_) => Response(requestOptions: RequestOptions())),
    );
  }

  void _logRequest(String path, Map<String, dynamic>? query) {
    if (kDebugMode) {
      log('📡 API REQUEST → $_base$path | query: $query');
    }
  }

  void _logResponse(Response<dynamic> res) {
    if (!kDebugMode) return;
    final body = res.data?.toString() ?? '';
    final trimmed = body.length > 600
        ? '${body.substring(0, 600)}... (trimmed)'
        : body;
    log('📥 API RESPONSE [${res.statusCode}] → ${res.realUri}');
    log('📄 BODY: $trimmed');
  }

  void _logError(String msg) {
    if (kDebugMode) {
      log('❌ API ERROR → $msg');
    }
  }

  String _mapDioError(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return 'Server took too long to respond. Please try again.';
      case DioExceptionType.connectionError:
        return 'No internet connection or server unreachable.';
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode;
        return 'Server error (HTTP ${code ?? 'unknown'}).';
      case DioExceptionType.cancel:
        return 'Request cancelled';
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return e.message ?? 'Unexpected network error.';
    }
  }

  bool _shouldRetry(DioException e) {
    if (e.type == DioExceptionType.cancel) return false;
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.connectionError) {
      return true;
    }
    final status = e.response?.statusCode ?? 0;
    return status >= 500 && status < 600;
  }

  bool _hasNonEmptyPayload(Map<String, dynamic> parsed) {
    final data = parsed['data'];
    if (data == null) return false;
    if (data is List) return data.isNotEmpty;
    if (data is Map) {
      if (data['results'] is List) {
        return (data['results'] as List).isNotEmpty;
      }
      if (data['songs'] is List) {
        return (data['songs'] as List).isNotEmpty;
      }
      return data.isNotEmpty;
    }
    return true;
  }

  Future<Result<Map<String, dynamic>>> getJson(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    void Function(ApiProgress progress)? onProgress,
    int retries = 2,
    bool useCache = true,
    Duration cacheTtl = _defaultCacheTtl,
  }) async {
    final key = _cacheKey(path, queryParameters);
    if (useCache) {
      final cached = _memoryCache[key];
      if (cached != null && cached.isValid) {
        if (kDebugMode) log('⚡ CACHE HIT → $key');
        onProgress?.call(const ApiProgress(1, 1));
        return Result.success(cached.data);
      }
    }

    int attempt = 0;

    while (true) {
      try {
        _logRequest(path, queryParameters);

        final res = await _dio.get<dynamic>(
          path,
          queryParameters: queryParameters,
          cancelToken: cancelToken,
          onReceiveProgress: (received, total) {
            onProgress?.call(ApiProgress(received, total));
          },
        );

        _logResponse(res);

        final data = res.data;
        Map<String, dynamic>? parsed;
        if (data is Map<String, dynamic>) {
          parsed = data;
        } else if (data is Map) {
          parsed = Map<String, dynamic>.from(data);
        }

        if (parsed != null) {
          if (useCache && _hasNonEmptyPayload(parsed)) {
            if (_memoryCache.length >= _maxCacheEntries &&
                !_memoryCache.containsKey(key)) {
              _memoryCache.remove(_memoryCache.keys.first);
            }
            _memoryCache[key] = _CacheEntry(
              parsed,
              DateTime.now().add(cacheTtl),
            );
          }
          return Result.success(parsed);
        }

        _logError('Invalid JSON root type: ${data.runtimeType}');
        return Result.error('Invalid JSON response');
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) {
          return Result.error('Request cancelled');
        }

        if (attempt < retries && _shouldRetry(e)) {
          attempt++;
          final delay = Duration(milliseconds: 250 * attempt);
          _logError(
            'Retrying ($attempt/$retries) after ${delay.inMilliseconds}ms: ${e.message}',
          );
          await Future<void>.delayed(delay);
          if (cancelToken?.isCancelled ?? false) {
            return Result.error('Request cancelled');
          }
          continue;
        }

        final friendly = _mapDioError(e);
        _logError(friendly);
        return Result.error(friendly);
      } catch (e) {
        _logError('Exception → $e');
        return Result.error('Unexpected error: $e');
      }
    }
  }

  Future<Result<Map<String, dynamic>>> globalSearch(
    String query, {
    CancelToken? cancelToken,
    void Function(ApiProgress progress)? onProgress,
  }) =>
      getJson(
        '/search',
        queryParameters: {'query': query},
        cancelToken: cancelToken,
        onProgress: onProgress,
      );

  /// JioSaavn API uses 1-based pagination (`page >= 1`).
  Future<Result<Map<String, dynamic>>> searchSongs(
    String query, {
    int page = 1,
    int limit = 20,
    CancelToken? cancelToken,
    void Function(ApiProgress progress)? onProgress,
    bool useCache = true,
  }) =>
      getJson(
        '/search/songs',
        queryParameters: {
          'query': query,
          'page': page < 1 ? 1 : page,
          'limit': limit,
        },
        cancelToken: cancelToken,
        onProgress: onProgress,
        useCache: useCache,
      );

  Future<Result<Map<String, dynamic>>> searchPlaylists(
    String query, {
    int page = 1,
    int limit = 5,
    CancelToken? cancelToken,
    bool useCache = true,
  }) =>
      getJson(
        '/search/playlists',
        queryParameters: {
          'query': query,
          'page': page < 1 ? 1 : page,
          'limit': limit,
        },
        cancelToken: cancelToken,
        useCache: useCache,
      );

  Future<Result<Map<String, dynamic>>> getPlaylistById(
    String id, {
    int page = 1,
    int limit = 20,
    CancelToken? cancelToken,
    void Function(ApiProgress progress)? onProgress,
    bool useCache = true,
  }) =>
      getJson(
        '/playlists',
        queryParameters: {
          'id': id,
          'page': page < 1 ? 1 : page,
          'limit': limit,
        },
        cancelToken: cancelToken,
        onProgress: onProgress,
        useCache: useCache,
      );

  Future<Result<Map<String, dynamic>>> searchArtists(
    String query, {
    int page = 1,
    int limit = 10,
    CancelToken? cancelToken,
  }) =>
      getJson(
        '/search/artists',
        queryParameters: {
          'query': query,
          'page': page < 1 ? 1 : page,
          'limit': limit,
        },
        cancelToken: cancelToken,
      );

  Future<Result<Map<String, dynamic>>> getSongById(
    String id, {
    CancelToken? cancelToken,
  }) =>
      getJson('/songs/$id', cancelToken: cancelToken);

  Future<Result<Map<String, dynamic>>> getSongSuggestions(
    String id, {
    int limit = 10,
    CancelToken? cancelToken,
  }) =>
      getJson(
        '/songs/$id/suggestions',
        queryParameters: {'limit': limit},
        cancelToken: cancelToken,
      );

  Future<Result<Map<String, dynamic>>> getSongLyrics(
    String id, {
    CancelToken? cancelToken,
  }) =>
      getJson('/songs/$id/lyrics', cancelToken: cancelToken, retries: 1);
}
