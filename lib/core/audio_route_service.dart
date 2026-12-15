import 'dart:async';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AudioOutputMode { auto, speaker }

class AudioRouteInfo {
  final String currentDevice;
  final bool isBluetoothConnected;
  final bool isHeadphonesConnected;
  final AudioOutputMode mode;

  const AudioRouteInfo({
    required this.currentDevice,
    required this.isBluetoothConnected,
    required this.isHeadphonesConnected,
    required this.mode,
  });

  factory AudioRouteInfo.initial() => const AudioRouteInfo(
    currentDevice: 'Phone Speaker',
    isBluetoothConnected: false,
    isHeadphonesConnected: false,
    mode: AudioOutputMode.auto,
  );

  factory AudioRouteInfo.fromMap(Map<dynamic, dynamic> map) {
    final modeStr = map['mode']?.toString() ?? 'auto';
    return AudioRouteInfo(
      currentDevice: map['currentDevice']?.toString() ?? 'Phone Speaker',
      isBluetoothConnected: map['isBluetoothConnected'] == true,
      isHeadphonesConnected: map['isHeadphonesConnected'] == true,
      mode: modeStr == 'speaker' ? AudioOutputMode.speaker : AudioOutputMode.auto,
    );
  }
}

class AudioRouteService {
  AudioRouteService._();

  static final AudioRouteService instance = AudioRouteService._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.music_player/audio_route',
  );
  static const String _prefModeKey = 'audio_output_mode_v1';

  final ValueNotifier<AudioRouteInfo> routeNotifier = ValueNotifier(
    AudioRouteInfo.initial(),
  );

  StreamSubscription<void>? _devicesSub;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onRouteChanged' && call.arguments is Map) {
        routeNotifier.value = AudioRouteInfo.fromMap(
          call.arguments as Map<dynamic, dynamic>,
        );
      }
    });

    try {
      final session = await AudioSession.instance;
      _devicesSub = session.devicesChangedEventStream.listen((_) {
        refreshRouteInfo();
      });
    } catch (_) {}

    final sp = await SharedPreferences.getInstance();
    final saved = sp.getString(_prefModeKey);
    final mode = saved == 'speaker'
        ? AudioOutputMode.speaker
        : AudioOutputMode.auto;
    await setOutputMode(mode);
  }

  Future<AudioRouteInfo> refreshRouteInfo() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getAudioRouteInfo',
      );
      if (res != null) {
        final info = AudioRouteInfo.fromMap(res);
        routeNotifier.value = info;
        return info;
      }
    } catch (e) {
      debugPrint('getAudioRouteInfo error: $e');
    }
    return routeNotifier.value;
  }

  Future<AudioRouteInfo> setOutputMode(AudioOutputMode mode) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _prefModeKey,
      mode == AudioOutputMode.speaker ? 'speaker' : 'auto',
    );

    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'setOutputMode',
        {'mode': mode == AudioOutputMode.speaker ? 'speaker' : 'auto'},
      );
      if (res != null) {
        final info = AudioRouteInfo.fromMap(res);
        routeNotifier.value = info;
        return info;
      }
    } catch (e) {
      debugPrint('setOutputMode error: $e');
    }

    routeNotifier.value = AudioRouteInfo(
      currentDevice: mode == AudioOutputMode.speaker
          ? 'Phone Speaker'
          : routeNotifier.value.currentDevice,
      isBluetoothConnected: routeNotifier.value.isBluetoothConnected,
      isHeadphonesConnected: routeNotifier.value.isHeadphonesConnected,
      mode: mode,
    );
    return routeNotifier.value;
  }

  Future<bool> openSystemRoutePicker() async {
    try {
      final res = await _channel.invokeMethod<bool>('openSystemRoutePicker');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    _devicesSub?.cancel();
  }
}

