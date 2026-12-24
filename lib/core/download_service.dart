import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../model/song.dart';
import 'api_service.dart';
import 'lyrics_service.dart';

class DownloadService {
  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 3),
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

  /// Returns any saved partial progress (0.0..1.0) from `.mp3.part` + `.part.meta`
  /// so paused downloads resume from exact byte offset instead of 0%.
  static Future<double?> getPartialProgress(String songName) async {
    try {
      final folder = await getMusicDirectory();
      final safeName = sanitizeFileName(songName);
      final partFile = File('${folder.path}/$safeName.mp3.part');
      final metaFile = File('${folder.path}/$safeName.mp3.part.meta');
      if (!await partFile.exists()) return null;
      final existing = await partFile.length();
      if (existing <= 0) return null;
      if (await metaFile.exists()) {
        final raw = await metaFile.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded['totalBytes'] is int) {
          final total = decoded['totalBytes'] as int;
          if (total > 0) return (existing / total).clamp(0.0, 0.99);
        }
      }
      return 0.01;
    } catch (_) {
      return null;
    }
  }

  /// Deletes `.mp3.part` and `.part.meta` only when user explicitly cancels a track.
  static Future<void> discardPartialDownload(String songName) async {
    try {
      final folder = await getMusicDirectory();
      final safeName = sanitizeFileName(songName);
      final partFile = File('${folder.path}/$safeName.mp3.part');
      final metaFile = File('${folder.path}/$safeName.mp3.part.meta');
      if (await partFile.exists()) await partFile.delete();
      if (await metaFile.exists()) await metaFile.delete();
    } catch (e) {
      debugPrint('Discard partial error: $e');
    }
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
                    await File(p).length() > 1024) {
                  if (song.localImagePath != null &&
                      song.localImagePath!.isNotEmpty &&
                      !await File(song.localImagePath!).exists()) {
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

    bool addedLegacy = false;
    for (final f in filesOnDisk) {
      if (!seenPaths.contains(f.path) && await f.length() > 1024) {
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
  /// Tries [imageUrl] first, then any URLs in [fallbackImages] (highest quality first).
  static Future<String?> downloadThumbnail(
    String? imageUrl,
    String key, {
    List<ImageInfo> fallbackImages = const [],
  }) async {
    final candidates = <String>[];
    if (imageUrl != null && imageUrl.trim().isNotEmpty) {
      candidates.add(imageUrl.trim());
    }
    for (final img in fallbackImages.reversed) {
      final u = img.url.trim();
      if (u.isNotEmpty && !candidates.contains(u)) {
        candidates.add(u);
      }
    }
    if (candidates.isEmpty) return null;

    try {
      final thumbsDir = await _getThumbsDirectory();
      final safeKey = sanitizeFileName(key);
      final savePath = '${thumbsDir.path}/$safeKey.jpg';
      final file = File(savePath);
      if (await file.exists() && await file.length() > 256) {
        return savePath;
      }
      for (final url in candidates) {
        try {
          await _dio.download(url, savePath);
          if (await file.exists() && await file.length() > 256) {
            return savePath;
          }
        } catch (_) {
          // Try next resolution candidate
        }
      }
    } catch (e) {
      debugPrint('Thumbnail download skipped: $e');
    }
    return null;
  }

  static const Set<String> _genericTrackNames = {
    'trending',
    'unknown',
    'top',
    'song',
    'songs',
    'audio',
    'music',
    'track',
  };

  static final Set<String> _attemptedAssetRepairKeys = {};

  static bool _needsThumbnail(Song s) =>
      s.localImagePath == null ||
      s.localImagePath!.isEmpty ||
      !File(s.localImagePath!).existsSync() ||
      File(s.localImagePath!).lengthSync() <= 256;

  static bool _isLegacyMetadata(Song s) =>
      s.images.isEmpty ||
      s.primaryArtists == 'Downloaded Track' ||
      s.id.startsWith('/') ||
      s.id.toLowerCase().endsWith('.mp3');

  static Future<MapEntry<bool, Song>> _repairSingleSongAsset(Song s) async {
    bool songUpdated = false;
    Song source = s;

    if (source.images.isEmpty || _isLegacyMetadata(source)) {
      try {
        if (source.id.isNotEmpty &&
            !source.id.contains('/') &&
            !source.id.toLowerCase().endsWith('.mp3')) {
          final byId = await ApiService.instance.getSongById(source.id);
          final rawData = byId.value?['data'];
          Map<String, dynamic>? map;
          if (rawData is List && rawData.isNotEmpty && rawData.first is Map) {
            map = Map<String, dynamic>.from(rawData.first as Map);
          } else if (rawData is Map) {
            map = Map<String, dynamic>.from(rawData);
          }
          if (map != null) {
            final fetched = Song.fromJson(map);
            source = source.copyWith(
              id: fetched.id.isNotEmpty ? fetched.id : source.id,
              images: fetched.images.isNotEmpty ? fetched.images : source.images,
              primaryArtists: fetched.primaryArtists ?? source.primaryArtists,
              singers: fetched.singers ?? source.singers,
              albumName: fetched.albumName ?? source.albumName,
              duration: fetched.duration ?? source.duration,
              language: fetched.language ?? source.language,
              releaseYear: fetched.releaseYear ?? source.releaseYear,
              hasLyrics: source.hasLyrics || fetched.hasLyrics,
            );
            songUpdated = true;
          }
        }

        if (source.images.isEmpty) {
          final cleanQuery = source.name
              .replaceAll('_', ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          final lowerClean = cleanQuery.toLowerCase();
          if (cleanQuery.length >= 3 && !_genericTrackNames.contains(lowerClean)) {
            final searchRes = await ApiService.instance.searchSongs(
              cleanQuery,
              page: 1,
              limit: 3,
            );
            final rawData = searchRes.value?['data'];
            final list = rawData is Map
                ? (rawData['results'] as List? ?? const [])
                : (rawData is List ? rawData : const []);
            if (list.isNotEmpty && list.first is Map) {
              final fetched = Song.fromJson(
                Map<String, dynamic>.from(list.first as Map),
              );
              source = source.copyWith(
                id: (source.id.contains('/') || source.id.isEmpty) &&
                        fetched.id.isNotEmpty
                    ? fetched.id
                    : source.id,
                images: fetched.images.isNotEmpty
                    ? fetched.images
                    : source.images,
                primaryArtists:
                    (source.primaryArtists == 'Downloaded Track' ||
                            source.primaryArtists == null)
                        ? fetched.primaryArtists
                        : source.primaryArtists,
                singers: source.singers ?? fetched.singers,
                albumName: source.albumName ?? fetched.albumName,
                duration: source.duration ?? fetched.duration,
                language: source.language ?? fetched.language,
                releaseYear: source.releaseYear ?? fetched.releaseYear,
                hasLyrics: source.hasLyrics || fetched.hasLyrics,
              );
              songUpdated = true;
            }
          }
        }
      } catch (_) {}
    }

    if (_needsThumbnail(source)) {
      final key = (source.id.isNotEmpty && !source.id.contains('/'))
          ? source.id
          : source.name;
      final thumbPath = await downloadThumbnail(
        source.bestImage,
        key,
        fallbackImages: source.images,
      );
      if (thumbPath != null && thumbPath.isNotEmpty) {
        source = source.copyWith(localImagePath: thumbPath);
        songUpdated = true;
      }
    }

    final repairKey = source.id.isNotEmpty ? source.id : source.name;
    if ((source.lyrics == null || source.lyrics!.isEmpty) &&
        !_genericTrackNames.contains(source.name.trim().toLowerCase()) &&
        !_attemptedAssetRepairKeys.contains(repairKey)) {
      _attemptedAssetRepairKeys.add(repairKey);
      final lyr = await LyricsService.instance.resolveLyricsForSong(source);
      if (lyr != null && lyr.isNotEmpty) {
        source = source.copyWith(lyrics: lyr, hasLyrics: true);
        songUpdated = true;
      }
    }

    return MapEntry(songUpdated, source);
  }

  /// Backfills missing cover thumbnails (`thumbs/*.jpg`) and recovers metadata/lyrics
  /// in bounded parallel batches so offline tracks stay complete without hammering APIs.
  static Future<List<Song>?> repairMissingOfflineAssets(
    List<Song> currentCatalog,
  ) async {
    bool anyUpdated = false;
    final updated = List<Song>.from(currentCatalog);
    final candidateIndices = <int>[];

    for (var i = 0; i < updated.length; i++) {
      final s = updated[i];
      if (_needsThumbnail(s) || _isLegacyMetadata(s)) {
        candidateIndices.add(i);
      }
    }

    for (var start = 0; start < candidateIndices.length; start += 2) {
      final batch = candidateIndices.sublist(
        start,
        (start + 2).clamp(0, candidateIndices.length),
      );
      final results = await Future.wait(
        batch.map((idx) => _repairSingleSongAsset(updated[idx])),
      );
      for (var j = 0; j < batch.length; j++) {
        if (results[j].key) {
          updated[batch[j]] = results[j].value;
          anyUpdated = true;
        }
      }
    }

    if (anyUpdated) {
      await saveOfflineCatalog(updated);
      return updated;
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

  static int _parseTotalFromHeaders(Headers headers, int existingOffset) {
    final contentRange = headers.value('content-range');
    if (contentRange != null) {
      final slashIdx = contentRange.lastIndexOf('/');
      if (slashIdx != -1) {
        final totalStr = contentRange.substring(slashIdx + 1).trim();
        final parsed = int.tryParse(totalStr);
        if (parsed != null && parsed > 0) return parsed;
      }
    }
    final contentLengthStr = headers.value('content-length');
    final contentLen = int.tryParse(contentLengthStr ?? '');
    if (contentLen != null && contentLen > 0) {
      return existingOffset + contentLen;
    }
    return -1;
  }

  /// Resumable stream download using `.mp3.part` + HTTP `Range: bytes=<offset>-`.
  /// When paused/stopped (`CancelToken`), keeps `.mp3.part` & `.part.meta` on disk
  /// so resuming continues from the exact byte offset without re-downloading!
  static Future<void> _downloadWithResume(
    String audioUrl,
    String finalSavePath, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final finalFile = File(finalSavePath);
    if (await finalFile.exists() && await finalFile.length() > 1024) {
      final len = await finalFile.length();
      onProgress?.call(len, len);
      return;
    }

    final partFile = File('$finalSavePath.part');
    final metaFile = File('$finalSavePath.part.meta');
    int existingBytes = 0;
    if (await partFile.exists()) {
      existingBytes = await partFile.length();
      // Only resume partial bytes if `.part.meta` matches the same URL (avoids mixing bitrates).
      if (existingBytes > 0 && await metaFile.exists()) {
        try {
          final metaRaw = await metaFile.readAsString();
          final decoded = jsonDecode(metaRaw);
          if (decoded is Map &&
              decoded['url'] is String &&
              (decoded['url'] as String).isNotEmpty &&
              decoded['url'] != audioUrl) {
            existingBytes = 0;
          }
        } catch (_) {}
      }
    }

    final headers = <String, dynamic>{};
    if (existingBytes > 0) {
      headers['Range'] = 'bytes=$existingBytes-';
    }

    final response = await _dio.get<ResponseBody>(
      audioUrl,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        headers: headers,
        validateStatus: (status) =>
            status != null && (status == 200 || status == 206 || status == 416),
      ),
    );

    final statusCode = response.statusCode ?? 200;

    // 416 means requested offset >= server length -> file already fully downloaded
    if (statusCode == 416 && existingBytes > 1024) {
      await partFile.rename(finalSavePath);
      if (await metaFile.exists()) await metaFile.delete();
      onProgress?.call(existingBytes, existingBytes);
      return;
    }

    final bool appending = statusCode == 206 && existingBytes > 0;
    final int baseOffset = appending ? existingBytes : 0;
    final int totalBytes = _parseTotalFromHeaders(response.headers, baseOffset);

    if (totalBytes > 0) {
      await metaFile.writeAsString(
        jsonEncode({'totalBytes': totalBytes, 'url': audioUrl}),
      );
    }

    if (baseOffset > 0 && totalBytes > 0) {
      onProgress?.call(baseOffset, totalBytes);
    }

    final sink = partFile.openWrite(
      mode: appending ? FileMode.append : FileMode.write,
    );

    int receivedTotal = baseOffset;
    try {
      final stream = response.data?.stream;
      if (stream != null) {
        await for (final chunk in stream) {
          if (cancelToken?.isCancelled ?? false) {
            break;
          }
          sink.add(chunk);
          receivedTotal += chunk.length;
          onProgress?.call(receivedTotal, totalBytes);
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (cancelToken?.isCancelled ?? false) {
      // Keep `.mp3.part` and `.part.meta` intact on pause/stop!
      throw DioException.requestCancelled(
        requestOptions: response.requestOptions,
        reason: 'Paused by user',
      );
    }

    // Completed cleanly -> atomically promote `.part` to final `.mp3`
    if (await partFile.exists() && await partFile.length() > 1024) {
      await partFile.rename(finalSavePath);
    }
    if (await metaFile.exists()) {
      await metaFile.delete();
    }
  }

  /// Downloads audio (byte-resumable) + permanent thumbnail + lyrics and saves
  /// into `offline_catalog_v1.json`. Never re-downloads an existing track.
  static Future<Song?> downloadSongComplete(
    Song song, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final catalog = await loadOfflineCatalog();
    final safeNameKey = sanitizeFileName(song.name).toLowerCase();

    final existingIdx = catalog.indexWhere(
      (s) =>
          (song.id.isNotEmpty && s.id == song.id) ||
          ((s.id.isEmpty || s.id.contains('/') || song.id.isEmpty) &&
              sanitizeFileName(s.name).toLowerCase() == safeNameKey),
    );

    if (existingIdx != -1) {
      var existing = catalog[existingIdx];
      bool changed = false;

      if ((existing.localImagePath == null ||
              existing.localImagePath!.isEmpty ||
              !File(existing.localImagePath!).existsSync()) &&
          ((song.bestImage ?? existing.bestImage) != null ||
              song.images.isNotEmpty ||
              existing.images.isNotEmpty)) {
        final thumb = await downloadThumbnail(
          song.bestImage ?? existing.bestImage,
          existing.id.isNotEmpty ? existing.id : existing.name,
          fallbackImages: song.images.isNotEmpty ? song.images : existing.images,
        );
        if (thumb != null) {
          existing = existing.copyWith(
            localImagePath: thumb,
            images: existing.images.isNotEmpty ? existing.images : song.images,
          );
          changed = true;
        }
      }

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

    var effectiveSong = song;
    var candidates = effectiveSong.audioCandidatesFor();
    if (candidates.isEmpty && effectiveSong.id.isNotEmpty) {
      final refreshed = await _refreshSongDetails(effectiveSong.id);
      if (refreshed != null) {
        effectiveSong = refreshed;
        candidates = effectiveSong.audioCandidatesFor();
      }
    }
    if (candidates.isEmpty) return null;

    try {
      final folder = await getMusicDirectory();
      final safeName = sanitizeFileName(effectiveSong.name);
      var savePath = '${folder.path}/$safeName.mp3';
      if (effectiveSong.id.isNotEmpty) {
        final occupiedByOther = catalog.any(
          (s) =>
              s.localPath == savePath &&
              s.id.isNotEmpty &&
              s.id != effectiveSong.id,
        );
        if (occupiedByOther) {
          final shortId = sanitizeFileName(effectiveSong.id);
          savePath = '${folder.path}/${safeName}_$shortId.mp3';
        }
      }

      var downloadedOk = await _tryDownloadFromCandidates(
        candidates,
        savePath,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );

      // If cached CDN URLs returned 403/404, fetch fresh track URLs by ID and retry
      if (!downloadedOk &&
          !(cancelToken?.isCancelled ?? false) &&
          effectiveSong.id.isNotEmpty) {
        final refreshed = await _refreshSongDetails(effectiveSong.id);
        if (refreshed != null) {
          effectiveSong = refreshed;
          final freshUrls = refreshed
              .audioCandidatesFor()
              .where((u) => !candidates.contains(u))
              .toList();
          if (freshUrls.isNotEmpty) {
            downloadedOk = await _tryDownloadFromCandidates(
              freshUrls,
              savePath,
              onProgress: onProgress,
              cancelToken: cancelToken,
            );
          }
        }
      }

      if (!downloadedOk || (cancelToken?.isCancelled ?? false)) {
        return null;
      }

      final thumbFuture = downloadThumbnail(
        effectiveSong.bestImage,
        effectiveSong.id.isNotEmpty ? effectiveSong.id : safeName,
        fallbackImages: effectiveSong.images,
      );
      final lyricsFuture = LyricsService.instance.resolveLyricsForSong(
        effectiveSong,
      );

      final results = await Future.wait([thumbFuture, lyricsFuture]);
      final thumbPath = results[0];
      final lyricsText = results[1];

      final savedSong = effectiveSong.copyWith(
        localPath: savePath,
        localImagePath: thumbPath,
        lyrics: lyricsText,
        hasLyrics:
            effectiveSong.hasLyrics ||
            (lyricsText != null && lyricsText.isNotEmpty),
      );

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
        // Keep `.mp3.part` intact so Resume continues from exact byte offset!
        return null;
      }
      debugPrint('Download error: $e');
      return null;
    } catch (e) {
      debugPrint('Download error: $e');
      return null;
    }
  }

  static Future<Song?> _refreshSongDetails(String songId) async {
    try {
      final res = await ApiService.instance
          .getSongById(songId)
          .timeout(const Duration(seconds: 6));
      final rawData = res.value?['data'];
      Map<String, dynamic>? map;
      if (rawData is List && rawData.isNotEmpty && rawData.first is Map) {
        map = Map<String, dynamic>.from(rawData.first as Map);
      } else if (rawData is Map) {
        map = Map<String, dynamic>.from(rawData);
      }
      if (map != null) return Song.fromJson(map);
    } catch (_) {}
    return null;
  }

  static Future<bool> _tryDownloadFromCandidates(
    List<String> urls,
    String savePath, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    for (final url in urls) {
      if (cancelToken?.isCancelled ?? false) return false;
      try {
        await _downloadWithResume(
          url,
          savePath,
          onProgress: onProgress,
          cancelToken: cancelToken,
        );
        return true;
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
        debugPrint('Download candidate failed (${e.response?.statusCode}): $url');
      } catch (e) {
        debugPrint('Download candidate failed: $e');
      }
    }
    return false;
  }

  static Future<String?> downloadSong(
    String url,
    String fileName, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (url.trim().isEmpty) return null;

    try {
      final existing = await getLocalSongPath(fileName);
      if (existing != null) return existing;

      final folder = await getMusicDirectory();
      final safeName = sanitizeFileName(fileName);
      final savePath = '${folder.path}/$safeName.mp3';

      await _downloadWithResume(
        url,
        savePath,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );

      return savePath;
    } catch (e) {
      debugPrint('Download error: $e');
      return null;
    }
  }

  /// Deletes a downloaded song, any `.part` file, its local thumbnail, and removes it from catalog.
  static Future<bool> deleteOfflineSong(Song song) async {
    try {
      final path = song.localPath;
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
      await discardPartialDownload(song.name);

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
