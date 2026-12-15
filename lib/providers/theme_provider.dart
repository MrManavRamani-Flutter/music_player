import 'dart:async';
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

class ThemeProvider extends ChangeNotifier {
  static const String _presetKey = 'app_theme_preset_v1';
  static const String _amoledKey = 'app_amoled_mode_v1';
  static const String _qualityKey = 'app_audio_quality_v1';

  AppThemePreset preset = AppThemePreset.obsidianNeon;
  bool amoledBlack = false;
  AudioQualityPref audioQuality = AudioQualityPref.high320;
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

    final qualName = sp.getString(_qualityKey);
    if (qualName != null) {
      audioQuality = AudioQualityPref.values.firstWhere(
        (q) => q.name == qualName,
        orElse: () => AudioQualityPref.high320,
      );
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

  Future<void> setAudioQuality(AudioQualityPref pref) async {
    audioQuality = pref;
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    unawaited(sp.setString(_qualityKey, pref.name));
  }
}

