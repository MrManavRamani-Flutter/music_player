import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/api_service.dart';
import '../model/song.dart';
import '../repositories/music_repository.dart';

class SearchProvider extends ChangeNotifier {
  final MusicRepository repo;

  SearchProvider(this.repo);

  static const int _chunkSize = 10;
  static const int targetInitialCount = 30;

  List<Song> songs = [];
  bool loading = false;
  bool loadingMore = false;
  bool isBackgroundRefreshing = false;
  bool isRetrievingChunks = false;
  bool hasMore = true;
  String? error;
  String query = '';
  int _page = 0;

  // Real byte-level API progress
  int receivedBytes = 0;
  int totalBytes = -1;
  double? receiveFraction;
  int? receivePercentage;

  void Function(List<Song> trendingSongs)? onTrendingLoaded;

  Timer? _debounce;
  CancelToken? _cancelToken;

  void _updateApiProgress(ApiProgress p) {
    receivedBytes = p.receivedBytes;
    totalBytes = p.totalBytes;
    receiveFraction = p.fraction;
    receivePercentage = p.percentage;
    notifyListeners();
  }

  void _resetApiProgress() {
    receivedBytes = 0;
    totalBytes = -1;
    receiveFraction = null;
    receivePercentage = null;
  }

  /// Fast local-only startup preload from SharedPreferences (0 network wait).
  Future<void> loadLocalCache() async {
    final cached = await repo.getCachedDefaultSongs();
    final last = await repo.getLastQuery();
    final initial = (last != null && last.trim().isNotEmpty) ? last : 'trending';
    query = initial;

    if (cached.isNotEmpty) {
      songs = cached;
      notifyListeners();
      if (initial.toLowerCase() == 'trending') {
        onTrendingLoaded?.call(songs);
      }
    }
  }

  /// Starts API sync in the background for HomeScreen without blocking SplashScreen.
  Future<void> syncFromApiInBackground() async {
    final target = query.trim().isNotEmpty ? query.trim() : 'trending';
    await _performSearch(target, silent: songs.isNotEmpty);
  }

  /// Loads cached songs immediately from SharedPreferences (0ms),
  /// then fetches fresh songs in fast 10-song chunks.
  Future<void> init() async {
    await loadLocalCache();
    await syncFromApiInBackground();
  }

  void setQuery(String q) {
    query = q;
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => _performSearch(q),
    );
    notifyListeners();
  }

  Future<void> searchNow(String q) async {
    _debounce?.cancel();
    query = q;
    await _performSearch(q);
  }

  void clearSearch() {
    _debounce?.cancel();
    _cancelToken?.cancel();
    query = '';
    songs = [];
    loading = false;
    loadingMore = false;
    isBackgroundRefreshing = false;
    isRetrievingChunks = false;
    hasMore = true;
    error = null;
    _resetApiProgress();
    notifyListeners();
  }

  Future<void> _performSearch(String q, {bool silent = false}) async {
    final trimmed = q.trim();
    if (trimmed.isEmpty) {
      _cancelToken?.cancel();
      songs = [];
      loading = false;
      isBackgroundRefreshing = false;
      isRetrievingChunks = false;
      error = null;
      _resetApiProgress();
      notifyListeners();
      return;
    }

    _cancelToken?.cancel();
    _cancelToken = CancelToken();
    final token = _cancelToken!;

    // Show per-query disk cache immediately if available
    bool showingCached = silent && songs.isNotEmpty;
    if (!showingCached) {
      final queryCached = await repo.getCachedSongsForQuery(trimmed);
      if (token.isCancelled) return;
      if (queryCached.isNotEmpty) {
        songs = queryCached;
        showingCached = true;
      }
    }

    _page = 0;
    hasMore = true;
    _resetApiProgress();
    isRetrievingChunks = false;
    error = null;

    if (showingCached) {
      loading = false;
      isBackgroundRefreshing = true;
    } else {
      loading = true;
      isBackgroundRefreshing = false;
    }
    notifyListeners();

    // Fast Chunk 1 (10 songs) for quickest initial display
    final r = await repo.searchSongs(
      trimmed,
      page: _page,
      limit: _chunkSize,
      cancelToken: token,
      onProgress: _updateApiProgress,
      useCache: !showingCached,
    );

    if (token.isCancelled) return;

    if (!r.ok) {
      loading = false;
      isBackgroundRefreshing = false;
      if (songs.isEmpty) {
        error = r.error;
      }
      notifyListeners();
      return;
    }

    songs = r.value ?? [];
    hasMore = songs.length >= _chunkSize;
    loading = false;
    isBackgroundRefreshing = false;
    error = null;
    notifyListeners();

    unawaited(repo.cacheLastQuery(trimmed));
    unawaited(repo.cacheSongsForQuery(trimmed, songs));
    if (trimmed.toLowerCase() == 'trending') {
      unawaited(repo.cacheDefaultSongs(songs));
    }

    // Retrieve remaining chunks incrementally (pages 1 & 2 -> up to 30 songs)
    if (hasMore && songs.length < targetInitialCount) {
      unawaited(_retrieveRemainingChunks(trimmed, token));
    } else if (trimmed.toLowerCase() == 'trending') {
      onTrendingLoaded?.call(songs);
    }
  }

  Future<void> _retrieveRemainingChunks(
    String trimmedQuery,
    CancelToken token,
  ) async {
    isRetrievingChunks = true;
    notifyListeners();

    while (!token.isCancelled &&
        hasMore &&
        songs.length < targetInitialCount) {
      final nextPage = _page + 1;
      _resetApiProgress();

      final r = await repo.searchSongs(
        trimmedQuery,
        page: nextPage,
        limit: _chunkSize,
        cancelToken: token,
        onProgress: _updateApiProgress,
      );

      if (token.isCancelled) return;

      if (!r.ok || r.value == null || r.value!.isEmpty) {
        hasMore = r.ok ? false : hasMore;
        break;
      }

      _page = nextPage;
      final existingIds = songs.map((s) => s.id).toSet();
      final fresh = r.value!.where((s) => !existingIds.contains(s.id)).toList();
      songs.addAll(fresh);
      hasMore = r.value!.length >= _chunkSize;
      notifyListeners();

      unawaited(repo.cacheSongsForQuery(trimmedQuery, songs));
      if (trimmedQuery.toLowerCase() == 'trending') {
        unawaited(repo.cacheDefaultSongs(songs));
      }
    }

    if (token.isCancelled) return;
    isRetrievingChunks = false;
    notifyListeners();

    if (trimmedQuery.toLowerCase() == 'trending' && songs.isNotEmpty) {
      onTrendingLoaded?.call(songs);
    }
  }

  Future<void> loadMore() async {
    if (loading ||
        loadingMore ||
        isRetrievingChunks ||
        !hasMore ||
        query.trim().isEmpty) {
      return;
    }

    loadingMore = true;
    notifyListeners();

    final nextPage = _page + 1;
    final r = await repo.searchSongs(
      query.trim(),
      page: nextPage,
      limit: _chunkSize,
      cancelToken: _cancelToken,
      onProgress: _updateApiProgress,
    );

    if (_cancelToken?.isCancelled ?? false) {
      loadingMore = false;
      return;
    }

    if (r.ok && r.value != null) {
      final newItems = r.value!;
      if (newItems.isEmpty) {
        hasMore = false;
      } else {
        _page = nextPage;
        final existingIds = songs.map((s) => s.id).toSet();
        songs.addAll(newItems.where((s) => !existingIds.contains(s.id)));
        hasMore = newItems.length >= _chunkSize;
      }
    }

    loadingMore = false;
    notifyListeners();
  }

  Future<void> refresh() async {
    if (query.trim().isNotEmpty) {
      await _performSearch(query);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _cancelToken?.cancel();
    super.dispose();
  }
}
