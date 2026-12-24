import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';

import '../core/api_service.dart';
import '../core/audio_route_service.dart';
import '../core/lyrics_service.dart';
import '../model/song.dart';
import 'library_provider.dart';

class PlayerProvider extends ChangeNotifier {
  final AudioPlayer _player = AudioPlayer(
    useLazyPreparation: true,
    maxSkipsOnError: 3,
    audioLoadConfiguration: const AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        minBufferDuration: Duration(seconds: 12),
        maxBufferDuration: Duration(seconds: 28),
        bufferForPlaybackDuration: Duration(milliseconds: 550),
        bufferForPlaybackAfterRebufferDuration: Duration(milliseconds: 1100),
        prioritizeTimeOverSizeThresholds: true,
      ),
      darwinLoadControl: DarwinLoadControl(
        automaticallyWaitsToMinimizeStalling: false,
        preferredForwardBufferDuration: Duration(seconds: 12),
      ),
    ),
  );

  LibraryProvider? _library;
  String preferredQualityToken = '320';
  bool earCareEnabled = true;
  bool smoothFadeIn = true;
  bool eqEnabled = false;
  List<double> eqBandGainsDb = const [0.0, 0.0, 0.0, 0.0, 0.0];
  double bassBoostStrength = 0.0;
  Timer? _fadeTimer;
  int? _lastAndroidSessionId;
  bool _audioSessionActivated = false;

  // Resume Last Song state
  static const String _resumeFileName = 'last_playback_v1.json';
  Duration restoredPosition = Duration.zero;
  DateTime _lastResumeSaveAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _resumeRestored = false;

  final List<Song> _queue = [];
  int _index = -1;

  bool loading = false;
  bool isShuffling = false;
  LoopMode loopMode = LoopMode.off;
  double playbackSpeed = 1.0;
  String? lastPlaybackError;

  // Monotonic request counter prevents stale async loads from wedging newer taps.
  int _playbackRequestId = 0;
  final Set<String> _recoveryTriedKeys = {};

  // Smart Sleep Timer state
  Timer? _sleepTimer;
  DateTime? _sleepEndsAt;
  bool stopAfterCurrentTrack = false;
  bool _sleepFadingOut = false;

  // Call interruption & manual pause tracking
  bool _userPausedManually = false;
  bool _pausedByCallInterruption = false;
  String? _lastRecordedSongKey;

  DateTime? _lastSuggestionAttempt;
  int _suggestionFailures = 0;

  AudioPlayer get audio => _player;

  Song? get current =>
      (_index >= 0 && _index < _queue.length) ? _queue[_index] : null;

  List<Song> get queue => List.unmodifiable(_queue);

  int get queueIndex => _index;

  /// Shows restored timestamp when paused in idle cold-start state, otherwise live player position.
  Duration get displayPosition =>
      _player.processingState == ProcessingState.idle
      ? restoredPosition
      : _player.position;

  Duration get displayDuration {
    if (_player.duration != null && _player.duration! > Duration.zero) {
      return _player.duration!;
    }
    final secs = current?.duration;
    return (secs != null && secs > 0) ? Duration(seconds: secs) : Duration.zero;
  }

  bool get hasSleepTimer => _sleepEndsAt != null || stopAfterCurrentTrack;

  Duration? get sleepRemaining {
    if (_sleepEndsAt == null) return null;
    final rem = _sleepEndsAt!.difference(DateTime.now());
    return rem.isNegative ? Duration.zero : rem;
  }

  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<int?>? _currentIndexSub;
  StreamSubscription<PlayerException>? _errorSub;
  StreamSubscription<int?>? _androidSessionSub;
  StreamSubscription<Duration>? _positionSaveSub;
  StreamSubscription<void>? _becomingNoisySub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<String>? _callStateSub;

  double get _targetPlaybackGain => earCareEnabled ? 0.78 : 1.0;

  void _syncAndroidAudioFx() {
    if (!Platform.isAndroid || _lastAndroidSessionId == null) return;
    unawaited(
      AudioRouteService.instance.applyEqualizer(
        sessionId: _lastAndroidSessionId,
        eqEnabled: eqEnabled,
        bandGainsDb: eqBandGainsDb,
        bassBoost: bassBoostStrength,
        earCareEnabled: earCareEnabled,
      ),
    );
  }

  void updateEarCareSettings({
    required bool earCare,
    required bool fadeIn,
    required double maxCap,
  }) {
    earCareEnabled = earCare;
    smoothFadeIn = fadeIn;
    AudioRouteService.instance.updateEarCareSettings(
      enabled: earCare,
      maxCap: maxCap,
    );
    if (_fadeTimer == null || !(_fadeTimer?.isActive ?? false)) {
      unawaited(_player.setVolume(_targetPlaybackGain));
    }
    _syncAndroidAudioFx();
  }

  void updateEqualizerSettings({
    required bool enabled,
    required List<double> bandGainsDb,
    required double bassBoost,
  }) {
    eqEnabled = enabled;
    eqBandGainsDb = List<double>.from(bandGainsDb);
    bassBoostStrength = bassBoost;
    _syncAndroidAudioFx();
  }

  /// Starts playback WITHOUT awaiting `_player.play()` (because in `just_audio`
  /// on Android, `play()` does not resolve until playback finishes/pauses!).
  void _startPlaybackNonBlocking() {
    _fadeTimer?.cancel();
    final target = _targetPlaybackGain;

    if (!smoothFadeIn) {
      unawaited(_player.setVolume(target));
      unawaited(
        _player.play().catchError((Object e) {
          debugPrint('play() async error: $e');
        }),
      );
      return;
    }

    // Start clearly audible (~42% target) and ramp smoothly over 240ms.
    final startVol = (target * 0.42).clamp(0.15, target);
    unawaited(_player.setVolume(startVol));
    unawaited(
      _player.play().catchError((Object e) {
        debugPrint('play() async error: $e');
      }),
    );
    const steps = 5;
    int step = 0;
    _fadeTimer = Timer.periodic(const Duration(milliseconds: 48), (t) {
      step++;
      if (!_player.playing || step >= steps) {
        t.cancel();
        unawaited(_player.setVolume(target));
        return;
      }
      final v = startVol + ((target - startVol) * (step / steps));
      unawaited(_player.setVolume(v));
    });
  }

  Future<void> _fadeOutAndPause() async {
    _fadeTimer?.cancel();
    final startVol = _targetPlaybackGain;
    const steps = 8;
    for (var s = steps - 1; s >= 0; s--) {
      if (!_player.playing) break;
      await _player.setVolume((startVol * (s / steps)).clamp(0.0, 1.0));
      await Future<void>.delayed(const Duration(milliseconds: 220));
    }
    _userPausedManually = true;
    await _player.pause();
    await _player.setVolume(_targetPlaybackGain);
    notifyListeners();
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    playbackSpeed = clamped;
    try {
      await _player.setSpeed(clamped);
    } catch (e) {
      debugPrint('setSpeed error: $e');
    }
    notifyListeners();
  }

  void setSleepTimer(Duration? duration, {bool afterCurrent = false}) {
    _sleepTimer?.cancel();
    _sleepEndsAt = null;
    stopAfterCurrentTrack = afterCurrent;
    _sleepFadingOut = false;

    if (duration != null && duration > Duration.zero) {
      _sleepEndsAt = DateTime.now().add(duration);
      _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        final rem = sleepRemaining;
        if (rem == null) return;
        if (rem <= const Duration(seconds: 3) && !_sleepFadingOut) {
          _sleepFadingOut = true;
          _sleepTimer?.cancel();
          _sleepEndsAt = null;
          unawaited(_fadeOutAndPause());
          return;
        }
        notifyListeners();
      });
    }
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepEndsAt = null;
    stopAfterCurrentTrack = false;
    _sleepFadingOut = false;
    notifyListeners();
  }

  PlayerProvider({LibraryProvider? library}) {
    _library = library;
    unawaited(AudioRouteService.instance.init());
    _initSessionAndCallListeners();

    _currentIndexSub = _player.currentIndexStream.listen((idx) {
      if (idx == null || idx < 0 || idx >= _queue.length) return;
      if (_index != idx) {
        if (stopAfterCurrentTrack) {
          stopAfterCurrentTrack = false;
          _index = idx;
          _userPausedManually = true;
          unawaited(_player.pause());
          notifyListeners();
          return;
        }
        _index = idx;
        _onActiveTrackChanged();
        notifyListeners();
      }
    });

    _playerStateSub = _player.playerStateStream.listen((state) async {
      if (state.processingState == ProcessingState.completed) {
        if (stopAfterCurrentTrack) {
          stopAfterCurrentTrack = false;
          _userPausedManually = true;
          await _player.pause();
          notifyListeners();
          return;
        }
        if (loopMode == LoopMode.off && _index >= _queue.length - 1) {
          await _ensureQueueHasNext();
          if (_index < _queue.length - 1) {
            await playAtIndex(_index + 1);
          }
        }
      }
      notifyListeners();
    });

    _errorSub = _player.errorStream.listen((err) {
      debugPrint('AudioPlayer errorStream [${err.code}]: ${err.message}');
      if (_index >= 0 && _index < _queue.length && !_userPausedManually) {
        unawaited(_recoverFromFailedSource(index: _index, reqId: _playbackRequestId));
      }
    });

    if (Platform.isAndroid) {
      _androidSessionSub = _player.androidAudioSessionIdStream.listen((sid) {
        if (sid != null && sid > 0) {
          _lastAndroidSessionId = sid;
          _syncAndroidAudioFx();
        }
      });
    }

    _positionSaveSub = _player.positionStream.listen((pos) {
      if (_player.playing && current != null) {
        final now = DateTime.now();
        if (now.difference(_lastResumeSaveAt) >= const Duration(seconds: 5)) {
          _lastResumeSaveAt = now;
          unawaited(saveLastPlaybackState(overridePosition: pos));
        }
      }
    });
  }

  Future<File> _getResumeFile() async {
    final base = await getApplicationSupportDirectory();
    return File('${base.path}/$_resumeFileName');
  }

  /// Restores the last played song, queue, and timestamp cleanly on startup
  /// in a paused/ready state without auto-blasting audio.
  Future<void> restoreLastSession() async {
    if (_resumeRestored || _queue.isNotEmpty) return;
    _resumeRestored = true;
    try {
      final f = await _getResumeFile();
      if (!await f.exists()) return;
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final rawQueue = decoded['queue'] as List?;
      if (rawQueue == null || rawQueue.isEmpty) return;

      final loaded = rawQueue
          .whereType<Map>()
          .map((m) => Song.fromJson(Map<String, dynamic>.from(m)))
          .map((s) => _library?.resolveOffline(s) ?? s)
          .toList();
      if (loaded.isEmpty) return;

      final savedIdx = (decoded['index'] as int?) ?? 0;
      final savedMs = (decoded['positionMs'] as int?) ?? 0;

      _queue
        ..clear()
        ..addAll(loaded);
      _index = savedIdx.clamp(0, loaded.length - 1);
      restoredPosition = Duration(milliseconds: savedMs.clamp(0, 36000000));
      _userPausedManually = true;
      notifyListeners();
    } catch (e) {
      debugPrint('restoreLastSession skipped: $e');
    }
  }

  Future<void> saveLastPlaybackState({Duration? overridePosition}) async {
    if (_queue.isEmpty || _index < 0 || _index >= _queue.length) return;
    try {
      final f = await _getResumeFile();
      final posMs = (overridePosition ?? displayPosition).inMilliseconds;
      final payload = jsonEncode({
        'index': _index,
        'positionMs': posMs < 0 ? 0 : posMs,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'queue': _queue.take(30).map((s) => s.toJson()).toList(),
      });
      await f.writeAsString(payload);
    } catch (_) {}
  }

  Future<void> _clearResumeState() async {
    try {
      final f = await _getResumeFile();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> _ensureAudioSessionActive() async {
    try {
      final session = await AudioSession.instance;
      if (!_audioSessionActivated) {
        await session.setActive(true).timeout(const Duration(seconds: 2));
        _audioSessionActivated = true;
      } else {
        unawaited(session.setActive(true));
      }
    } catch (e) {
      debugPrint('AudioSession activate warning: $e');
    }
  }

  Future<void> _initSessionAndCallListeners() async {
    try {
      final session = await AudioSession.instance;
      _becomingNoisySub = session.becomingNoisyEventStream.listen((_) {
        if (_player.playing) {
          _userPausedManually = true;
          _pausedByCallInterruption = false;
          _player.pause();
        }
      });

      _interruptionSub = session.interruptionEventStream.listen((event) async {
        if (event.begin) {
          if (event.type == AudioInterruptionType.pause ||
              event.type == AudioInterruptionType.unknown) {
            await _handleCallOrInterruptionStart();
          } else if (event.type == AudioInterruptionType.duck) {
            await _player.setVolume((_targetPlaybackGain * 0.32).clamp(0.1, 0.35));
          }
        } else {
          if (event.type == AudioInterruptionType.duck) {
            await _player.setVolume(_targetPlaybackGain);
          } else if (event.type == AudioInterruptionType.pause ||
              event.type == AudioInterruptionType.unknown) {
            await _handleCallOrInterruptionEnd();
          }
        }
      });

      _callStateSub = AudioRouteService.instance.callStateStream.listen((
        state,
      ) async {
        if (state == 'started') {
          await _handleCallOrInterruptionStart();
        } else if (state == 'ended') {
          await _handleCallOrInterruptionEnd();
        }
      });
    } catch (e) {
      debugPrint('AudioSession listener error: $e');
    }
  }

  Future<void> _handleCallOrInterruptionStart() async {
    if (_player.playing && !_userPausedManually) {
      _pausedByCallInterruption = true;
      await _player.pause();
      notifyListeners();
    } else {
      // User already stopped/paused before answering -> do NOT auto-resume later
      _pausedByCallInterruption = false;
    }
  }

  Future<void> _handleCallOrInterruptionEnd() async {
    if (!_pausedByCallInterruption || _userPausedManually) {
      _pausedByCallInterruption = false;
      return;
    }
    _pausedByCallInterruption = false;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (_userPausedManually || current == null) return;

    try {
      await _ensureAudioSessionActive();
      unawaited(_reapplyOutputRouteIfSpeaker());
      _startPlaybackNonBlocking();
      notifyListeners();
    } catch (e) {
      debugPrint('Auto-resume after call failed: $e');
    }
  }

  void attachLibrary(LibraryProvider library) {
    _library = library;
  }

  /// Syncs active queue & current song thumbnails/metadata whenever offline
  /// catalog assets are downloaded or repaired in the background.
  void syncQueueMetadataFromLibrary() {
    if (_library == null || _queue.isEmpty) return;
    bool changed = false;
    for (var i = 0; i < _queue.length; i++) {
      final refreshed = _library!.resolveOffline(_queue[i]);
      if (refreshed.localImagePath != _queue[i].localImagePath ||
          refreshed.primaryArtists != _queue[i].primaryArtists ||
          refreshed.albumName != _queue[i].albumName ||
          refreshed.lyrics != _queue[i].lyrics) {
        _queue[i] = refreshed;
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  MediaItem _buildMediaItem(Song song) {
    Uri? artUri;
    final localThumb = song.localImagePath;
    if (localThumb != null && localThumb.isNotEmpty) {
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

  AudioSource? _toAudioSource(Song song, {String? overrideQuality}) {
    final resolved = _library?.resolveOffline(song) ?? song;
    final localPath =
        _library?.getLocalPathForSong(resolved) ?? resolved.localPath;
    if (localPath != null &&
        localPath.isNotEmpty &&
        File(localPath).existsSync()) {
      return AudioSource.file(localPath, tag: _buildMediaItem(resolved));
    }

    final token = overrideQuality ?? preferredQualityToken;
    final url =
        resolved.bestAudioFor(token) ??
        resolved.bestAudio ??
        resolved.url;
    if (url != null && url.isNotEmpty) {
      return AudioSource.uri(Uri.parse(url), tag: _buildMediaItem(resolved));
    }
    return null;
  }

  List<AudioSource> _buildAllSources() {
    final list = <AudioSource>[];
    for (final s in _queue) {
      final src = _toAudioSource(s);
      if (src != null) list.add(src);
    }
    return list;
  }

  Future<void> _reapplyOutputRouteIfSpeaker() async {
    if (AudioRouteService.instance.routeNotifier.value.mode ==
        AudioOutputMode.speaker) {
      await AudioRouteService.instance.setOutputMode(
        AudioOutputMode.speaker,
        deviceId: 'built_in_speaker',
      );
    }
  }

  void _onActiveTrackChanged() {
    final cur = current;
    if (cur == null) return;
    final key = '${_index}_${cur.id}';
    if (_lastRecordedSongKey != key) {
      _lastRecordedSongKey = key;
      unawaited(_library?.recordPlay(cur));
    }
    unawaited(saveLastPlaybackState(overridePosition: Duration.zero));
    unawaited(_reapplyOutputRouteIfSpeaker());
    unawaited(fetchLyricsForCurrent());
    if (!cur.isLocal && _index >= _queue.length - 2) {
      unawaited(_ensureQueueHasNext());
    }
  }

  /// Shuffles a fresh copy of [songs] for Mix Play and starts playback cleanly.
  Future<void> playMix(List<Song> songs) async {
    if (songs.isEmpty) return;
    final mix = List<Song>.from(songs);
    if (mix.length > 1) {
      mix.shuffle();
      final curId = current?.id;
      if (curId != null && curId.isNotEmpty && mix.first.id == curId) {
        final swap = mix.removeAt(0);
        mix.add(swap);
      }
    }
    await setQueue(mix, startIndex: 0, play: true);
  }

  /// Replaces the full queue safely with request cancellation, instant UI update,
  /// non-blocking playback startup, and automatic URL fallback/recovery.
  Future<void> setQueue(
    List<Song> songs, {
    int startIndex = 0,
    bool play = true,
  }) async {
    if (songs.isEmpty) return;

    final reqId = ++_playbackRequestId;
    _recoveryTriedKeys.clear();
    _userPausedManually = false;
    _pausedByCallInterruption = false;
    _lastRecordedSongKey = null;
    lastPlaybackError = null;

    final hydrated = songs
        .map((s) => _library?.resolveOffline(s) ?? s)
        .toList();

    // Update UI queue & current track IMMEDIATELY (synchronously) so PlayerScreen
    // never flashes empty or blocks navigation waiting on slow network calls.
    _queue
      ..clear()
      ..addAll(hydrated);
    isShuffling = false;
    _index = startIndex.clamp(0, hydrated.length - 1);
    loading = true;
    notifyListeners();

    final playableSongs = <Song>[];
    final sources = <AudioSource>[];
    int mappedStart = 0;

    for (var i = 0; i < hydrated.length; i++) {
      var s = hydrated[i];
      var src = _toAudioSource(s);
      if (src == null && i == startIndex && s.id.isNotEmpty) {
        final full = await _fetchFullSong(s.id);
        if (reqId != _playbackRequestId) return;
        if (full != null) {
          s = full;
          src = _toAudioSource(s);
        }
      }
      if (src != null) {
        if (i == startIndex) mappedStart = playableSongs.length;
        playableSongs.add(s);
        sources.add(src);
      }
    }

    if (reqId != _playbackRequestId) return;

    _queue
      ..clear()
      ..addAll(playableSongs);
    _index = playableSongs.isNotEmpty
        ? mappedStart.clamp(0, playableSongs.length - 1)
        : -1;

    if (_index == -1 || sources.isEmpty) {
      loading = false;
      notifyListeners();
      return;
    }

    final startSong = _queue[_index];
    if (!startSong.isLocal) {
      _library?.pauseTrendingBrieflyForPlayback();
    }

    loading = true;
    notifyListeners();

    try {
      await _ensureAudioSessionActive();
      if (reqId != _playbackRequestId) return;

      if (_player.shuffleModeEnabled) {
        unawaited(_player.setShuffleModeEnabled(false));
      }

      await _player
          .setAudioSources(sources, initialIndex: _index)
          .timeout(const Duration(seconds: 12));
      if (reqId != _playbackRequestId) return;

      if (playbackSpeed != 1.0) {
        unawaited(_player.setSpeed(playbackSpeed));
      }
      unawaited(_reapplyOutputRouteIfSpeaker());

      if (play) {
        _startPlaybackNonBlocking();
        _onActiveTrackChanged();
      }
    } catch (e) {
      debugPrint('setQueue playback error: $e');
      if (reqId == _playbackRequestId && play) {
        await _recoverFromFailedSource(index: _index, reqId: reqId);
      }
    } finally {
      if (reqId == _playbackRequestId) {
        loading = false;
        notifyListeners();
        unawaited(_ensureQueueHasNext());
      }
    }
  }

  /// Automatically recovers when a track URL is expired (403/404) or stalled:
  /// 1) Refreshes URLs via `getSongById` or falls back to lower bitrate,
  /// 2) Otherwise advances to the next playable song in `_queue` (max 3 hops).
  Future<void> _recoverFromFailedSource({
    required int index,
    required int reqId,
    int hops = 0,
  }) async {
    if (reqId != _playbackRequestId || _queue.isEmpty) return;
    if (index < 0 || index >= _queue.length) return;
    if (hops >= 3) {
      lastPlaybackError = 'Unable to stream tracks. Check connection or try another song.';
      loading = false;
      notifyListeners();
      return;
    }

    final song = _queue[index];
    final recoverKey = '${song.id}_$reqId';

    if (!song.isLocal &&
        song.id.isNotEmpty &&
        !_recoveryTriedKeys.contains(recoverKey)) {
      _recoveryTriedKeys.add(recoverKey);

      // 1. Try fresh URL fetch from API (expired cached CDN link fix)
      final fresh = await _fetchFullSong(song.id);
      if (reqId != _playbackRequestId) return;

      AudioSource? altSrc;
      if (fresh != null) {
        _queue[index] = fresh;
        altSrc = _toAudioSource(fresh);
      }

      // 2. Fallback to lighter bitrate if preferred bitrate failed
      altSrc ??= _toAudioSource(song, overrideQuality: '160') ??
          _toAudioSource(song, overrideQuality: '96');

      if (altSrc != null) {
        try {
          final updatedSources = _buildAllSources();
          if (updatedSources.isNotEmpty) {
            final safeIdx = index.clamp(0, updatedSources.length - 1);
            await _player
                .setAudioSources(updatedSources, initialIndex: safeIdx)
                .timeout(const Duration(seconds: 10));
            if (reqId != _playbackRequestId) return;
            _index = safeIdx;
            _startPlaybackNonBlocking();
            _onActiveTrackChanged();
            loading = false;
            notifyListeners();
            return;
          }
        } catch (e) {
          debugPrint('Recovered source failed for ${song.name}: $e');
        }
      }
    }

    // Move on to next track in queue so Mix / Playlist never gets stuck!
    if (index + 1 < _queue.length && reqId == _playbackRequestId) {
      final nextIdx = index + 1;
      _index = nextIdx;
      notifyListeners();
      try {
        final rebuilt = _buildAllSources();
        if (rebuilt.isNotEmpty) {
          await _player
              .setAudioSources(
                rebuilt,
                initialIndex: nextIdx.clamp(0, rebuilt.length - 1),
              )
              .timeout(const Duration(seconds: 10));
          if (reqId != _playbackRequestId) return;
          _startPlaybackNonBlocking();
          _onActiveTrackChanged();
          loading = false;
          notifyListeners();
          return;
        }
      } catch (e) {
        debugPrint('Skip recovery error at $nextIdx: $e');
      }
      await _recoverFromFailedSource(
        index: nextIdx,
        reqId: reqId,
        hops: hops + 1,
      );
    } else {
      lastPlaybackError = 'Track unavailable right now';
      loading = false;
      notifyListeners();
    }
  }

  Future<Song?> _fetchFullSong(String id) async {
    try {
      final res = await ApiService.instance
          .getSongById(id)
          .timeout(const Duration(seconds: 6));
      if (!res.ok || res.value == null) return null;
      final root = res.value!;
      dynamic payload = root['data'] ?? root;
      if (payload is List && payload.isNotEmpty) {
        payload = payload.first;
      }
      if (payload is Map) {
        final full = Song.fromJson(Map<String, dynamic>.from(payload));
        return _library?.resolveOffline(full) ?? full;
      }
    } catch (e) {
      debugPrint('_fetchFullSong timeout/error: $e');
    }
    return null;
  }

  void enqueue(Song s, {bool playIfEmpty = false}) {
    final resolved = _library?.resolveOffline(s) ?? s;
    final src = _toAudioSource(resolved);
    if (src == null) return;
    _queue.add(resolved);
    unawaited(_player.addAudioSource(src));
    notifyListeners();
    if (playIfEmpty && _index == -1) {
      unawaited(playAtIndex(_queue.length - 1));
    }
  }

  Future<void> removeAt(int idx) async {
    if (idx < 0 || idx >= _queue.length) return;
    final removingCurrent = idx == _index;
    _queue.removeAt(idx);
    await _player.removeAudioSourceAt(idx);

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
    final resolved = _library?.resolveOffline(s) ?? s;
    final src = _toAudioSource(resolved);
    if (src == null) return;
    final insertAt = (_index >= 0) ? _index + 1 : 0;
    _queue.insert(insertAt, resolved);
    if (_player.processingState != ProcessingState.idle &&
        _player.audioSources.length == _queue.length - 1) {
      await _player.insertAudioSource(insertAt, src);
    }
    await playAtIndex(insertAt);
  }

  Future<void> enqueueNext(Song s) async {
    final resolved = _library?.resolveOffline(s) ?? s;
    final src = _toAudioSource(resolved);
    if (src == null) return;
    if (_queue.isEmpty) {
      await setQueue([resolved], startIndex: 0, play: true);
      return;
    }
    final existingIdx = _queue.indexWhere((x) => x.id == resolved.id);
    if (existingIdx != -1 && existingIdx != _index) {
      final insertAt = _index >= 0
          ? (existingIdx < _index ? _index : _index + 1)
          : 0;
      await moveQueueItem(existingIdx, insertAt);
      return;
    }
    final insertAt = (_index >= 0) ? _index + 1 : 0;
    _queue.insert(insertAt, resolved);
    if (_player.audioSources.length == _queue.length - 1) {
      await _player.insertAudioSource(insertAt, src);
    }
    notifyListeners();
  }

  /// Moves a queue item from [oldIndex] to final index [newIndex] (`0..length-1`,
  /// matching Flutter 3.50 `ReorderableListView.onReorderItem` semantics).
  Future<void> moveQueueItem(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    final targetIndex = newIndex.clamp(0, _queue.length - 1);
    if (oldIndex == targetIndex) return;

    final moved = _queue.removeAt(oldIndex);
    _queue.insert(targetIndex, moved);

    if (_index == oldIndex) {
      _index = targetIndex;
    } else if (oldIndex < _index && targetIndex >= _index) {
      _index--;
    } else if (oldIndex > _index && targetIndex <= _index) {
      _index++;
    }

    if (_player.audioSources.length == _queue.length) {
      await _player.moveAudioSource(oldIndex, targetIndex);
    }
    notifyListeners();
  }

  /// Jumps immediately to [idx], automatically rebuilding ExoPlayer's playlist if
  /// the player fell into `ProcessingState.idle` or drifted out of sync.
  Future<void> playAtIndex(int idx, {Duration? initialPosition}) async {
    if (idx < 0 || idx >= _queue.length) return;

    final reqId = ++_playbackRequestId;
    _userPausedManually = false;
    _pausedByCallInterruption = false;
    lastPlaybackError = null;
    _index = idx;
    restoredPosition = Duration.zero;
    loading = true;
    notifyListeners();

    final targetSong = _queue[idx];
    if (!targetSong.isLocal) {
      _library?.pauseTrendingBrieflyForPlayback();
    }

    try {
      await _ensureAudioSessionActive();
      if (reqId != _playbackRequestId) return;

      final needsRebuild =
          _player.processingState == ProcessingState.idle ||
          _player.audioSources.length != _queue.length;

      if (needsRebuild) {
        final rebuilt = _buildAllSources();
        if (rebuilt.isEmpty) return;
        await _player
            .setAudioSources(
              rebuilt,
              initialIndex: idx.clamp(0, rebuilt.length - 1),
              initialPosition: initialPosition ?? Duration.zero,
            )
            .timeout(const Duration(seconds: 12));
      } else {
        await _player
            .seek(initialPosition ?? Duration.zero, index: idx)
            .timeout(const Duration(seconds: 8));
      }

      if (reqId != _playbackRequestId) return;
      if (playbackSpeed != 1.0) {
        unawaited(_player.setSpeed(playbackSpeed));
      }
      unawaited(_reapplyOutputRouteIfSpeaker());
      _startPlaybackNonBlocking();
      _onActiveTrackChanged();
    } catch (e) {
      debugPrint('playAtIndex error: $e');
      if (reqId == _playbackRequestId) {
        await _recoverFromFailedSource(index: idx, reqId: reqId);
      }
    } finally {
      if (reqId == _playbackRequestId) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> playSong(Song s) async {
    final idx = _queue.indexWhere((x) => x.id == s.id);
    if (idx != -1 && _player.processingState != ProcessingState.idle) {
      await playAtIndex(idx);
      return;
    }
    await setQueue([s], startIndex: 0, play: true);
  }

  Future<void> previous() async {
    _userPausedManually = false;
    _pausedByCallInterruption = false;
    try {
      if (_player.position.inSeconds > 3 &&
          _player.processingState != ProcessingState.idle) {
        await _player.seek(Duration.zero);
        _startPlaybackNonBlocking();
        notifyListeners();
        return;
      }

      final prevIdx =
          _player.previousIndex ??
          (_index > 0
              ? _index - 1
              : (loopMode == LoopMode.all && _queue.isNotEmpty
                    ? _queue.length - 1
                    : null));

      if (prevIdx != null && prevIdx >= 0 && prevIdx < _queue.length) {
        await playAtIndex(prevIdx);
      } else if (_index >= 0 && _index < _queue.length) {
        await playAtIndex(_index);
      }
    } catch (e, st) {
      debugPrint('previous() failed: $e\n$st');
    } finally {
      notifyListeners();
    }
  }

  Future<void> next() async {
    _userPausedManually = false;
    _pausedByCallInterruption = false;
    try {
      final candidateIdx =
          _player.nextIndex ??
          (_index + 1 < _queue.length
              ? _index + 1
              : (loopMode == LoopMode.all && _queue.isNotEmpty ? 0 : null));

      if (candidateIdx != null &&
          candidateIdx >= 0 &&
          candidateIdx < _queue.length) {
        await playAtIndex(candidateIdx);
        return;
      }

      await _ensureQueueHasNext();

      final fetchedNext =
          _player.nextIndex ?? (_index + 1 < _queue.length ? _index + 1 : null);
      if (fetchedNext != null &&
          fetchedNext >= 0 &&
          fetchedNext < _queue.length) {
        await playAtIndex(fetchedNext);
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
      _userPausedManually = true;
      _pausedByCallInterruption = false;
      await _player.pause();
      unawaited(saveLastPlaybackState());
    } else {
      _userPausedManually = false;
      _pausedByCallInterruption = false;
      if (_player.processingState == ProcessingState.idle &&
          _index >= 0 &&
          _index < _queue.length) {
        final startAt = restoredPosition;
        await playAtIndex(
          _index,
          initialPosition: startAt > Duration.zero ? startAt : null,
        );
        return;
      }
      await _ensureAudioSessionActive();
      unawaited(_reapplyOutputRouteIfSpeaker());
      _startPlaybackNonBlocking();
    }
    notifyListeners();
  }

  Future<void> seek(Duration pos) async {
    if (_player.processingState == ProcessingState.idle &&
        _index >= 0 &&
        _index < _queue.length) {
      restoredPosition = pos;
      notifyListeners();
      unawaited(saveLastPlaybackState(overridePosition: pos));
      return;
    }
    await _player.seek(pos);
    unawaited(saveLastPlaybackState(overridePosition: pos));
  }

  Future<void> cycleLoopMode() async {
    loopMode = {
      LoopMode.off: LoopMode.one,
      LoopMode.one: LoopMode.all,
      LoopMode.all: LoopMode.off,
    }[loopMode]!;
    await _player.setLoopMode(loopMode);
    notifyListeners();
  }

  Future<void> toggleShuffle() async {
    isShuffling = !isShuffling;
    await _player.setShuffleModeEnabled(isShuffling);
    if (isShuffling) {
      await _player.shuffle();
    }
    notifyListeners();
  }

  Future<void> onOfflineSongDeleted(Song deleted) async {
    final delName = deleted.name.trim().toLowerCase();
    for (var i = _queue.length - 1; i >= 0; i--) {
      final s = _queue[i];
      if ((deleted.id.isNotEmpty && s.id == deleted.id) ||
          (deleted.localPath != null && s.localPath == deleted.localPath) ||
          (deleted.id.isEmpty && s.name.trim().toLowerCase() == delName)) {
        await removeAt(i);
      }
    }
  }

  Future<void> clearQueue() async {
    _playbackRequestId++;
    _userPausedManually = true;
    _pausedByCallInterruption = false;
    loading = false;
    restoredPosition = Duration.zero;
    await _player.stop();
    await _player.clearAudioSources();
    _queue.clear();
    isShuffling = false;
    _index = -1;
    unawaited(_clearResumeState());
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
        final newSources = <AudioSource>[];
        for (final s in suggestions) {
          final hydrated = _library?.resolveOffline(s) ?? s;
          if (_queue.indexWhere((x) => x.id == hydrated.id) == -1) {
            final src = _toAudioSource(hydrated);
            if (src != null) {
              _queue.add(hydrated);
              newSources.add(src);
            }
          }
        }
        if (newSources.isNotEmpty) {
          await _player.addAudioSources(newSources);
          notifyListeners();
        }
      }
    } catch (e, st) {
      debugPrint('Exception fetching suggestions: $e\n$st');
    }
  }

  Future<String?> fetchLyricsForCurrent() async {
    final cur = current;
    if (cur == null) return null;
    if (cur.lyrics != null && cur.lyrics!.isNotEmpty) return cur.lyrics;

    final fetched = await LyricsService.instance.resolveLyricsForSong(cur);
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
    _fadeTimer?.cancel();
    _sleepTimer?.cancel();
    _playerStateSub?.cancel();
    _currentIndexSub?.cancel();
    _errorSub?.cancel();
    _androidSessionSub?.cancel();
    _positionSaveSub?.cancel();
    _becomingNoisySub?.cancel();
    _interruptionSub?.cancel();
    _callStateSub?.cancel();
    _player.dispose();
    super.dispose();
  }
}
