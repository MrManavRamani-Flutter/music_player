import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/audio_route_service.dart';
import '../providers/theme_provider.dart';
import 'app_snackbar.dart';

Future<void> showEqualizerSheet(BuildContext context) async {
  final info = await AudioRouteService.instance.getEqualizerInfo();
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF140C1F),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _EqualizerSheetBody(nativeInfo: info),
  );
}

class _EqualizerSheetBody extends StatelessWidget {
  final Map<String, dynamic> nativeInfo;

  const _EqualizerSheetBody({required this.nativeInfo});

  static const List<String> _freqLabels = [
    '60 Hz',
    '230 Hz',
    '910 Hz',
    '3.6 kHz',
    '14 kHz',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final supported = nativeInfo['supported'] == true;
    final minDb = (nativeInfo['minDb'] as num?)?.toDouble() ?? -12.0;
    final maxDb = (nativeInfo['maxDb'] as num?)?.toDouble() ?? 12.0;
    final rawFreqs = nativeInfo['centerFreqsHz'] as List?;

    final bandLabels = List.generate(5, (i) {
      if (rawFreqs != null && i < rawFreqs.length && rawFreqs[i] is num) {
        final hz = (rawFreqs[i] as num).toInt();
        return hz >= 1000
            ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz'
            : '$hz Hz';
      }
      return _freqLabels[i];
    });

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Icons.equalizer_rounded, color: theme.preset.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '5-Band Studio Equalizer',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    theme.resetEqualizer();
                    showAppSnackBar(
                      context,
                      'Equalizer reset to Flat',
                      icon: Icons.refresh_rounded,
                    );
                  },
                  child: const Text('Reset'),
                ),
                Switch(
                  value: theme.eqEnabled,
                  activeThumbColor: theme.preset.primary,
                  onChanged: theme.setEqEnabled,
                ),
              ],
            ),
            if (!supported)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.amberAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.amberAccent.withValues(alpha: 0.35),
                  ),
                ),
                child: const Text(
                  'Presets saved globally. Hardware 5-band DSP runs on Android devices; Ear Care soft profile stays active everywhere.',
                  style: TextStyle(fontSize: 11.5, color: Colors.white70),
                ),
              )
            else if (theme.earCareEnabled)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Ear Care protection is ON — upper highs (>=3.5 kHz) are gently capped for comfort.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.greenAccent.withValues(alpha: 0.9),
                  ),
                ),
              ),

            // Studio Presets
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ThemeProvider.eqPresets.keys.map((name) {
                final selected =
                    theme.eqEnabled && theme.eqPresetName == name;
                return ChoiceChip(
                  label: Text(name),
                  selected: selected,
                  selectedColor: theme.preset.primary.withValues(alpha: 0.4),
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  onSelected: (_) => theme.applyEqPreset(name),
                );
              }).toList(),
            ),

            const SizedBox(height: 16),

            // 5-Band Vertical Faders
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: List.generate(5, (i) {
                  final gain = theme.eqBandGainsDb[i].clamp(minDb, maxDb);
                  final sign = gain > 0.05 ? '+' : '';
                  return Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$sign${gain.toStringAsFixed(0)} dB',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: theme.eqEnabled
                                ? Colors.amberAccent
                                : Colors.white54,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 150,
                          child: RotatedBox(
                            quarterTurns: 3,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 4,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 7,
                                ),
                              ),
                              child: Slider(
                                value: gain,
                                min: minDb,
                                max: maxDb,
                                activeColor: theme.eqEnabled
                                    ? theme.preset.primary
                                    : Colors.white38,
                                inactiveColor: Colors.white12,
                                onChanged: (val) => theme.setEqBandGain(i, val),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          bandLabels[i],
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Colors.white70,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ),

            const SizedBox(height: 16),

            // Bass Boost Slider
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.speaker_group_rounded,
                            size: 17,
                            color: Colors.amberAccent,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Deep Bass Boost',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '${(theme.bassBoostStrength * 100).round()}%',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: theme.eqEnabled
                              ? theme.preset.primary
                              : Colors.white54,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: theme.bassBoostStrength,
                    min: 0.0,
                    max: 1.0,
                    activeColor: theme.eqEnabled
                        ? theme.preset.primary
                        : Colors.white38,
                    inactiveColor: Colors.white12,
                    onChanged: theme.setBassBoostStrength,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

