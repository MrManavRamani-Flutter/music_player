import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemePreset {
  obsidianNeon(
    label: 'Obsidian Neon',
    subtitle: 'Magenta & Violet Stage',
    primary: Color(0xFFFF2E93),
    secondary: Color(0xFF7C4DFF),
    glowTop: Color(0xFF341059),
    glowMid: Color(0xFF130724),
  ),
  cyberOcean(
    label: 'Cyber Ocean',
    subtitle: 'Electric Cyan & Cobalt',
    primary: Color(0xFF00E5FF),
    secondary: Color(0xFF2979FF),
    glowTop: Color(0xFF0A2E5C),
    glowMid: Color(0xFF06152B),
  ),
  solarFlare(
    label: 'Solar Flare',
    subtitle: 'Amber Gold & Crimson',
    primary: Color(0xFFFF6D00),
    secondary: Color(0xFFFFD600),
    glowTop: Color(0xFF4A1809),
    glowMid: Color(0xFF1D0905),
  ),
  emeraldPulse(
    label: 'Emerald Pulse',
    subtitle: 'Neon Mint & Teal',
    primary: Color(0xFF00E676),
    secondary: Color(0xFF00BFA5),
    glowTop: Color(0xFF093B2A),
    glowMid: Color(0xFF041C14),
  );

  final String label;
  final String subtitle;
  final Color primary;
  final Color secondary;
  final Color glowTop;
  final Color glowMid;

  const AppThemePreset({
    required this.label,
    required this.subtitle,
    required this.primary,
    required this.secondary,
    required this.glowTop,
    required this.glowMid,
  });
}

enum AudioQualityPref {
  high320('320', '320 kbps (Studio)'),
  medium160('160', '160 kbps (Balanced)'),
  saver96('96', '96 kbps (Data Saver)');

  final String matchToken;
  final String label;

  const AudioQualityPref(this.matchToken, this.label);
}

class EqPresetConfig {
  final List<double> bandsDb;
  final double bassBoost;

  const EqPresetConfig(this.bandsDb, this.bassBoost);
}

class ThemeProvider extends ChangeNotifier {
  static const String _presetKey = 'app_theme_preset_v1';
  static const String _amoledKey = 'app_amoled_mode_v1';
  static const String _dynamicArtKey = 'app_dynamic_art_colors_v1';
  static const String _qualityKey = 'app_audio_quality_v1';
  static const String _earCareKey = 'app_ear_care_enabled_v1';
  static const String _softFadeKey = 'app_soft_fade_in_v1';
  static const String _earCapKey = 'app_ear_safe_cap_v1';
  static const String _eqEnabledKey = 'app_eq_enabled_v1';
  static const String _eqPresetKey = 'app_eq_preset_v1';
  static const String _eqBandsKey = 'app_eq_bands_v1';
  static const String _bassBoostKey = 'app_bass_boost_v1';

  static const Map<String, EqPresetConfig> eqPresets = {
    'Flat': EqPresetConfig([0.0, 0.0, 0.0, 0.0, 0.0], 0.0),
    'Bass Boost': EqPresetConfig([7.0, 4.5, 0.0, 1.0, 2.0], 0.65),
    'Concert Stage': EqPresetConfig([5.0, 2.0, -1.5, 3.0, 4.5], 0.35),
    'Vocal Clear': EqPresetConfig([-2.0, 0.5, 5.5, 4.0, 1.5], 0.10),
    'Late Night Soft': EqPresetConfig([2.5, 1.0, 0.0, -2.5, -4.5], 0.15),
    'Pop / EDM': EqPresetConfig([5.5, 2.0, 1.5, 4.0, 5.0], 0.50),
  };

  AppThemePreset preset = AppThemePreset.obsidianNeon;
  bool amoledBlack = false;
  bool dynamicAlbumColors = true;
  AudioQualityPref audioQuality = AudioQualityPref.high320;

  // Ear Care & Soft Sound defaults (ON by default for hearing protection)
  bool earCareEnabled = true;
  bool smoothFadeIn = true;
  double earSafeMaxVolume = 0.70;

  // 5-Band Custom Equalizer & Bass Boost state
  bool eqEnabled = false;
  String eqPresetName = 'Flat';
  List<double> eqBandGainsDb = [0.0, 0.0, 0.0, 0.0, 0.0];
  double bassBoostStrength = 0.0;

  // Live UI nav collapse state so child tabs adapt bottom scroll padding cleanly
  bool navCollapsed = false;

  void setNavCollapsed(bool collapsed) {
    if (navCollapsed == collapsed) return;
    navCollapsed = collapsed;
    notifyListeners();
  }

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final sp = await SharedPreferences.getInstance();

    final presetName = sp.getString(_presetKey);
    if (presetName != null) {
      preset = AppThemePreset.values.firstWhere(
        (p) => p.name == presetName,
        orElse: () => AppThemePreset.obsidianNeon,
      );
    }

    amoledBlack = sp.getBool(_amoledKey) ?? false;
    dynamicAlbumColors = sp.getBool(_dynamicArtKey) ?? true;

    final qualName = sp.getString(_qualityKey);
    if (qualName != null) {
      audioQuality = AudioQualityPref.values.firstWhere(
        (q) => q.name == qualName,
        orElse: () => AudioQualityPref.high320,
      );
    }

    earCareEnabled = sp.getBool(_earCareKey) ?? true;
    smoothFadeIn = sp.getBool(_softFadeKey) ?? true;
    earSafeMaxVolume = (sp.getDouble(_earCapKey) ?? 0.70).clamp(0.45, 1.0);

    eqEnabled = sp.getBool(_eqEnabledKey) ?? false;
    eqPresetName = sp.getString(_eqPresetKey) ?? 'Flat';
    bassBoostStrength = (sp.getDouble(_bassBoostKey) ?? 0.0).clamp(0.0, 1.0);
    final bandsRaw = sp.getString(_eqBandsKey);
    if (bandsRaw != null && bandsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(bandsRaw);
        if (decoded is List && decoded.length == 5) {
          eqBandGainsDb = decoded
              .map((v) => ((v as num).toDouble()).clamp(-12.0, 12.0))
              .toList();
        }
      } catch (_) {}
    }

    notifyListeners();
  }

  List<Color> get backgroundGradient => amoledBlack
      ? [preset.glowTop.withValues(alpha: 0.45), Colors.black, Colors.black]
      : [preset.glowTop, preset.glowMid, const Color(0xFF07030E)];

  Color get scaffoldBackground =>
      amoledBlack ? Colors.black : const Color(0xFF090512);

  Future<void> setPreset(AppThemePreset newPreset) async {
    preset = newPreset;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    unawaited(sp.setString(_presetKey, newPreset.name));
  }

  Future<void> setAmoledBlack(bool enabled) async {
    amoledBlack = enabled;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    unawaited(sp.setBool(_amoledKey, enabled));
  }

  Future<void> setDynamicAlbumColors(bool enabled) async {
    dynamicAlbumColors = enabled;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    unawaited(sp.setBool(_dynamicArtKey, enabled));
  }

  Future<void> setAudioQuality(AudioQualityPref pref) async {
    audioQuality = pref;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    unawaited(sp.setString(_qualityKey, pref.name));
  }

  Future<void> setEarCareEnabled(bool enabled) async {
    earCareEnabled = enabled;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    unawaited(sp.setBool(_earCareKey, enabled));
  }

  Future<void> setSmoothFadeIn(bool enabled) async {
    smoothFadeIn = enabled;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    unawaited(sp.setBool(_softFadeKey, enabled));
  }

  Future<void> setEarSafeMaxVolume(double cap) async {
    earSafeMaxVolume = cap.clamp(0.45, 1.0);
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    unawaited(sp.setDouble(_earCapKey, earSafeMaxVolume));
  }

  Future<void> setEqEnabled(bool enabled) async {
    eqEnabled = enabled;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    unawaited(sp.setBool(_eqEnabledKey, enabled));
  }

  Future<void> applyEqPreset(String name) async {
    final cfg = eqPresets[name];
    if (cfg == null) return;
    eqEnabled = name != 'Flat' ? true : eqEnabled;
    eqPresetName = name;
    eqBandGainsDb = List<double>.from(cfg.bandsDb);
    bassBoostStrength = cfg.bassBoost;
    notifyListeners();
    await _persistEq();
  }

  Future<void> setEqBandGain(int index, double gainDb) async {
    if (index < 0 || index >= 5) return;
    eqEnabled = true;
    eqPresetName = 'Custom';
    final updated = List<double>.from(eqBandGainsDb);
    updated[index] = gainDb.clamp(-12.0, 12.0);
    eqBandGainsDb = updated;
    notifyListeners();
    unawaited(_persistEq());
  }

  Future<void> setBassBoostStrength(double strength) async {
    eqEnabled = true;
    if (!eqPresets.containsKey(eqPresetName) || eqPresetName == 'Flat') {
      eqPresetName = 'Custom';
    }
    bassBoostStrength = strength.clamp(0.0, 1.0);
    notifyListeners();
    unawaited(_persistEq());
  }

  Future<void> resetEqualizer() async {
    eqEnabled = false;
    eqPresetName = 'Flat';
    eqBandGainsDb = [0.0, 0.0, 0.0, 0.0, 0.0];
    bassBoostStrength = 0.0;
    notifyListeners();
    await _persistEq();
  }

  Future<void> _persistEq() async {
    final sp = await SharedPreferences.getInstance();
    await Future.wait([
      sp.setBool(_eqEnabledKey, eqEnabled),
      sp.setString(_eqPresetKey, eqPresetName),
      sp.setString(_eqBandsKey, jsonEncode(eqBandGainsDb)),
      sp.setDouble(_bassBoostKey, bassBoostStrength),
    ]);
  }
}
