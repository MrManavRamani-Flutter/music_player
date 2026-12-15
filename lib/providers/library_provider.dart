import 'dart:async';
import 'dart:convert';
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
  final Map<String, String> _localPathsByName = {};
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
      final files = await DownloadService.getDownloadedSongs();
      _localPathsByName.clear();
      for (final f in files) {
        final name = f.uri.pathSegments.last
            .replaceAll(RegExp(r'\.mp3$', caseSensitive: false), '')
            .toLowerCase();
        _localPathsByName[name] = f.path;
      }
      notifyListeners();
    } catch (_) {}
  }

  int playCountFor(String songId) => _playCounts[songId] ?? 0;

  bool isManualFavorite(String songId) => _manualFavorites.contains(songId);

  bool isInPriorityFavorites(String songId) =>
      _manualFavorites.contains(songId) || playCountFor(songId) >= 2;

  String? getLocalPathForSong(Song song) {
    if (song.isLocal) return song.localPath;
    final key = DownloadService.sanitizeFileName(song.name).toLowerCase();
    return _localPathsByName[key];
  }

  bool isDownloaded(Song song) => getLocalPathForSong(song) != null;

  bool isDownloading(String songId) =>
      _autoDownloadingIds.contains(songId) ||
      _downloadProgressById.containsKey(songId);

  /// Real byte-level progress (0.0..1.0) or null if unknown / not downloading.
  double? downloadProgressFor(String songId) {
    final val = _downloadProgressById[songId];
    if (val == null || val < 0) return null;
    return val;
  }

  /// Real overall progress (0.0..1.0) for the default 25 trending offline sync.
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

    final list = ids.map((id) => _songsById[id]).whereType<Song>().toList();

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
    _songsById[song.id] = song;
    if (_manualFavorites.contains(song.id)) {
      _manualFavorites.remove(song.id);
    } else {
      _manualFavorites.add(song.id);
    }
    notifyListeners();
    await _persist();
  }

  /// Downloads a single song while tracking real byte-level progress.
  Future<String?> downloadSongWithProgress(Song song) async {
    final url = song.bestAudio;
    if (url == null || url.isEmpty) return null;

    _downloadProgressById[song.id] = 0.0;
    notifyListeners();

    final path = await DownloadService.downloadSong(
      url,
      song.name,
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
    if (path != null) {
      final key = DownloadService.sanitizeFileName(song.name).toLowerCase();
      _localPathsByName[key] = path;
      _songsById[song.id] = song;
      unawaited(_persist());
    }
    notifyListeners();
    return path;
  }

  /// Progressively downloads the top 25 trending songs in small batches (2 at a time)
  /// so default trending music is ready for instant offline playback.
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

    // Process 2 downloads concurrently to stay fast without choking bandwidth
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

        final savedPath = await DownloadService.downloadSong(
          song.bestAudio!,
          song.name,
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

        if (savedPath != null) {
          final key = DownloadService.sanitizeFileName(song.name).toLowerCase();
          _localPathsByName[key] = savedPath;
          _songsById[song.id] = song;
          trendingCompletedCount++;
        }
        notifyListeners();
      }
    }

    await Future.wait([worker(), worker()]);

    isSyncingTrendingOffline = false;
    _trendingTrackFractions.clear();
    notifyListeners();
    unawaited(_persist());
  }

  void cancelTrendingSync() {
    _cancelTrendingSync = true;
    isSyncingTrendingOffline = false;
    _trendingTrackFractions.clear();
    notifyListeners();
  }

  /// Records a play for [song], updates priority favorites,
  /// and auto-downloads the track if played >= 3 times and not yet downloaded.
  Future<void> recordPlay(Song song) async {
    if (song.id.isEmpty) return;

    _songsById[song.id] = song;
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

    final savedPath = await DownloadService.downloadSong(
      url,
      song.name,
      onProgress: (received, total) {
        if (total > 0) {
          _downloadProgressById[song.id] = (received / total).clamp(0.0, 1.0);
          notifyListeners();
        }
      },
    );

    _autoDownloadingIds.remove(song.id);
    _downloadProgressById.remove(song.id);

    if (savedPath != null) {
      final key = DownloadService.sanitizeFileName(song.name).toLowerCase();
      _localPathsByName[key] = savedPath;
      lastAutoDownloadedMessage =
          'Auto-downloaded "${song.name}" for offline listening (played 3+ times)';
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
