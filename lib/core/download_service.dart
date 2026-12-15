import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../model/song.dart';
import 'api_service.dart';

class DownloadService {
  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 2),
      persistentConnection: true,
    ),
  );

  static const String _catalogFileName = 'offline_catalog_v1.json';

  /// Returns permanent storage directory (never temp/cache) that persists
  /// until the user explicitly deletes files or uninstalls the app.
  static Future<Directory> getMusicDirectory() async {
    final Directory baseDir;
    if (Platform.isAndroid) {
      baseDir =
          await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
    } else {
      baseDir = await getApplicationDocumentsDirectory();
    }

    final musicDir = Directory('${baseDir.path}/MusicDownloads');
    if (!musicDir.existsSync()) {
      musicDir.createSync(recursive: true);
    }
    return musicDir;
  }

  static Future<Directory> _getThumbsDirectory() async {
    final musicDir = await getMusicDirectory();
    final thumbsDir = Directory('${musicDir.path}/thumbs');
    if (!thumbsDir.existsSync()) {
      thumbsDir.createSync(recursive: true);
    }
    return thumbsDir;
  }

  static Future<File> _getCatalogFile() async {
    final musicDir = await getMusicDirectory();
    return File('${musicDir.path}/$_catalogFileName');
  }

  /// Sanitizes a song title or ID into a safe filename.
  static String sanitizeFileName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty
        ? 'track_${DateTime.now().millisecondsSinceEpoch}'
        : cleaned;
  }

  /// Returns the local `.mp3` path if the song is already downloaded, else null.
  static Future<String?> getLocalSongPath(String songName) async {
    final folder = await getMusicDirectory();
    final safeName = sanitizeFileName(songName);
    final file = File('${folder.path}/$safeName.mp3');
    if (await file.exists() && await file.length() > 1024) {
      return file.path;
    }
    return null;
  }

  static Future<bool> isSongDownloaded(String songName) async =>
      (await getLocalSongPath(songName)) != null;

  /// Lists all downloaded `.mp3` files sorted newest-first.
  static Future<List<File>> getDownloadedSongs() async {
    final folder = await getMusicDirectory();
    final files = folder
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.mp3'))
        .toList();

    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files;
  }

  /// Loads the permanent offline catalog (audio + thumbnail + lyrics + metadata),
  /// verifies files exist on disk, and includes any legacy `.mp3` files found.
  static Future<List<Song>> loadOfflineCatalog() async {
    final catalogFile = await _getCatalogFile();
    final filesOnDisk = await getDownloadedSongs();
    final diskPaths = filesOnDisk.map((f) => f.path).toSet();

    final List<Song> catalog = [];
    final Set<String> seenPaths = {};

    if (await catalogFile.exists()) {
      try {
        final raw = await catalogFile.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map) {
                var song = Song.fromJson(Map<String, dynamic>.from(item));
                final p = song.localPath;
                if (p != null &&
                    diskPaths.contains(p) &&
                    File(p).lengthSync() > 1024) {
                  // Verify thumbnail file still exists
                  if (song.localImagePath != null &&
                      !File(song.localImagePath!).existsSync()) {
                    song = song.copyWith(localImagePath: '');
                  }
                  catalog.add(song);
                  seenPaths.add(p);
                }
              }
            }
          }
        }
      } catch (e) {
        debugPrint('Failed reading offline catalog: $e');
      }
    }

    // Backfill any `.mp3` files on disk not yet in the catalog
    bool addedLegacy = false;
    for (final f in filesOnDisk) {
      if (!seenPaths.contains(f.path) && f.lengthSync() > 1024) {
        final name = f.uri.pathSegments.last
            .replaceAll(RegExp(r'\.mp3$', caseSensitive: false), '');
        catalog.add(
          Song.local(id: f.path, name: name, filePath: f.path),
        );
        addedLegacy = true;
      }
    }

    if (addedLegacy) {
      await saveOfflineCatalog(catalog);
    }

    return catalog;
  }

  static Future<void> saveOfflineCatalog(List<Song> songs) async {
    try {
      final catalogFile = await _getCatalogFile();
      final encoded = jsonEncode(songs.map((s) => s.toJson()).toList());
      await catalogFile.writeAsString(encoded);
    } catch (e) {
      debugPrint('Failed saving offline catalog: $e');
    }
  }

  /// Downloads cover thumbnail permanently to `thumbs/<id>.jpg`.
  static Future<String?> downloadThumbnail(String? imageUrl, String key) async {
    if (imageUrl == null || imageUrl.trim().isEmpty) return null;
    try {
      final thumbsDir = await _getThumbsDirectory();
      final safeKey = sanitizeFileName(key);
      final savePath = '${thumbsDir.path}/$safeKey.jpg';
      final file = File(savePath);
      if (await file.exists() && await file.length() > 256) {
        return savePath;
      }
      await _dio.download(imageUrl, savePath);
      if (await file.exists() && await file.length() > 256) {
        return savePath;
      }
    } catch (e) {
      debugPrint('Thumbnail download skipped: $e');
    }
    return null;
  }

  /// Fetches and cleans lyrics from the API when available.
  static Future<String?> fetchCleanLyrics(String songId) async {
    if (songId.isEmpty) return null;
    try {
      final res = await ApiService.instance.getSongLyrics(songId);
      if (!res.ok || res.value == null) return null;
      final data = res.value!['data'];
      if (data is Map && data['lyrics'] != null) {
        final raw = data['lyrics'].toString();
        final formatted = raw
            .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
            .replaceAll(RegExp(r'<[^>]*>'), '')
            .trim();
        return formatted.isNotEmpty ? formatted : null;
      }
    } catch (e) {
      debugPrint('Lyrics fetch skipped: $e');
    }
    return null;
  }

  /// Downloads audio + permanent thumbnail + lyrics (if available) and persists
  /// them into `offline_catalog_v1.json`. Never re-downloads an existing track.
  static Future<Song?> downloadSongComplete(
    Song song, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final catalog = await loadOfflineCatalog();
    final safeNameKey = sanitizeFileName(song.name).toLowerCase();

    // 1. Check if already permanently stored by ID or sanitized file name
    final existingIdx = catalog.indexWhere(
      (s) =>
          (song.id.isNotEmpty && s.id == song.id) ||
          sanitizeFileName(s.name).toLowerCase() == safeNameKey,
    );

    if (existingIdx != -1) {
      var existing = catalog[existingIdx];
      bool changed = false;

      // Backfill thumbnail if missing
      if ((existing.localImagePath == null ||
              existing.localImagePath!.isEmpty ||
              !File(existing.localImagePath!).existsSync()) &&
          (song.bestImage ?? existing.bestImage) != null) {
        final thumb = await downloadThumbnail(
          song.bestImage ?? existing.bestImage,
          existing.id.isNotEmpty ? existing.id : existing.name,
        );
        if (thumb != null) {
          existing = existing.copyWith(localImagePath: thumb);
          changed = true;
        }
      }

      // Backfill lyrics if missing
      if ((existing.lyrics == null || existing.lyrics!.isEmpty) &&
          (song.hasLyrics || existing.hasLyrics) &&
          song.id.isNotEmpty) {
        final lyr = await fetchCleanLyrics(song.id);
        if (lyr != null) {
          existing = existing.copyWith(lyrics: lyr, hasLyrics: true);
          changed = true;
        }
      }

      if (changed) {
        catalog[existingIdx] = existing;
        await saveOfflineCatalog(catalog);
      }
      return existing;
    }

    // 2. Download fresh audio to permanent storage
    final audioUrl = song.bestAudio;
    if (audioUrl == null || audioUrl.trim().isEmpty) return null;

    try {
      final folder = await getMusicDirectory();
      final safeName = sanitizeFileName(song.name);
      final savePath = '${folder.path}/$safeName.mp3';

      if (!File(savePath).existsSync() || File(savePath).lengthSync() <= 1024) {
        await _dio.download(
          audioUrl,
          savePath,
          cancelToken: cancelToken,
          onReceiveProgress: onProgress,
        );
      }

      if (cancelToken?.isCancelled ?? false) {
        final partial = File(savePath);
        if (await partial.exists()) await partial.delete();
        return null;
      }

      // Download cover thumbnail + fetch lyrics in parallel
      final thumbFuture = downloadThumbnail(
        song.bestImage,
        song.id.isNotEmpty ? song.id : safeName,
      );
      final lyricsFuture = (song.hasLyrics && song.id.isNotEmpty)
          ? fetchCleanLyrics(song.id)
          : Future<String?>.value(song.lyrics);

      final results = await Future.wait([thumbFuture, lyricsFuture]);
      final thumbPath = results[0];
      final lyricsText = results[1];

      final savedSong = song.copyWith(
        localPath: savePath,
        localImagePath: thumbPath,
        lyrics: lyricsText,
        hasLyrics:
            song.hasLyrics || (lyricsText != null && lyricsText.isNotEmpty),
      );

      // Put newest download at the top of the catalog
      catalog.removeWhere(
        (s) =>
            (savedSong.id.isNotEmpty && s.id == savedSong.id) ||
            s.localPath == savePath,
      );
      catalog.insert(0, savedSong);
      await saveOfflineCatalog(catalog);

      return savedSong;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        final folder = await getMusicDirectory();
        final partial = File('${folder.path}/${sanitizeFileName(song.name)}.mp3');
        if (await partial.exists()) await partial.delete();
        return null;
      }
      debugPrint('Download error: $e');
      return null;
    } catch (e) {
      debugPrint('Download error: $e');
      return null;
    }
  }

  /// Legacy helper preserved for compatibility.
  static Future<String?> downloadSong(
    String url,
    String fileName, {
    void Function(int received, int total)? onProgress,
  }) async {
    if (url.trim().isEmpty) return null;

    try {
      final existing = await getLocalSongPath(fileName);
      if (existing != null) return existing;

      final folder = await getMusicDirectory();
      final safeName = sanitizeFileName(fileName);
      final savePath = '${folder.path}/$safeName.mp3';

      await _dio.download(
        url,
        savePath,
        onReceiveProgress: onProgress,
      );

      return savePath;
    } catch (e) {
      debugPrint('Download error: $e');
      return null;
    }
  }

  /// Deletes a downloaded song, its local thumbnail, and removes it from catalog.
  static Future<bool> deleteOfflineSong(Song song) async {
    try {
      final path = song.localPath;
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
      final thumbPath = song.localImagePath;
      if (thumbPath != null && thumbPath.isNotEmpty) {
        final thumbFile = File(thumbPath);
        if (await thumbFile.exists()) await thumbFile.delete();
      }

      final catalog = await loadOfflineCatalog();
      catalog.removeWhere(
        (s) =>
            (song.id.isNotEmpty && s.id == song.id) ||
            (path != null && s.localPath == path),
      );
      await saveOfflineCatalog(catalog);
      return true;
    } catch (e) {
      debugPrint('Delete offline song error: $e');
      return false;
    }
  }

  static Future<bool> deleteSong(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Delete error: $e');
      return false;
    }
  }
}
