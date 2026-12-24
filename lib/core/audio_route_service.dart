import 'dart:async';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AudioOutputMode { auto, speaker }

class AudioOutputDevice {
  final String id;
  final String name;
  final String type; // 'speaker' | 'bluetooth' | 'headphones' | 'airplay' | 'other'
  final bool isActive;

  const AudioOutputDevice({
    required this.id,
    required this.name,
    required this.type,
    required this.isActive,
  });

  factory AudioOutputDevice.fromMap(Map<dynamic, dynamic> map) {
    return AudioOutputDevice(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Unknown Device',
      type: map['type']?.toString() ?? 'other',
      isActive: map['isActive'] == true,
    );
  }
}

class AudioRouteInfo {
  final String currentDevice;
  final String currentDeviceId;
  final String? selectedDeviceId;
  final bool isBluetoothConnected;
  final bool isHeadphonesConnected;
  final AudioOutputMode mode;
  final List<AudioOutputDevice> devices;

  const AudioRouteInfo({
    required this.currentDevice,
    required this.currentDeviceId,
    this.selectedDeviceId,
    required this.isBluetoothConnected,
    required this.isHeadphonesConnected,
    required this.mode,
    this.devices = const [],
  });

  factory AudioRouteInfo.initial() => const AudioRouteInfo(
    currentDevice: 'Phone Speaker',
    currentDeviceId: 'built_in_speaker',
    isBluetoothConnected: false,
    isHeadphonesConnected: false,
    mode: AudioOutputMode.auto,
    devices: [
      AudioOutputDevice(
        id: 'built_in_speaker',
        name: 'Phone Speaker',
        type: 'speaker',
        isActive: true,
      ),
    ],
  );

  factory AudioRouteInfo.fromMap(Map<dynamic, dynamic> map) {
    final modeStr = map['mode']?.toString() ?? 'auto';
    final rawDevices = map['devices'] as List<dynamic>? ?? const [];
    final devices = rawDevices
        .whereType<Map<dynamic, dynamic>>()
        .map(AudioOutputDevice.fromMap)
        .toList();
    final selId = map['selectedDeviceId']?.toString();

    return AudioRouteInfo(
      currentDevice: map['currentDevice']?.toString() ?? 'Phone Speaker',
      currentDeviceId:
          map['currentDeviceId']?.toString() ?? 'built_in_speaker',
      selectedDeviceId: (selId != null && selId.isNotEmpty) ? selId : null,
      isBluetoothConnected: map['isBluetoothConnected'] == true,
      isHeadphonesConnected: map['isHeadphonesConnected'] == true,
      mode: modeStr == 'speaker' ? AudioOutputMode.speaker : AudioOutputMode.auto,
      devices: devices,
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
  static const String _prefDeviceIdKey = 'audio_output_device_id_v1';

  final ValueNotifier<AudioRouteInfo> routeNotifier = ValueNotifier(
    AudioRouteInfo.initial(),
  );
  final ValueNotifier<double> volumeNotifier = ValueNotifier(0.7);
  final StreamController<String> _callStateController =
      StreamController<String>.broadcast();

  Stream<String> get callStateStream => _callStateController.stream;

  StreamSubscription<void>? _devicesSub;
  bool _initialized = false;
  bool earCareLimiterEnabled = true;
  double earSafeCap = 0.70;

  void updateEarCareSettings({required bool enabled, required double maxCap}) {
    earCareLimiterEnabled = enabled;
    earSafeCap = maxCap.clamp(0.45, 1.0);
    if (enabled &&
        (routeNotifier.value.isBluetoothConnected ||
            routeNotifier.value.isHeadphonesConnected) &&
        volumeNotifier.value > earSafeCap) {
      setSystemVolume(earSafeCap);
    }
  }

  Future<void> applyAndroidSoftEq(int? sessionId, bool enabled) async {
    if (sessionId == null || sessionId <= 0) return;
    try {
      await _channel.invokeMethod<bool>('applySoftEq', {
        'sessionId': sessionId,
        'enabled': enabled,
      });
    } catch (_) {}
  }

  Future<void> applyEqualizer({
    required int? sessionId,
    required bool eqEnabled,
    required List<double> bandGainsDb,
    required double bassBoost,
    required bool earCareEnabled,
  }) async {
    try {
      await _channel.invokeMethod<bool>('applyEqualizer', {
        'sessionId': sessionId ?? -1,
        'eqEnabled': eqEnabled,
        'bandGainsDb': bandGainsDb,
        'bassBoost': bassBoost,
        'earCareEnabled': earCareEnabled,
      });
    } catch (_) {}
  }

  Future<Map<String, dynamic>> getEqualizerInfo() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getEqualizerInfo',
      );
      if (res != null) {
        return Map<String, dynamic>.from(res);
      }
    } catch (_) {}
    return {
      'supported': false,
      'minDb': -12.0,
      'maxDb': 12.0,
      'centerFreqsHz': const [60, 230, 910, 3600, 14000],
    };
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onRouteChanged' && call.arguments is Map) {
        final info = AudioRouteInfo.fromMap(
          call.arguments as Map<dynamic, dynamic>,
        );
        routeNotifier.value = info;
        if (earCareLimiterEnabled &&
            (info.isBluetoothConnected || info.isHeadphonesConnected) &&
            volumeNotifier.value > earSafeCap) {
          unawaited(setSystemVolume(earSafeCap));
        }
      } else if (call.method == 'onCallStateChanged' &&
          call.arguments is String) {
        _callStateController.add(call.arguments as String);
      } else if (call.method == 'onVolumeChanged' && call.arguments is num) {
        final vol = (call.arguments as num).toDouble().clamp(0.0, 1.0);
        volumeNotifier.value = vol;
        if (earCareLimiterEnabled &&
            (routeNotifier.value.isBluetoothConnected ||
                routeNotifier.value.isHeadphonesConnected) &&
            vol > earSafeCap + 0.03) {
          unawaited(setSystemVolume(earSafeCap));
        }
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
    final savedDeviceId = sp.getString(_prefDeviceIdKey);
    final mode = saved == 'speaker'
        ? AudioOutputMode.speaker
        : AudioOutputMode.auto;
    await setOutputMode(mode, deviceId: savedDeviceId);
    await refreshVolume();
  }

  Future<double> refreshVolume() async {
    try {
      final v = await _channel.invokeMethod<double>('getVolume');
      if (v != null) {
        volumeNotifier.value = v.clamp(0.0, 1.0);
        return volumeNotifier.value;
      }
    } catch (e) {
      debugPrint('getVolume error: $e');
    }
    return volumeNotifier.value;
  }

  Future<double> setSystemVolume(double volume) async {
    double clamped = volume.clamp(0.0, 1.0);
    if (earCareLimiterEnabled &&
        (routeNotifier.value.isBluetoothConnected ||
            routeNotifier.value.isHeadphonesConnected) &&
        clamped > earSafeCap) {
      clamped = earSafeCap;
    }
    volumeNotifier.value = clamped;
    try {
      final v = await _channel.invokeMethod<double>('setVolume', {
        'volume': clamped,
      });
      if (v != null) {
        volumeNotifier.value = v.clamp(0.0, 1.0);
      }
    } catch (e) {
      debugPrint('setVolume error: $e');
    }
    return volumeNotifier.value;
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

  Future<AudioRouteInfo> setOutputMode(
    AudioOutputMode mode, {
    String? deviceId,
  }) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _prefModeKey,
      mode == AudioOutputMode.speaker ? 'speaker' : 'auto',
    );
    if (deviceId != null && deviceId.isNotEmpty) {
      await sp.setString(_prefDeviceIdKey, deviceId);
    } else {
      await sp.remove(_prefDeviceIdKey);
    }

    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'setOutputMode',
        {
          'mode': mode == AudioOutputMode.speaker ? 'speaker' : 'auto',
          if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId,
        },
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
      currentDeviceId: mode == AudioOutputMode.speaker
          ? 'built_in_speaker'
          : routeNotifier.value.currentDeviceId,
      selectedDeviceId: deviceId,
      isBluetoothConnected: routeNotifier.value.isBluetoothConnected,
      isHeadphonesConnected: routeNotifier.value.isHeadphonesConnected,
      mode: mode,
      devices: routeNotifier.value.devices,
    );
    return routeNotifier.value;
  }

  Future<AudioRouteInfo> selectSpecificDevice(AudioOutputDevice device) async {
    if (device.type == 'speaker' || device.id == 'built_in_speaker') {
      return setOutputMode(
        AudioOutputMode.speaker,
        deviceId: 'built_in_speaker',
      );
    }
    return setOutputMode(AudioOutputMode.auto, deviceId: device.id);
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
    _callStateController.close();
  }
}
