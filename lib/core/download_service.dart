import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class DownloadService {
  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 2),
    ),
  );

  /// Returns a permanent music folder inside the app's storage.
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

  /// Sanitizes a song title into a safe filename.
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
    if (await file.exists() && await file.length() > 0) {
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

  /// Downloads a song to permanent app storage with optional progress callback.
  /// If already downloaded, returns the existing file path immediately.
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

  /// Deletes a downloaded song file.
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
