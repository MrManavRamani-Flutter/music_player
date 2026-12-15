import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/api_service.dart';
import '../model/song.dart';
import '../repositories/music_repository.dart';

class SearchProvider extends ChangeNotifier {
  final MusicRepository repo;

  SearchProvider(this.repo);

  /// 1-based pagination: first batch fetches 10 songs fast,
  /// second batch tops up to 20 songs, and scroll loads 15 more per page.
  static const int _initialPageSize = 10;
  static const int _loadMorePageSize = 15;
  static const int targetInitialCount = 20;

  List<Song> songs = [];
  bool loading = false;
  bool loadingMore = false;
  bool isBackgroundRefreshing = false;
  bool isRetrievingChunks = false;
  bool hasMore = true;
  String? error;
  String query = '';
  int _page = 1;
  String? _matchedPlaylistId;
  String? _lastLoadedQuery;

  // Real byte-level API progress
  int receivedBytes = 0;
  int totalBytes = -1;
  double? receiveFraction;
  int? receivePercentage;

  void Function(List<Song> trendingSongs)? onTrendingLoaded;
  VoidCallback? onUserSearchStarted;
  Song Function(Song song)? onHydrateSong;

  List<Song> _hydrate(List<Song> list) =>
      onHydrateSong == null ? list : list.map(onHydrateSong!).toList();

  void rehydrateOffline() {
    if (songs.isEmpty || onHydrateSong == null) return;
    songs = _hydrate(songs);
    notifyListeners();
  }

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
    _lastLoadedQuery = initial.toLowerCase();

    if (cached.length >= 10) {
      songs = _hydrate(cached);
      notifyListeners();
      if (initial.toLowerCase() == 'trending') {
        onTrendingLoaded?.call(songs);
      }
    }
  }

  /// Starts API sync in the background for HomeScreen without blocking SplashScreen.
  Future<void> syncFromApiInBackground() async {
    final target = query.trim().isNotEmpty ? query.trim() : 'trending';
    await _performSearch(target, silent: songs.length >= 10);
  }

  Future<void> init() async {
    await loadLocalCache();
    await syncFromApiInBackground();
  }

  void setQuery(String q) {
    query = q;
    if (q.trim().isNotEmpty && q.trim().toLowerCase() != 'trending') {
      onUserSearchStarted?.call();
    }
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
    if (q.trim().isNotEmpty && q.trim().toLowerCase() != 'trending') {
      onUserSearchStarted?.call();
    }
    await _performSearch(q);
  }

  void clearSearch() {
    _debounce?.cancel();
    _cancelToken?.cancel();
    query = 'trending';
    _lastLoadedQuery = null;
    _matchedPlaylistId = null;
    loading = false;
    loadingMore = false;
    isBackgroundRefreshing = false;
    isRetrievingChunks = false;
    hasMore = true;
    error = null;
    _resetApiProgress();
    notifyListeners();
    unawaited(_performSearch('trending'));
  }

  Future<void> _performSearch(
    String q, {
    bool silent = false,
    bool forceRefresh = false,
  }) async {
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

    final normalized = trimmed.toLowerCase();
    final isSameQuery = _lastLoadedQuery == normalized;
    _lastLoadedQuery = normalized;
    _matchedPlaylistId = null;

    bool showingCached = false;
    if (!forceRefresh) {
      if (silent && isSameQuery && songs.length >= 10) {
        showingCached = true;
      } else {
        final queryCached = await repo.getCachedSongsForQuery(trimmed);
        if (token.isCancelled) return;
        if (queryCached.length >= 10) {
          songs = _hydrate(queryCached);
          showingCached = true;
        } else if (!isSameQuery) {
          // Clear previous tab's songs immediately so loading state is visible
          songs = [];
        }
      }
    }

    _page = 1;
    hasMore = true;
    _resetApiProgress();
    isRetrievingChunks = false;
    error = null;

    if (showingCached || (forceRefresh && songs.isNotEmpty)) {
      loading = false;
      isBackgroundRefreshing = true;
    } else {
      loading = true;
      isBackgroundRefreshing = false;
    }
    notifyListeners();

    // Fetch 1-based Page 1 (10 songs fast, or 20 via playlist fallback)
    final r = await repo.searchSongsRich(
      trimmed,
      page: _page,
      limit: _initialPageSize,
      cancelToken: token,
      onProgress: _updateApiProgress,
      useCache: !forceRefresh && !showingCached,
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

    final pageResult = r.value!;
    _matchedPlaylistId = pageResult.matchedPlaylistId;
    songs = _hydrate(pageResult.songs);
    hasMore = pageResult.songs.length >= _initialPageSize &&
        (_matchedPlaylistId == null || songs.length < pageResult.total);
    loading = false;
    isBackgroundRefreshing = false;
    error = null;
    notifyListeners();

    unawaited(repo.cacheLastQuery(trimmed));
    if (songs.isNotEmpty) {
      unawaited(repo.cacheSongsForQuery(trimmed, songs));
      if (normalized == 'trending') {
        unawaited(repo.cacheDefaultSongs(songs));
      }
    }

    // Automatically top up to ~20 songs using 1-based Page 2 if under 15 songs
    if (hasMore && songs.length < targetInitialCount) {
      unawaited(_fetchNextBatch(trimmed, token, forceRefresh: forceRefresh));
    } else if (normalized == 'trending' && songs.isNotEmpty) {
      onTrendingLoaded?.call(songs);
    }
  }

  Future<void> _fetchNextBatch(
    String trimmedQuery,
    CancelToken token, {
    bool forceRefresh = false,
  }) async {
    isRetrievingChunks = true;
    notifyListeners();

    final nextPage = _page + 1; // 1-based page 2!
    _resetApiProgress();

    final r = await repo.searchSongsRich(
      trimmedQuery,
      page: nextPage,
      limit: _initialPageSize,
      playlistId: _matchedPlaylistId,
      cancelToken: token,
      onProgress: _updateApiProgress,
      useCache: !forceRefresh,
    );

    if (token.isCancelled) return;

    if (r.ok && r.value != null && r.value!.songs.isNotEmpty) {
      _page = nextPage;
      final existingIds = songs.map((s) => s.id).toSet();
      final fresh = _hydrate(
        r.value!.songs.where((s) => !existingIds.contains(s.id)).toList(),
      );
      songs.addAll(fresh);
      hasMore = r.value!.songs.length >= _initialPageSize && fresh.isNotEmpty;

      unawaited(repo.cacheSongsForQuery(trimmedQuery, songs));
      if (trimmedQuery.toLowerCase() == 'trending') {
        unawaited(repo.cacheDefaultSongs(songs));
      }
    } else if (r.ok) {
      hasMore = false;
    }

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
    _resetApiProgress();
    notifyListeners();

    final nextPage = _page + 1;
    final trimmed = query.trim();
    final r = await repo.searchSongsRich(
      trimmed,
      page: nextPage,
      limit: _loadMorePageSize,
      playlistId: _matchedPlaylistId,
      cancelToken: _cancelToken,
      onProgress: _updateApiProgress,
    );

    if (_cancelToken?.isCancelled ?? false) {
      loadingMore = false;
      return;
    }

    if (r.ok && r.value != null) {
      final newItems = r.value!.songs;
      if (newItems.isEmpty) {
        hasMore = false;
      } else {
        _page = nextPage;
        final existingIds = songs.map((s) => s.id).toSet();
        final fresh = _hydrate(
          newItems.where((s) => !existingIds.contains(s.id)).toList(),
        );
        songs.addAll(fresh);
        hasMore = newItems.length >= _loadMorePageSize && fresh.isNotEmpty;
        unawaited(repo.cacheSongsForQuery(trimmed, songs));
      }
    }

    loadingMore = false;
    notifyListeners();
  }

  void clearOfflineStateForSong(Song deleted) {
    final delName = deleted.name.trim().toLowerCase();
    bool changed = false;
    for (var i = 0; i < songs.length; i++) {
      final s = songs[i];
      if ((deleted.id.isNotEmpty && s.id == deleted.id) ||
          (deleted.localPath != null && s.localPath == deleted.localPath) ||
          s.name.trim().toLowerCase() == delName) {
        final j = s.toJson();
        j['localPath'] = null;
        j['localImagePath'] = null;
        songs[i] = Song.fromJson(j);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  /// Forces a live API refresh (bypasses memory & disk cache).
  Future<void> refresh() async {
    final target = query.trim().isNotEmpty ? query.trim() : 'trending';
    query = target;
    ApiService.instance.clearCache();
    await _performSearch(target, forceRefresh: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _cancelToken?.cancel();
    super.dispose();
  }
}
