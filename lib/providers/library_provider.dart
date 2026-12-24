import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/download_service.dart';
import '../model/custom_playlist.dart';
import '../model/song.dart';

class ActiveDownloadItem {
  final Song song;
  final double? progress; // null when indeterminate or waiting in queue
  final bool isQueued;
  final bool isAutoSync;

  const ActiveDownloadItem({
    required this.song,
    this.progress,
    this.isQueued = false,
    this.isAutoSync = false,
  });
}

class LibraryProvider extends ChangeNotifier {
  static const String _countsKey = 'song_play_counts_v1';
  static const String _songsKey = 'song_library_store_v1';
  static const String _manualFavsKey = 'song_manual_favorites_v1';
  static const String _recentIdsKey = 'song_recent_ids_v1';
  static const String _totalSecsKey = 'song_total_listened_secs_v1';
  static const String _autoTrendingPrefKey = 'auto_sync_trending_enabled_v1';
  static const String _auto3PlayPrefKey = 'auto_download_3play_enabled_v1';
  static const String _customPlaylistsPrefKey = 'user_custom_playlists_v1';

  static const int autoDownloadThreshold = 3;
  static const int defaultTrendingDownloadCount = 25;
  static const int maxRecentlyPlayed = 25;

  final Map<String, int> _playCounts = {};
  final Map<String, Song> _songsById = {};
  final Set<String> _manualFavorites = {};
  final List<String> _recentIds = [];
  final List<CustomPlaylist> _customPlaylists = [];
  int _totalListenedSeconds = 0;

  List<Song> _downloadedCatalog = [];
  final Map<String, Song> _offlineById = {};
  final Map<String, Song> _offlineByName = {};
  final Set<String> _validAudioPaths = {};
  final Set<String> _validThumbPaths = {};
  final Map<String, int> _fileSizesByPath = {};
  int _totalOfflineBytesCached = 0;

  // Active & queued downloads tracking
  final Set<String> _autoDownloadingIds = {};
  final Map<String, Song> _activeSongsById = {};
  final Map<String, double> _downloadProgressById = {};
  final Map<String, CancelToken> _cancelTokensById = {};
  final List<Song> _pendingAutoQueue = [];
  List<Song> _lastTrendingPool = [];

  DateTime _lastProgressNotifyAt = DateTime.fromMillisecondsSinceEpoch(0);
  final Map<String, int> _lastNotifiedPctById = {};
  DateTime? _playbackYieldUntil;

  // User-controllable auto-download settings
  bool autoSyncTrendingEnabled = true;
  bool autoDownloadOnThreePlays = true;

  // Default Top Trending offline sync state
  bool isSyncingTrendingOffline = false;
  bool _cancelTrendingSync = false;
  bool _hasStartedTrendingSync = false;
  int trendingTotalCount = 0;
  int trendingCompletedCount = 0;
  final Map<String, double> _trendingTrackFractions = {};

  String? lastAutoDownloadedMessage;
  void Function(Song deleted)? onSongDeletedEverywhere;
  VoidCallback? onCatalogUpdated;
  bool _initialized = false;
  bool _isRepairingAssets = false;

  bool get initialized => _initialized;
  List<Song> get downloadedSongs => List.unmodifiable(_downloadedCatalog);
  List<CustomPlaylist> get customPlaylists => _customPlaylists
      .map(
        (pl) => CustomPlaylist(
          id: pl.id,
          name: pl.name,
          colorIndex: pl.colorIndex,
          createdAt: pl.createdAt,
          songs: pl.songs.map(resolveOffline).toList(),
        ),
      )
      .toList();
  int get totalOfflineBytes => _totalOfflineBytesCached;
  int? fileSizeFor(String? path) =>
      path != null ? _fileSizesByPath[path] : null;

  void pauseTrendingBrieflyForPlayback() {
    _playbackYieldUntil = DateTime.now().add(const Duration(seconds: 3));
  }

  void _notifyDownloadProgress(String songId, double? frac) {
    final pct = frac == null ? -1 : (frac * 100).round();
    final prev = _lastNotifiedPctById[songId];
    final now = DateTime.now();
    if (prev != null &&
        (pct - prev).abs() < 2 &&
        now.difference(_lastProgressNotifyAt) <
            const Duration(milliseconds: 140)) {
      return;
    }
    _lastNotifiedPctById[songId] = pct;
    _lastProgressNotifyAt = now;
    notifyListeners();
  }

  List<Song> get recentlyPlayed => _recentIds
      .map((id) => _songsById[id])
      .whereType<Song>()
      .map(resolveOffline)
      .toList();

  int get totalPlaysCount =>
      _playCounts.values.fold<int>(0, (sum, c) => sum + c);

  int get totalMinutesListened => (_totalListenedSeconds / 60).round();

  /// Separate list of all currently downloading + queued songs for UI display.
  List<ActiveDownloadItem> get activeDownloads {
    final items = <ActiveDownloadItem>[];
    final seenIds = <String>{};

    for (final entry in _activeSongsById.entries) {
      seenIds.add(entry.key);
      final rawProg = _downloadProgressById[entry.key];
      items.add(
        ActiveDownloadItem(
          song: entry.value,
          progress: (rawProg != null && rawProg >= 0) ? rawProg : null,
          isQueued: false,
          isAutoSync: _autoDownloadingIds.contains(entry.key),
        ),
      );
    }

    for (final s in _pendingAutoQueue) {
      if (!seenIds.contains(s.id) && !isDownloaded(s)) {
        seenIds.add(s.id);
        items.add(
          ActiveDownloadItem(
            song: s,
            progress: 0.0,
            isQueued: true,
            isAutoSync: true,
          ),
        );
      }
    }

    return items;
  }

  Future<void> init() async {
    if (_initialized) return;
    final sp = await SharedPreferences.getInstance();

    autoSyncTrendingEnabled = sp.getBool(_autoTrendingPrefKey) ?? true;
    autoDownloadOnThreePlays = sp.getBool(_auto3PlayPrefKey) ?? true;

    final countsRaw = sp.getString(_countsKey);
    if (countsRaw != null && countsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(countsRaw) as Map;
        decoded.forEach((k, v) {
          if (v is int) _playCounts[k.toString()] = v;
        });
      } catch (_) {}
    }

    final songsRaw = sp.getString(_songsKey);
    if (songsRaw != null && songsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(songsRaw) as Map;
        decoded.forEach((k, v) {
          if (v is Map) {
            _songsById[k.toString()] = Song.fromJson(
              Map<String, dynamic>.from(v),
            );
          }
        });
      } catch (_) {}
    }

    final favsRaw = sp.getStringList(_manualFavsKey);
    if (favsRaw != null) {
      _manualFavorites.addAll(favsRaw);
    }

    final recentRaw = sp.getStringList(_recentIdsKey);
    if (recentRaw != null) {
      _recentIds
        ..clear()
        ..addAll(recentRaw.take(maxRecentlyPlayed));
    }
    _totalListenedSeconds = sp.getInt(_totalSecsKey) ?? 0;

    await _loadCustomPlaylists();
    await refreshDownloadedIndex();
    _initialized = true;
    notifyListeners();
  }

  Future<File?> _getCustomPlaylistsFile() async {
    try {
      final base = await getApplicationSupportDirectory();
      return File('${base.path}/custom_playlists_v1.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadCustomPlaylists() async {
    try {
      String? raw;
      final file = await _getCustomPlaylistsFile();
      if (file != null && await file.exists()) {
        raw = await file.readAsString();
      } else {
        final sp = await SharedPreferences.getInstance();
        raw = sp.getString(_customPlaylistsPrefKey);
      }
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _customPlaylists
          ..clear()
          ..addAll(
            decoded.whereType<Map>().map(
              (m) => CustomPlaylist.fromJson(Map<String, dynamic>.from(m)),
            ),
          );
      }
    } catch (_) {}
  }

  Future<void> _saveCustomPlaylists() async {
    try {
      final encoded = jsonEncode(
        _customPlaylists.map((p) => p.toJson()).toList(),
      );
      final file = await _getCustomPlaylistsFile();
      if (file != null) {
        await file.writeAsString(encoded);
      } else {
        final sp = await SharedPreferences.getInstance();
        await sp.setString(_customPlaylistsPrefKey, encoded);
      }
    } catch (e) {
      debugPrint('Failed saving custom playlists: $e');
    }
  }

  Future<CustomPlaylist> createCustomPlaylist(
    String name, {
    Song? initialSong,
    int? colorIndex,
  }) async {
    final cleaned = name.trim().isEmpty ? 'My Mix' : name.trim();
    final id = 'pl_${DateTime.now().microsecondsSinceEpoch}';
    final pl = CustomPlaylist(
      id: id,
      name: cleaned,
      colorIndex: colorIndex ?? (_customPlaylists.length % 6),
      songs: initialSong != null ? [resolveOffline(initialSong)] : [],
    );
    _customPlaylists.insert(0, pl);
    notifyListeners();
    await _saveCustomPlaylists();
    return pl;
  }

  Future<void> renameCustomPlaylist(String playlistId, String newName) async {
    final cleaned = newName.trim();
    if (cleaned.isEmpty) return;
    final idx = _customPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    _customPlaylists[idx].name = cleaned;
    notifyListeners();
    await _saveCustomPlaylists();
  }

  Future<void> deleteCustomPlaylist(String playlistId) async {
    _customPlaylists.removeWhere((p) => p.id == playlistId);
    notifyListeners();
    await _saveCustomPlaylists();
  }

  bool isSongInCustomPlaylist(String playlistId, Song song) {
    final idx = _customPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return false;
    return _customPlaylists[idx].songs.any(
      (s) =>
          (song.id.isNotEmpty && s.id == song.id) ||
          (song.localPath != null && s.localPath == song.localPath),
    );
  }

  Future<bool> toggleSongInCustomPlaylist(String playlistId, Song song) async {
    final idx = _customPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return false;
    final pl = _customPlaylists[idx];
    final existingIdx = pl.songs.indexWhere(
      (s) =>
          (song.id.isNotEmpty && s.id == song.id) ||
          (song.localPath != null && s.localPath == song.localPath),
    );
    final bool added;
    if (existingIdx != -1) {
      pl.songs.removeAt(existingIdx);
      added = false;
    } else {
      pl.songs.add(resolveOffline(song));
      added = true;
    }
    notifyListeners();
    await _saveCustomPlaylists();
    return added;
  }

  Future<void> addSongsToCustomPlaylist(
    String playlistId,
    List<Song> songsToAdd,
  ) async {
    final idx = _customPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx == -1 || songsToAdd.isEmpty) return;
    final pl = _customPlaylists[idx];
    final existingIds = pl.songs.map((s) => s.id).where((id) => id.isNotEmpty).toSet();
    bool changed = false;
    for (final s in songsToAdd) {
      if (s.id.isNotEmpty && existingIds.contains(s.id)) continue;
      if (pl.songs.any((x) => x.name == s.name && x.localPath == s.localPath)) {
        continue;
      }
      pl.songs.add(resolveOffline(s));
      if (s.id.isNotEmpty) existingIds.add(s.id);
      changed = true;
    }
    if (changed) {
      notifyListeners();
      await _saveCustomPlaylists();
    }
  }

  Future<void> removeSongFromCustomPlaylist(
    String playlistId,
    int songIndex,
  ) async {
    final idx = _customPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final pl = _customPlaylists[idx];
    if (songIndex < 0 || songIndex >= pl.songs.length) return;
    pl.songs.removeAt(songIndex);
    notifyListeners();
    await _saveCustomPlaylists();
  }

  Future<void> reorderCustomPlaylistSong(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    final idx = _customPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final songs = _customPlaylists[idx].songs;
    if (oldIndex < 0 || oldIndex >= songs.length) return;
    final target = newIndex.clamp(0, songs.length - 1);
    if (oldIndex == target) return;
    final moved = songs.removeAt(oldIndex);
    songs.insert(target, moved);
    notifyListeners();
    await _saveCustomPlaylists();
  }

  Future<void> setAutoSyncTrendingEnabled(bool enabled) async {
    autoSyncTrendingEnabled = enabled;
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_autoTrendingPrefKey, enabled);

    if (!enabled) {
      cancelTrendingSync();
    } else {
      if (_lastTrendingPool.isNotEmpty) {
        unawaited(
          syncDefaultTrendingOffline(_lastTrendingPool, forceResume: true),
        );
      }
      notifyListeners();
    }
  }

  Future<void> setAutoDownloadOnThreePlays(bool enabled) async {
    autoDownloadOnThreePlays = enabled;
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_auto3PlayPrefKey, enabled);
    notifyListeners();
  }

  Future<void> togglePauseResumeTrendingSync() async {
    await setAutoSyncTrendingEnabled(!autoSyncTrendingEnabled);
  }

  Future<int> getTotalOfflineBytes() async {
    int total = 0;
    for (final s in _downloadedCatalog) {
      if (s.localPath != null) {
        final f = File(s.localPath!);
        if (await f.exists()) {
          final len = await f.length();
          _fileSizesByPath[s.localPath!] = len;
          total += len;
        }
      }
      if (s.localImagePath != null && s.localImagePath!.isNotEmpty) {
        final tf = File(s.localImagePath!);
        if (await tf.exists()) total += await tf.length();
      }
    }
    _totalOfflineBytesCached = total;
    return total;
  }

  Future<void> _refreshOfflineSizesAsync() async {
    final prev = _totalOfflineBytesCached;
    final total = await getTotalOfflineBytes();
    if (total != prev) {
      notifyListeners();
    }
  }

  Future<void> refreshDownloadedIndex() async {
    try {
      final catalog = await DownloadService.loadOfflineCatalog();
      _applyCatalog(catalog);
      notifyListeners();
      onCatalogUpdated?.call();
      unawaited(_refreshOfflineSizesAsync());
      unawaited(_repairMissingAssetsInBackground());
    } catch (e) {
      debugPrint('refreshDownloadedIndex error: $e');
    }
  }

  void _applyCatalog(List<Song> catalog) {
    _downloadedCatalog = catalog;
    _offlineById.clear();
    _offlineByName.clear();
    _validAudioPaths.clear();
    _validThumbPaths.clear();

    for (final s in catalog) {
      if (s.localPath != null && s.localPath!.isNotEmpty) {
        _validAudioPaths.add(s.localPath!);
      }
      if (s.localImagePath != null && s.localImagePath!.isNotEmpty) {
        _validThumbPaths.add(s.localImagePath!);
      }
      if (s.id.isNotEmpty) _offlineById[s.id] = s;
      final nameKey = DownloadService.sanitizeFileName(s.name).toLowerCase();
      _offlineByName.putIfAbsent(nameKey, () => s);
      if (s.id.isNotEmpty) {
        _songsById[s.id] = _mergeOfflineIntoSong(_songsById[s.id] ?? s, s);
      }
    }
  }

  Future<void> _repairMissingAssetsInBackground() async {
    if (_isRepairingAssets || _downloadedCatalog.isEmpty) return;
    final needsWork = _downloadedCatalog.any(
      (s) =>
          s.localImagePath == null ||
          s.localImagePath!.isEmpty ||
          !_validThumbPaths.contains(s.localImagePath!) ||
          s.images.isEmpty ||
          s.primaryArtists == 'Downloaded Track',
    );
    if (!needsWork) return;

    _isRepairingAssets = true;
    try {
      final repaired = await DownloadService.repairMissingOfflineAssets(
        _downloadedCatalog,
      );
      if (repaired != null) {
        _applyCatalog(repaired);
        unawaited(_persist());
        notifyListeners();
        onCatalogUpdated?.call();
      }
    } catch (e) {
      debugPrint('Background offline asset repair skipped: $e');
    } finally {
      _isRepairingAssets = false;
    }
  }

  Song _mergeOfflineIntoSong(Song base, Song offline) {
    final validThumb =
        (offline.localImagePath != null &&
            offline.localImagePath!.isNotEmpty &&
            _validThumbPaths.contains(offline.localImagePath!))
        ? offline.localImagePath
        : base.localImagePath;

    final bestLyrics =
        (offline.lyrics != null && offline.lyrics!.isNotEmpty)
        ? offline.lyrics
        : base.lyrics;

    return base.copyWith(
      localPath: offline.localPath ?? base.localPath,
      localImagePath: validThumb,
      lyrics: bestLyrics,
      hasLyrics: base.hasLyrics || offline.hasLyrics || bestLyrics != null,
      albumName: base.albumName ?? offline.albumName,
      singers: base.singers ?? offline.singers,
      primaryArtists:
          (base.primaryArtists == null ||
              base.primaryArtists == 'Downloaded Track')
          ? (offline.primaryArtists ?? base.primaryArtists)
          : base.primaryArtists,
      duration: base.duration ?? offline.duration,
      language: base.language ?? offline.language,
      releaseYear: base.releaseYear ?? offline.releaseYear,
      images: base.images.isNotEmpty ? base.images : offline.images,
    );
  }

  Song resolveOffline(Song song) {
    final byId = song.id.isNotEmpty ? _offlineById[song.id] : null;
    if (byId != null) return _mergeOfflineIntoSong(song, byId);

    final nameKey = DownloadService.sanitizeFileName(song.name).toLowerCase();
    final byName = _offlineByName[nameKey];
    if (byName != null &&
        (byName.id.isEmpty ||
            byName.id.contains('/') ||
            song.id.isEmpty ||
            song.id.contains('/'))) {
      return _mergeOfflineIntoSong(song, byName);
    }

    return song;
  }

  int playCountFor(String songId) => _playCounts[songId] ?? 0;

  bool isManualFavorite(String songId) => _manualFavorites.contains(songId);

  bool isInPriorityFavorites(String songId) =>
      _manualFavorites.contains(songId) || playCountFor(songId) >= 2;

  String? getLocalPathForSong(Song song) {
    if (song.localPath != null && _validAudioPaths.contains(song.localPath!)) {
      return song.localPath;
    }
    final resolved = resolveOffline(song);
    if (resolved.localPath != null &&
        _validAudioPaths.contains(resolved.localPath!)) {
      return resolved.localPath;
    }
    return null;
  }

  bool isDownloaded(Song song) => getLocalPathForSong(song) != null;

  bool isDownloading(String songId) =>
      _autoDownloadingIds.contains(songId) ||
      _downloadProgressById.containsKey(songId);

  double? downloadProgressFor(String songId) {
    final val = _downloadProgressById[songId];
    if (val == null || val < 0) return null;
    return val;
  }

  double get trendingSyncProgress {
    if (trendingTotalCount <= 0) return 0.0;
    final activeSum = _trendingTrackFractions.values.fold<double>(
      0.0,
      (sum, v) => sum + v.clamp(0.0, 1.0),
    );
    return ((trendingCompletedCount + activeSum) / trendingTotalCount)
        .clamp(0.0, 1.0);
  }

  int get trendingSyncPercent => (trendingSyncProgress * 100).round();

  List<Song> get priorityFavorites {
    final ids = <String>{
      ..._manualFavorites,
      ..._playCounts.entries
          .where((e) => e.value >= 2)
          .map((e) => e.key),
    };

    final list = ids
        .map((id) => _songsById[id])
        .whereType<Song>()
        .map(resolveOffline)
        .toList();

    list.sort((a, b) {
      final countCmp = playCountFor(b.id).compareTo(playCountFor(a.id));
      if (countCmp != 0) return countCmp;
      final aFav = _manualFavorites.contains(a.id) ? 1 : 0;
      final bFav = _manualFavorites.contains(b.id) ? 1 : 0;
      return bFav.compareTo(aFav);
    });

    return list;
  }

  Future<void> toggleManualFavorite(Song song) async {
    _songsById[song.id] = resolveOffline(song);
    if (_manualFavorites.contains(song.id)) {
      _manualFavorites.remove(song.id);
    } else {
      _manualFavorites.add(song.id);
    }
    notifyListeners();
    await _persist();
  }

  /// Downloads audio (byte-resumable) + permanent thumbnail + lyrics with real progress.
  Future<Song?> downloadSongWithProgress(Song song) async {
    if (isDownloaded(song)) {
      return resolveOffline(song);
    }

    final existingPartial = await DownloadService.getPartialProgress(song.name);
    final token = CancelToken();
    _cancelTokensById[song.id] = token;
    _activeSongsById[song.id] = song;
    _downloadProgressById[song.id] = existingPartial ?? 0.0;
    notifyListeners();

    final saved = await DownloadService.downloadSongComplete(
      song,
      cancelToken: token,
      onProgress: (received, total) {
        if (total > 0) {
          final frac = (received / total).clamp(0.0, 1.0);
          _downloadProgressById[song.id] = frac;
          _notifyDownloadProgress(song.id, frac);
        } else {
          _downloadProgressById[song.id] = -1.0;
          _notifyDownloadProgress(song.id, null);
        }
      },
    );

    _cancelTokensById.remove(song.id);
    _activeSongsById.remove(song.id);
    _downloadProgressById.remove(song.id);
    _lastNotifiedPctById.remove(song.id);
    if (saved != null) {
      await refreshDownloadedIndex();
      unawaited(_persist());
    } else {
      notifyListeners();
    }
    return saved;
  }

  void cancelSingleDownload(String songId) {
    final song = _activeSongsById[songId] ??
        _pendingAutoQueue.cast<Song?>().firstWhere(
          (s) => s?.id == songId,
          orElse: () => null,
        );
    _cancelTokensById[songId]?.cancel();
    _cancelTokensById.remove(songId);
    _activeSongsById.remove(songId);
    _downloadProgressById.remove(songId);
    _autoDownloadingIds.remove(songId);
    _trendingTrackFractions.remove(songId);
    _pendingAutoQueue.removeWhere((s) => s.id == songId);
    if (song != null) {
      unawaited(DownloadService.discardPartialDownload(song.name));
    }
    notifyListeners();
  }

  Future<bool> deleteDownloadedSong(Song song) async {
    final ok = await DownloadService.deleteOfflineSong(song);
    if (ok) {
      final targetNameKey =
          DownloadService.sanitizeFileName(song.name).toLowerCase();

      // Remove matching entries from Favorites, PlayCounts, and Library Store
      final idsToRemove = <String>{};
      if (song.id.isNotEmpty) idsToRemove.add(song.id);
      if (song.localPath != null && song.localPath!.isNotEmpty) {
        idsToRemove.add(song.localPath!);
      }
      _songsById.forEach((id, s) {
        if ((song.id.isNotEmpty && s.id == song.id) ||
            (song.localPath != null && s.localPath == song.localPath) ||
            DownloadService.sanitizeFileName(s.name).toLowerCase() ==
                targetNameKey) {
          idsToRemove.add(id);
        }
      });

      for (final id in idsToRemove) {
        _manualFavorites.remove(id);
        _playCounts.remove(id);
        _songsById.remove(id);
        _recentIds.remove(id);
      }

      await refreshDownloadedIndex();
      unawaited(_persist());
      onSongDeletedEverywhere?.call(song);
      notifyListeners();
    }
    return ok;
  }

  Future<void> saveSongLyrics(Song song, String lyrics) async {
    final updated = resolveOffline(song).copyWith(
      lyrics: lyrics,
      hasLyrics: true,
    );
    if (updated.id.isNotEmpty) {
      _songsById[updated.id] = updated;
    }

    final idx = _downloadedCatalog.indexWhere(
      (s) =>
          (updated.id.isNotEmpty && s.id == updated.id) ||
          (updated.localPath != null && s.localPath == updated.localPath),
    );
    if (idx != -1) {
      _downloadedCatalog[idx] = updated;
      await DownloadService.saveOfflineCatalog(_downloadedCatalog);
      await refreshDownloadedIndex();
    }
    unawaited(_persist());
    notifyListeners();
  }

  /// Progressively downloads missing trending songs in batches of 2.
  /// Respects `autoSyncTrendingEnabled` and resumes cleanly from where stopped.
  Future<void> syncDefaultTrendingOffline(
    List<Song> trendingSongs, {
    int targetCount = defaultTrendingDownloadCount,
    bool forceResume = false,
  }) async {
    if (trendingSongs.isNotEmpty) {
      _lastTrendingPool = List<Song>.from(trendingSongs);
    }

    if (!autoSyncTrendingEnabled) return;
    if ((_hasStartedTrendingSync && !forceResume) || isSyncingTrendingOffline) {
      return;
    }
    if (!_initialized) await init();

    final targets = _lastTrendingPool
        .where((s) => !s.isLocal && s.bestAudio != null && s.bestAudio!.isNotEmpty)
        .take(targetCount)
        .toList();

    if (targets.isEmpty) return;

    final pending = targets.where((s) => !isDownloaded(s)).toList();
    if (pending.isEmpty) {
      _hasStartedTrendingSync = true;
      _pendingAutoQueue.clear();
      notifyListeners();
      return;
    }

    _hasStartedTrendingSync = true;
    _cancelTrendingSync = false;
    isSyncingTrendingOffline = true;
    trendingTotalCount = targets.length;
    trendingCompletedCount = targets.length - pending.length;
    _trendingTrackFractions.clear();

    // Seed saved partial progress from `.mp3.part` files so Resume starts
    // immediately at the previously downloaded % instead of 0%.
    final List<Song> prioritized = [];
    final List<Song> fresh = [];
    for (final s in pending) {
      final partial = await DownloadService.getPartialProgress(s.name);
      if (partial != null && partial > 0) {
        _trendingTrackFractions[s.id] = partial;
        _downloadProgressById[s.id] = partial;
        prioritized.add(s);
      } else {
        fresh.add(s);
      }
    }

    _pendingAutoQueue
      ..clear()
      ..addAll(prioritized)
      ..addAll(fresh);
    notifyListeners();

    Future<void> worker() async {
      while (!_cancelTrendingSync && autoSyncTrendingEnabled) {
        if (_playbackYieldUntil != null) {
          final rem = _playbackYieldUntil!.difference(DateTime.now());
          if (!rem.isNegative && rem.inMilliseconds > 50) {
            await Future<void>.delayed(rem);
            if (_cancelTrendingSync || !autoSyncTrendingEnabled) break;
          }
          _playbackYieldUntil = null;
        }

        if (_pendingAutoQueue.isEmpty) break;
        final song = _pendingAutoQueue.removeAt(0);
        if (isDownloaded(song)) {
          trendingCompletedCount++;
          notifyListeners();
          continue;
        }

        final existingPartial = await DownloadService.getPartialProgress(
          song.name,
        );
        final token = CancelToken();
        _cancelTokensById[song.id] = token;
        _autoDownloadingIds.add(song.id);
        _activeSongsById[song.id] = song;
        _downloadProgressById[song.id] = existingPartial ?? 0.0;
        _trendingTrackFractions[song.id] = existingPartial ?? 0.0;
        notifyListeners();

        final saved = await DownloadService.downloadSongComplete(
          song,
          cancelToken: token,
          onProgress: (received, total) {
            if (total > 0) {
              final frac = (received / total).clamp(0.0, 1.0);
              _downloadProgressById[song.id] = frac;
              _trendingTrackFractions[song.id] = frac;
              _notifyDownloadProgress(song.id, frac);
            }
          },
        );

        _cancelTokensById.remove(song.id);
        _autoDownloadingIds.remove(song.id);
        _activeSongsById.remove(song.id);
        _downloadProgressById.remove(song.id);
        _lastNotifiedPctById.remove(song.id);
        _trendingTrackFractions.remove(song.id);

        if (saved != null) {
          trendingCompletedCount++;
        }
        notifyListeners();
      }
    }

    // Single gentle worker avoids starving live audio stream startup on mobile/Wi-Fi.
    await worker();

    isSyncingTrendingOffline = false;
    _trendingTrackFractions.clear();
    if (_cancelTrendingSync || !autoSyncTrendingEnabled) {
      // Stopped mid-way: allow resume later
      _hasStartedTrendingSync = false;
    }
    await refreshDownloadedIndex();
    unawaited(_persist());
  }

  void cancelTrendingSync() {
    _cancelTrendingSync = true;
    isSyncingTrendingOffline = false;
    _hasStartedTrendingSync = false;
    for (final id in _autoDownloadingIds.toList()) {
      _cancelTokensById[id]?.cancel();
      _cancelTokensById.remove(id);
      _activeSongsById.remove(id);
      _downloadProgressById.remove(id);
    }
    _autoDownloadingIds.clear();
    _pendingAutoQueue.clear();
    _trendingTrackFractions.clear();
    notifyListeners();
  }

  Future<void> recordPlay(Song song) async {
    if (song.id.isEmpty) return;

    _songsById[song.id] = resolveOffline(song);
    final newCount = (_playCounts[song.id] ?? 0) + 1;
    _playCounts[song.id] = newCount;
    _recentIds.remove(song.id);
    _recentIds.insert(0, song.id);
    if (_recentIds.length > maxRecentlyPlayed) {
      _recentIds.removeRange(maxRecentlyPlayed, _recentIds.length);
    }
    _totalListenedSeconds += (song.duration != null && song.duration! > 0)
        ? song.duration!
        : 210;

    notifyListeners();
    unawaited(_persist());

    if (autoDownloadOnThreePlays &&
        newCount >= autoDownloadThreshold &&
        !song.isLocal &&
        !isDownloaded(song) &&
        !_autoDownloadingIds.contains(song.id)) {
      unawaited(_autoDownload(song));
    }
  }

  Future<void> _autoDownload(Song song) async {
    final url = song.bestAudio;
    if (url == null || url.isEmpty) return;

    final token = CancelToken();
    _cancelTokensById[song.id] = token;
    _autoDownloadingIds.add(song.id);
    _activeSongsById[song.id] = song;
    _downloadProgressById[song.id] = 0.0;
    notifyListeners();

    final saved = await DownloadService.downloadSongComplete(
      song,
      cancelToken: token,
      onProgress: (received, total) {
        if (total > 0) {
          final frac = (received / total).clamp(0.0, 1.0);
          _downloadProgressById[song.id] = frac;
          _notifyDownloadProgress(song.id, frac);
        }
      },
    );

    _cancelTokensById.remove(song.id);
    _autoDownloadingIds.remove(song.id);
    _activeSongsById.remove(song.id);
    _downloadProgressById.remove(song.id);
    _lastNotifiedPctById.remove(song.id);

    if (saved != null) {
      await refreshDownloadedIndex();
      lastAutoDownloadedMessage =
          'Saved "${song.name}" offline with cover & lyrics (played 3+ times)';
    }

    notifyListeners();
  }

  void clearAutoDownloadMessage() {
    lastAutoDownloadedMessage = null;
  }

  Future<void> _persist() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_countsKey, jsonEncode(_playCounts));
      await sp.setStringList(_manualFavsKey, _manualFavorites.toList());
      await sp.setStringList(_recentIdsKey, _recentIds);
      await sp.setInt(_totalSecsKey, _totalListenedSeconds);

      // Keep only meaningful songs in persistent store (2+ plays, starred, recent 25, or offline)
      final recentSet = _recentIds.toSet();
      final pruned = <String, dynamic>{};
      _songsById.forEach((k, v) {
        if ((_playCounts[k] ?? 0) >= 2 ||
            _manualFavorites.contains(k) ||
            recentSet.contains(k) ||
            _offlineById.containsKey(k)) {
          pruned[k] = v.toJson();
        }
      });
      await sp.setString(_songsKey, jsonEncode(pruned));
    } catch (e) {
      debugPrint('Failed to persist library stats: $e');
    }
  }
}
