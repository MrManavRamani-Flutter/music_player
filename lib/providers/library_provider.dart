import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/download_service.dart';
import '../model/song.dart';

class LibraryProvider extends ChangeNotifier {
  static const String _countsKey = 'song_play_counts_v1';
  static const String _songsKey = 'song_library_store_v1';
  static const String _manualFavsKey = 'song_manual_favorites_v1';
  static const int autoDownloadThreshold = 3;
  static const int defaultTrendingDownloadCount = 25;

  final Map<String, int> _playCounts = {};
  final Map<String, Song> _songsById = {};
  final Set<String> _manualFavorites = {};

  List<Song> _downloadedCatalog = [];
  final Map<String, Song> _offlineById = {};
  final Map<String, Song> _offlineByName = {};

  final Set<String> _autoDownloadingIds = {};
  final Map<String, double> _downloadProgressById = {};

  // Default Top Trending offline sync state
  bool isSyncingTrendingOffline = false;
  bool _cancelTrendingSync = false;
  bool _hasStartedTrendingSync = false;
  int trendingTotalCount = 0;
  int trendingCompletedCount = 0;
  final Map<String, double> _trendingTrackFractions = {};

  String? lastAutoDownloadedMessage;
  bool _initialized = false;

  bool get initialized => _initialized;
  List<Song> get downloadedSongs => List.unmodifiable(_downloadedCatalog);

  Future<void> init() async {
    if (_initialized) return;
    final sp = await SharedPreferences.getInstance();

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

    await refreshDownloadedIndex();
    _initialized = true;
    notifyListeners();
  }

  Future<void> refreshDownloadedIndex() async {
    try {
      final catalog = await DownloadService.loadOfflineCatalog();
      _downloadedCatalog = catalog;
      _offlineById.clear();
      _offlineByName.clear();

      for (final s in catalog) {
        if (s.id.isNotEmpty) _offlineById[s.id] = s;
        final nameKey = DownloadService.sanitizeFileName(s.name).toLowerCase();
        _offlineByName[nameKey] = s;
        if (s.id.isNotEmpty) {
          _songsById[s.id] = _mergeOfflineIntoSong(_songsById[s.id] ?? s, s);
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('refreshDownloadedIndex error: $e');
    }
  }

  Song _mergeOfflineIntoSong(Song base, Song offline) {
    final validThumb =
        (offline.localImagePath != null &&
            offline.localImagePath!.isNotEmpty &&
            File(offline.localImagePath!).existsSync())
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
      primaryArtists: base.primaryArtists ?? offline.primaryArtists,
      duration: base.duration ?? offline.duration,
      language: base.language ?? offline.language,
      releaseYear: base.releaseYear ?? offline.releaseYear,
      images: base.images.isNotEmpty ? base.images : offline.images,
    );
  }

  /// Replaces/enriches an API Song with permanently stored offline audio,
  /// local thumbnail, and saved lyrics if already downloaded.
  Song resolveOffline(Song song) {
    final byId = song.id.isNotEmpty ? _offlineById[song.id] : null;
    if (byId != null) return _mergeOfflineIntoSong(song, byId);

    final nameKey = DownloadService.sanitizeFileName(song.name).toLowerCase();
    final byName = _offlineByName[nameKey];
    if (byName != null) return _mergeOfflineIntoSong(song, byName);

    return song;
  }

  int playCountFor(String songId) => _playCounts[songId] ?? 0;

  bool isManualFavorite(String songId) => _manualFavorites.contains(songId);

  bool isInPriorityFavorites(String songId) =>
      _manualFavorites.contains(songId) || playCountFor(songId) >= 2;

  String? getLocalPathForSong(Song song) {
    if (song.isLocal && File(song.localPath!).existsSync()) {
      return song.localPath;
    }
    final resolved = resolveOffline(song);
    if (resolved.localPath != null && File(resolved.localPath!).existsSync()) {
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

  /// Downloads audio + permanent thumbnail + lyrics with real byte progress.
  /// Never re-downloads if already permanently stored.
  Future<Song?> downloadSongWithProgress(Song song) async {
    if (isDownloaded(song)) {
      return resolveOffline(song);
    }

    _downloadProgressById[song.id] = 0.0;
    notifyListeners();

    final saved = await DownloadService.downloadSongComplete(
      song,
      onProgress: (received, total) {
        if (total > 0) {
          _downloadProgressById[song.id] = (received / total).clamp(0.0, 1.0);
        } else {
          _downloadProgressById[song.id] = -1.0;
        }
        notifyListeners();
      },
    );

    _downloadProgressById.remove(song.id);
    if (saved != null) {
      await refreshDownloadedIndex();
      unawaited(_persist());
    } else {
      notifyListeners();
    }
    return saved;
  }

  Future<bool> deleteDownloadedSong(Song song) async {
    final ok = await DownloadService.deleteOfflineSong(song);
    if (ok) {
      await refreshDownloadedIndex();
      if (song.id.isNotEmpty && _songsById.containsKey(song.id)) {
        _songsById[song.id] = Song.fromJson(
          _songsById[song.id]!.toJson()
            ..['localPath'] = null
            ..['localImagePath'] = null,
        );
      }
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

  /// Progressively downloads missing trending songs in small batches (2 at a time)
  /// with permanent thumbnails + lyrics. Skips any song already downloaded.
  Future<void> syncDefaultTrendingOffline(
    List<Song> trendingSongs, {
    int targetCount = defaultTrendingDownloadCount,
  }) async {
    if (_hasStartedTrendingSync || isSyncingTrendingOffline) return;
    if (!_initialized) await init();

    final targets = trendingSongs
        .where((s) => !s.isLocal && s.bestAudio != null && s.bestAudio!.isNotEmpty)
        .take(targetCount)
        .toList();

    if (targets.isEmpty) return;

    final pending = targets.where((s) => !isDownloaded(s)).toList();
    if (pending.isEmpty) {
      _hasStartedTrendingSync = true;
      return;
    }

    _hasStartedTrendingSync = true;
    _cancelTrendingSync = false;
    isSyncingTrendingOffline = true;
    trendingTotalCount = targets.length;
    trendingCompletedCount = targets.length - pending.length;
    _trendingTrackFractions.clear();
    notifyListeners();

    int cursor = 0;
    Future<void> worker() async {
      while (!_cancelTrendingSync) {
        if (cursor >= pending.length) break;
        final song = pending[cursor++];
        if (isDownloaded(song)) {
          trendingCompletedCount++;
          notifyListeners();
          continue;
        }

        _autoDownloadingIds.add(song.id);
        _downloadProgressById[song.id] = 0.0;
        _trendingTrackFractions[song.id] = 0.0;
        notifyListeners();

        final saved = await DownloadService.downloadSongComplete(
          song,
          onProgress: (received, total) {
            if (total > 0) {
              final frac = (received / total).clamp(0.0, 1.0);
              _downloadProgressById[song.id] = frac;
              _trendingTrackFractions[song.id] = frac;
              notifyListeners();
            }
          },
        );

        _autoDownloadingIds.remove(song.id);
        _downloadProgressById.remove(song.id);
        _trendingTrackFractions.remove(song.id);

        if (saved != null) {
          trendingCompletedCount++;
        }
        notifyListeners();
      }
    }

    await Future.wait([worker(), worker()]);

    isSyncingTrendingOffline = false;
    _trendingTrackFractions.clear();
    await refreshDownloadedIndex();
    unawaited(_persist());
  }

  void cancelTrendingSync() {
    _cancelTrendingSync = true;
    isSyncingTrendingOffline = false;
    _trendingTrackFractions.clear();
    notifyListeners();
  }

  /// Records a play for [song], updates priority favorites,
  /// and auto-downloads the track (audio + thumb + lyrics) on 3rd play.
  Future<void> recordPlay(Song song) async {
    if (song.id.isEmpty) return;

    _songsById[song.id] = resolveOffline(song);
    final newCount = (_playCounts[song.id] ?? 0) + 1;
    _playCounts[song.id] = newCount;
    notifyListeners();
    unawaited(_persist());

    if (newCount >= autoDownloadThreshold &&
        !song.isLocal &&
        !isDownloaded(song) &&
        !_autoDownloadingIds.contains(song.id)) {
      unawaited(_autoDownload(song));
    }
  }

  Future<void> _autoDownload(Song song) async {
    final url = song.bestAudio;
    if (url == null || url.isEmpty) return;

    _autoDownloadingIds.add(song.id);
    _downloadProgressById[song.id] = 0.0;
    notifyListeners();

    final saved = await DownloadService.downloadSongComplete(
      song,
      onProgress: (received, total) {
        if (total > 0) {
          _downloadProgressById[song.id] = (received / total).clamp(0.0, 1.0);
          notifyListeners();
        }
      },
    );

    _autoDownloadingIds.remove(song.id);
    _downloadProgressById.remove(song.id);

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
      final encodedSongs = _songsById.map((k, v) => MapEntry(k, v.toJson()));
      await sp.setString(_songsKey, jsonEncode(encodedSongs));
    } catch (e) {
      debugPrint('Failed to persist library stats: $e');
    }
  }
}
