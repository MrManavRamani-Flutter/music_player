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

  final Map<String, int> _playCounts = {};
  final Map<String, Song> _songsById = {};
  final Set<String> _manualFavorites = {};
  final Map<String, String> _localPathsByName = {};
  final Set<String> _autoDownloadingIds = {};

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

  bool isAutoDownloading(String songId) =>
      _autoDownloadingIds.contains(songId);

  /// Priority-ordered favorites list:
  /// Includes songs played >= 2 times or manually favorited,
  /// sorted by play count descending (most-listened first).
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
    _songsById[song.id] = song;
    if (_manualFavorites.contains(song.id)) {
      _manualFavorites.remove(song.id);
    } else {
      _manualFavorites.add(song.id);
    }
    notifyListeners();
    await _persist();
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
    notifyListeners();

    final savedPath = await DownloadService.downloadSong(url, song.name);
    _autoDownloadingIds.remove(song.id);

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

