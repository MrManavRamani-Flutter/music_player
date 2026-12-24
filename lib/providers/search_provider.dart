import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/api_service.dart';
import '../data/category_catalog.dart';
import '../model/song.dart';
import '../repositories/music_repository.dart';

class SearchProvider extends ChangeNotifier {
  final MusicRepository repo;

  SearchProvider(this.repo);

  /// 1-based pagination: single fast page fetches up to 20 songs directly
  /// to eliminate extra sequential HTTP round-trips on Android.
  static const int _initialPageSize = 20;
  static const int _loadMorePageSize = 20;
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
  bool _initialCacheFresh = false;
  bool _prewarmStarted = false;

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
    final prevPct = receivePercentage;
    final nextPct = p.percentage;
    receivedBytes = p.receivedBytes;
    totalBytes = p.totalBytes;
    receiveFraction = p.fraction;
    receivePercentage = nextPct;
    // Avoid rebuilding the whole UI on tiny sub-percent chunks unless bytes just started
    if (prevPct == nextPct && p.receivedBytes > 4096) return;
    notifyListeners();
  }

  void _resetApiProgress() {
    receivedBytes = 0;
    totalBytes = -1;
    receiveFraction = null;
    receivePercentage = null;
  }

  /// Fast local-only startup preload from disk/SharedPreferences (0 network wait).
  Future<void> loadLocalCache() async {
    final last = await repo.getLastQuery();
    var initial = (last != null && last.trim().isNotEmpty)
        ? last.trim()
        : 'trending';

    var feed = await repo.getCachedFeedForQuery(initial);
    if (feed.songs.isEmpty && initial.toLowerCase() != 'trending') {
      final defaultSongs = await repo.getCachedDefaultSongs();
      if (defaultSongs.isNotEmpty) {
        initial = 'trending';
        feed = CachedFeedResult(songs: defaultSongs);
      }
    } else if (feed.songs.isEmpty) {
      final defaultSongs = await repo.getCachedDefaultSongs();
      if (defaultSongs.isNotEmpty) {
        feed = CachedFeedResult(songs: defaultSongs);
      }
    }

    query = initial;
    _lastLoadedQuery = initial.toLowerCase();
    _matchedPlaylistId = feed.matchedPlaylistId;
    _initialCacheFresh = feed.isFresh(maxAge: const Duration(minutes: 10));

    if (feed.songs.isNotEmpty) {
      songs = _hydrate(feed.songs);
      notifyListeners();
      if (initial.toLowerCase() == 'trending') {
        onTrendingLoaded?.call(songs);
      }
    }
  }

  /// Starts API sync in the background for HomeScreen only if cache is empty or stale.
  Future<void> syncFromApiInBackground() async {
    final target = query.trim().isNotEmpty ? query.trim() : 'trending';
    if (songs.isNotEmpty && _initialCacheFresh) {
      _scheduleQuickPicksPrewarm();
      return;
    }
    await _performSearch(target, silent: songs.isNotEmpty);
    _scheduleQuickPicksPrewarm();
  }

  void _scheduleQuickPicksPrewarm() {
    if (_prewarmStarted) return;
    _prewarmStarted = true;
    Future<void>.delayed(const Duration(seconds: 2), () async {
      for (final item in CategoryCatalog.quickPicks) {
        if (item.query.toLowerCase() == 'trending') continue;
        final existing = await repo.getCachedFeedForQuery(item.query);
        if (existing.isFresh(maxAge: const Duration(minutes: 30))) continue;
        final r = await repo.searchSongsRich(
          item.query,
          page: 1,
          limit: _initialPageSize,
        );
        if (r.ok && r.value != null && r.value!.songs.isNotEmpty) {
          await repo.cacheSongsForQuery(
            item.query,
            r.value!.songs,
            playlistId: r.value!.matchedPlaylistId,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
    });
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
      const Duration(milliseconds: 280),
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
    bool cacheIsFresh = false;
    if (!forceRefresh) {
      if (silent && isSameQuery && songs.isNotEmpty) {
        showingCached = true;
      } else {
        final queryFeed = await repo.getCachedFeedForQuery(trimmed);
        if (token.isCancelled) return;
        if (queryFeed.songs.isNotEmpty) {
          songs = _hydrate(queryFeed.songs);
          _matchedPlaylistId = queryFeed.matchedPlaylistId;
          showingCached = true;
          cacheIsFresh = queryFeed.isFresh(
            maxAge: const Duration(minutes: 10),
          );
        } else if (!isSameQuery) {
          songs = [];
        }
      }
    }

    _page = 1;
    hasMore = true;
    _resetApiProgress();
    isRetrievingChunks = false;
    error = null;

    // If disk/memory cache is already fresh and has 10+ songs, display immediately
    // with zero redundant network calls (Pull-to-Refresh still forces live fetch).
    if (!forceRefresh && showingCached && cacheIsFresh && songs.length >= 10) {
      loading = false;
      isBackgroundRefreshing = false;
      notifyListeners();
      unawaited(repo.cacheLastQuery(trimmed));
      if (normalized == 'trending') {
        onTrendingLoaded?.call(songs);
      }
      return;
    }

    if (showingCached || (forceRefresh && songs.isNotEmpty)) {
      loading = false;
      isBackgroundRefreshing = true;
    } else {
      loading = true;
      isBackgroundRefreshing = false;
    }
    notifyListeners();

    // Single fast Page-1 fetch (20 songs directly, or playlist fallback)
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
    hasMore = pageResult.songs.length >= 10 &&
        (_matchedPlaylistId == null || songs.length < pageResult.total);
    loading = false;
    isBackgroundRefreshing = false;
    error = null;
    notifyListeners();

    unawaited(repo.cacheLastQuery(trimmed));
    if (songs.isNotEmpty) {
      unawaited(
        repo.cacheSongsForQuery(
          trimmed,
          songs,
          playlistId: _matchedPlaylistId,
        ),
      );
      if (normalized == 'trending') {
        unawaited(repo.cacheDefaultSongs(songs));
      }
    }

    // Only fetch a 2nd batch if fewer than 12 tracks returned cleanly
    if (hasMore && songs.length < 12) {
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

    final nextPage = _page + 1;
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
      hasMore = r.value!.songs.length >= 10 && fresh.isNotEmpty;

      unawaited(
        repo.cacheSongsForQuery(
          trimmedQuery,
          songs,
          playlistId: _matchedPlaylistId,
        ),
      );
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
        hasMore = newItems.length >= 10 && fresh.isNotEmpty;
        unawaited(
          repo.cacheSongsForQuery(
            trimmed,
            songs,
            playlistId: _matchedPlaylistId,
          ),
        );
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
          (deleted.id.isEmpty && s.name.trim().toLowerCase() == delName)) {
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
    _initialCacheFresh = false;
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
