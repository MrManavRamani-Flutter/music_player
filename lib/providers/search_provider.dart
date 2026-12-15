import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../model/song.dart';
import '../repositories/music_repository.dart';

class SearchProvider extends ChangeNotifier {
  final MusicRepository repo;

  SearchProvider(this.repo);

  List<Song> songs = [];
  bool loading = false;
  bool loadingMore = false;
  bool hasMore = true;
  String? error;
  String query = '';
  int _page = 0;

  Timer? _debounce;
  CancelToken? _cancelToken;

  /// Loads cached songs immediately from SharedPreferences (0ms),
  /// then refreshes from the API in the background.
  Future<void> init() async {
    final cached = await repo.getCachedDefaultSongs();
    final last = await repo.getLastQuery();
    final initial = (last != null && last.trim().isNotEmpty) ? last : 'trending';
    query = initial;

    if (cached.isNotEmpty) {
      songs = cached;
      notifyListeners();
      // Refresh silently in background without showing full-screen spinner
      await _performSearch(initial, silent: true);
    } else {
      await _performSearch(initial);
    }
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
    hasMore = true;
    error = null;
    notifyListeners();
  }

  Future<void> _performSearch(String q, {bool silent = false}) async {
    final trimmed = q.trim();
    if (trimmed.isEmpty) {
      _cancelToken?.cancel();
      songs = [];
      loading = false;
      error = null;
      notifyListeners();
      return;
    }

    _cancelToken?.cancel();
    _cancelToken = CancelToken();
    final token = _cancelToken!;

    _page = 0;
    hasMore = true;
    if (!silent) {
      loading = true;
      error = null;
      notifyListeners();
    }

    final r = await repo.searchSongs(
      trimmed,
      page: _page,
      limit: 20,
      cancelToken: token,
      useCache: !silent,
    );

    if (token.isCancelled) return;

    if (!r.ok) {
      loading = false;
      if (songs.isEmpty) {
        error = r.error;
      }
      notifyListeners();
      return;
    }

    songs = r.value ?? [];
    hasMore = songs.length >= 20;
    loading = false;
    error = null;
    notifyListeners();

    unawaited(repo.cacheLastQuery(trimmed));
    unawaited(repo.cacheDefaultSongs(songs));
  }

  Future<void> loadMore() async {
    if (loading || loadingMore || !hasMore || query.trim().isEmpty) return;

    loadingMore = true;
    notifyListeners();

    final nextPage = _page + 1;
    final r = await repo.searchSongs(
      query.trim(),
      page: nextPage,
      limit: 20,
      cancelToken: _cancelToken,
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
        hasMore = newItems.length >= 20;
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
