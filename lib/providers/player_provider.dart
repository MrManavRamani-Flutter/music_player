import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../core/api_service.dart';
import '../core/audio_route_service.dart';
import '../core/download_service.dart';
import '../model/song.dart';
import 'library_provider.dart';

class PlayerProvider extends ChangeNotifier {
  final AudioPlayer _player = AudioPlayer();
  LibraryProvider? _library;

  final List<Song> _queue = [];
  int _index = -1;

  bool loading = false;
  bool isShuffling = false;
  LoopMode loopMode = LoopMode.off;

  DateTime? _lastSuggestionAttempt;
  int _suggestionFailures = 0;

  AudioPlayer get audio => _player;

  Song? get current =>
      (_index >= 0 && _index < _queue.length) ? _queue[_index] : null;

  List<Song> get queue => List.unmodifiable(_queue);
  List<Song>? _originalQueue;

  int get queueIndex => _index;

  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<void>? _becomingNoisySub;

  PlayerProvider({LibraryProvider? library}) {
    _library = library;
    unawaited(AudioRouteService.instance.init());
    _initAudioSessionListeners();
    _playerStateSub = _player.playerStateStream.listen((state) async {
      if (state.processingState == ProcessingState.completed) {
        await _handleCompletion();
      }
      notifyListeners();
    });
  }

  Future<void> _initAudioSessionListeners() async {
    try {
      final session = await AudioSession.instance;
      _becomingNoisySub = session.becomingNoisyEventStream.listen((_) {
        // Pause cleanly if AirPods / headphones are disconnected while playing
        if (_player.playing) {
          _player.pause();
        }
      });
    } catch (_) {}
  }

  void attachLibrary(LibraryProvider library) {
    _library = library;
  }

  MediaItem _buildMediaItem(Song song) {
    Uri? artUri;
    final localThumb = song.localImagePath;
    if (localThumb != null &&
        localThumb.isNotEmpty &&
        File(localThumb).existsSync()) {
      artUri = Uri.file(localThumb);
    } else {
      final artUrl = song.bestImage;
      if (artUrl != null && artUrl.isNotEmpty) {
        artUri = Uri.tryParse(artUrl);
      }
    }

    return MediaItem(
      id: song.id.isNotEmpty ? song.id : song.name,
      title: song.name,
      artist: song.singers ?? song.primaryArtists ?? 'Friend Music',
      album: song.albumName ?? 'Friend Music',
      duration: song.duration != null
          ? Duration(seconds: song.duration!)
          : null,
      artUri: artUri,
    );
  }

  Future<void> setQueue(
    List<Song> songs, {
    int startIndex = 0,
    bool play = true,
  }) async {
    _queue
      ..clear()
      ..addAll(songs);
    _originalQueue = null;
    isShuffling = false;
    _index = songs.isNotEmpty ? startIndex.clamp(0, songs.length - 1) : -1;
    notifyListeners();
    if (play && _index != -1) await playAtIndex(_index);
  }

  void enqueue(Song s, {bool playIfEmpty = false}) {
    _queue.add(s);
    notifyListeners();
    if (playIfEmpty && _index == -1) {
      playAtIndex(_queue.length - 1);
    }
  }

  Future<void> removeAt(int idx) async {
    if (idx < 0 || idx >= _queue.length) return;
    final removingCurrent = idx == _index;
    _queue.removeAt(idx);

    if (_queue.isEmpty) {
      await clearQueue();
      return;
    }

    if (idx < _index) {
      _index--;
    } else if (removingCurrent) {
      _index = _index.clamp(0, _queue.length - 1);
      await playAtIndex(_index);
      return;
    }
    notifyListeners();
  }

  Future<void> playNow(Song s) async {
    final insertAt = (_index >= 0) ? _index + 1 : 0;
    _queue.insert(insertAt, s);
    await playAtIndex(insertAt);
  }

  /// Play song at given index with background MediaItem metadata & offline-first support.
  Future<void> playAtIndex(int idx) async {
    if (idx < 0 || idx >= _queue.length) return;

    _index = idx;
    loading = true;
    notifyListeners();

    final Song partial = _library?.resolveOffline(_queue[_index]) ?? _queue[_index];
    _queue[_index] = partial;
    Song full = partial;

    try {
      final session = await AudioSession.instance;
      await session.setActive(true);

      final localPath = _library?.getLocalPathForSong(partial) ?? partial.localPath;
      if (localPath != null && localPath.isNotEmpty) {
        await _player.setAudioSource(
          AudioSource.file(localPath, tag: _buildMediaItem(full)),
        );
        if (AudioRouteService.instance.routeNotifier.value.mode ==
            AudioOutputMode.speaker) {
          unawaited(
            AudioRouteService.instance.setOutputMode(
              AudioOutputMode.speaker,
              deviceId: 'built_in_speaker',
            ),
          );
        }
        await _player.play();
        unawaited(_library?.recordPlay(full));
        return;
      }

      if ((partial.bestAudio == null || partial.bestAudio!.isEmpty) &&
          (partial.url == null || partial.url!.isEmpty)) {
        final res = await ApiService.instance.getSongById(partial.id);
        if (res.ok && res.value != null) {
          final root = res.value!;
          dynamic payload = root['data'] ?? root;
          if (payload is List && payload.isNotEmpty) {
            payload = payload.first;
          }
          if (payload is Map) {
            full = Song.fromJson(Map<String, dynamic>.from(payload));
            _queue[_index] = full;
          }
        } else {
          debugPrint('getSongById failed: ${res.error}');
        }
      }

      final url = full.bestAudio ?? full.url;
      if (url == null || url.isEmpty) {
        throw Exception('No playable URL available');
      }

      await _player.setAudioSource(
        AudioSource.uri(Uri.parse(url), tag: _buildMediaItem(full)),
      );
      if (AudioRouteService.instance.routeNotifier.value.mode ==
          AudioOutputMode.speaker) {
        unawaited(
          AudioRouteService.instance.setOutputMode(
            AudioOutputMode.speaker,
            deviceId: 'built_in_speaker',
          ),
        );
      }
      await _player.play();
      unawaited(_library?.recordPlay(full));
    } catch (e) {
      debugPrint('playAtIndex error: $e');
    } finally {
      loading = false;
      notifyListeners();
      if (!full.isLocal) {
        unawaited(_ensureQueueHasNext());
      }
    }
  }

  Future<void> playSong(Song s) async {
    final idx = _queue.indexWhere((x) => x.id == s.id);
    if (idx != -1) {
      await playAtIndex(idx);
      return;
    }

    _queue.add(s);
    await playAtIndex(_queue.length - 1);
  }

  Future<void> previous() async {
    try {
      if (_index > 0) {
        await playAtIndex(_index - 1);
      } else {
        await _player.seek(Duration.zero);
        await _player.play();
      }
    } catch (e, st) {
      debugPrint('previous() failed: $e\n$st');
    } finally {
      notifyListeners();
    }
  }

  Future<void> next() async {
    try {
      if (_index < _queue.length - 1) {
        await playAtIndex(_index + 1);
        return;
      }

      await _ensureQueueHasNext();

      if (_index < _queue.length - 1) {
        await playAtIndex(_index + 1);
        return;
      }

      debugPrint('PlayerProvider.next(): no next track available');
    } catch (e, st) {
      debugPrint('next() failed: $e\n$st');
    } finally {
      notifyListeners();
    }
  }

  Future<void> togglePlay() async {
    if (_player.playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
    notifyListeners();
  }

  Future<void> seek(Duration pos) => _player.seek(pos);

  Future<void> cycleLoopMode() async {
    loopMode = {
      LoopMode.off: LoopMode.one,
      LoopMode.one: LoopMode.all,
      LoopMode.all: LoopMode.off,
    }[loopMode]!;
    await _player.setLoopMode(loopMode);
    notifyListeners();
  }

  void toggleShuffle() {
    isShuffling = !isShuffling;

    if (isShuffling) {
      _originalQueue = List<Song>.from(_queue);

      if (_queue.isEmpty) {
        notifyListeners();
        return;
      }

      final cur = current;
      final others = <Song>[];
      for (var i = 0; i < _queue.length; i++) {
        if (i != _index) others.add(_queue[i]);
      }
      others.shuffle();

      final newQueue = <Song>[];
      if (cur != null) newQueue.add(cur);
      newQueue.addAll(others);

      _queue
        ..clear()
        ..addAll(newQueue);

      _index = (cur != null) ? 0 : -1;
    } else {
      if (_originalQueue != null && _originalQueue!.isNotEmpty) {
        final curId = current?.id;
        _queue
          ..clear()
          ..addAll(_originalQueue!);

        if (curId != null) {
          final newIndex = _queue.indexWhere((s) => s.id == curId);
          _index = newIndex >= 0 ? newIndex : 0;
        } else {
          _index = -1;
        }
        _originalQueue = null;
      }
    }

    notifyListeners();
  }

  Future<void> clearQueue() async {
    await _player.stop();
    _queue.clear();
    _originalQueue = null;
    isShuffling = false;
    _index = -1;
    notifyListeners();
  }

  Future<void> _ensureQueueHasNext() async {
    final now = DateTime.now();
    if (_lastSuggestionAttempt != null &&
        now.difference(_lastSuggestionAttempt!) < const Duration(seconds: 20)) {
      return;
    }
    _lastSuggestionAttempt = now;

    if (_index < _queue.length - 1) return;
    final Song? cur = current;
    if (cur == null || cur.isLocal) return;

    try {
      final res = await ApiService.instance.getSongSuggestions(
        cur.id,
        limit: 8,
      );

      if (!res.ok) {
        _suggestionFailures++;
        debugPrint('Suggestions API error: ${res.error}');
        if (_suggestionFailures > 2) {
          _lastSuggestionAttempt = DateTime.now().add(
            const Duration(seconds: 30),
          );
        }
        return;
      }

      _suggestionFailures = 0;
      final root = res.value;
      if (root == null) return;

      final dynamic rawData = root['data'] ?? root;
      if (rawData == null) return;

      final List<Song> suggestions = [];
      if (rawData is List) {
        for (final item in rawData) {
          if (item is Map) {
            suggestions.add(Song.fromJson(Map<String, dynamic>.from(item)));
          } else if (item is String) {
            final decoded = jsonDecode(item);
            if (decoded is Map) {
              suggestions.add(Song.fromJson(Map<String, dynamic>.from(decoded)));
            }
          }
        }
      } else if (rawData is Map) {
        suggestions.add(Song.fromJson(Map<String, dynamic>.from(rawData)));
      }

      if (suggestions.isNotEmpty) {
        for (final s in suggestions) {
          if (_queue.indexWhere((x) => x.id == s.id) == -1) {
            _queue.add(s);
          }
        }
        notifyListeners();
      }
    } catch (e, st) {
      debugPrint('Exception fetching suggestions: $e\n$st');
    }
  }

  Future<void> _handleCompletion() async {
    if (loopMode == LoopMode.one) {
      await _player.seek(Duration.zero);
      await _player.play();
      return;
    }

    if (_index < _queue.length - 1) {
      await next();
      return;
    }

    if (loopMode == LoopMode.all && _queue.isNotEmpty) {
      await playAtIndex(0);
      return;
    }

    await _player.stop();
    notifyListeners();
  }

  Future<String?> fetchLyricsForCurrent() async {
    final cur = current;
    if (cur == null) return null;
    if (cur.lyrics != null && cur.lyrics!.isNotEmpty) return cur.lyrics;
    if (cur.id.isEmpty) return null;

    final fetched = await DownloadService.fetchCleanLyrics(cur.id);
    if (fetched != null && fetched.isNotEmpty) {
      if (_index >= 0 && _index < _queue.length && _queue[_index].id == cur.id) {
        _queue[_index] = _queue[_index].copyWith(
          lyrics: fetched,
          hasLyrics: true,
        );
        notifyListeners();
      }
      unawaited(_library?.saveSongLyrics(cur, fetched));
    }
    return fetched;
  }

  @override
  void dispose() {
    _playerStateSub?.cancel();
    _becomingNoisySub?.cancel();
    _player.dispose();
    super.dispose();
  }
}
