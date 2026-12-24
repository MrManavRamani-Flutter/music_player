import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
import 'app_snackbar.dart';
import 'equalizer_sheet.dart';

Future<void> showSleepAndSpeedSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF140C1F),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => const _SleepAndSpeedSheetBody(),
  );
}

class _SleepAndSpeedSheetBody extends StatelessWidget {
  const _SleepAndSpeedSheetBody();

  String _formatCountdown(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final theme = context.watch<ThemeProvider>();
    final rem = player.sleepRemaining;

    const speeds = [0.75, 0.9, 1.0, 1.15, 1.25, 1.5];
    const timerMins = [10, 20, 30, 45, 60];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: SingleChildScrollView(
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
                Icon(Icons.bedtime_rounded, color: theme.preset.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Sleep Timer & Playback Speed',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (player.hasSleepTimer)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: theme.preset.primary.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      player.stopAfterCurrentTrack
                          ? 'After Track'
                          : (rem != null ? _formatCountdown(rem) : 'Active'),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: theme.preset.primary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Sleep Timer (Smooth 3s Fade-Out)',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Off'),
                  selected: !player.hasSleepTimer,
                  selectedColor: theme.preset.secondary.withValues(alpha: 0.45),
                  onSelected: (_) {
                    player.cancelSleepTimer();
                    showAppSnackBar(
                      context,
                      'Sleep Timer turned off',
                      icon: Icons.bedtime_off_rounded,
                    );
                  },
                ),
                ...timerMins.map((m) {
                  return ActionChip(
                    label: Text('${m}m'),
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    onPressed: () {
                      player.setSleepTimer(Duration(minutes: m));
                      Navigator.of(context).pop();
                      showAppSnackBar(
                        context,
                        'Sleep Timer set for $m minutes',
                        icon: Icons.bedtime_rounded,
                      );
                    },
                  );
                }),
                ChoiceChip(
                  label: const Text('End of Track'),
                  selected: player.stopAfterCurrentTrack,
                  selectedColor: theme.preset.primary.withValues(alpha: 0.45),
                  onSelected: (_) {
                    player.setSleepTimer(null, afterCurrent: true);
                    Navigator.of(context).pop();
                    showAppSnackBar(
                      context,
                      'Will pause after current song finishes',
                      icon: Icons.music_off_rounded,
                    );
                  },
                ),
              ],
            ),
            const Divider(color: Colors.white12, height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Playback Speed',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white70,
                  ),
                ),
                Text(
                  '${player.playbackSpeed.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}x',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: theme.preset.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: speeds.map((spd) {
                final sel = (player.playbackSpeed - spd).abs() < 0.01;
                final label =
                    '${spd.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}x';
                return ChoiceChip(
                  label: Text(label),
                  selected: sel,
                  selectedColor: theme.preset.primary.withValues(alpha: 0.45),
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  onSelected: (_) => player.setPlaybackSpeed(spd),
                );
              }).toList(),
            ),
            const Divider(color: Colors.white12, height: 22),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.equalizer_rounded,
                color: theme.eqEnabled ? theme.preset.primary : Colors.white70,
              ),
              title: const Text(
                '5-Band Studio Equalizer & Bass',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              subtitle: Text(
                theme.eqEnabled
                    ? '${theme.eqPresetName} • Bass ${(theme.bassBoostStrength * 100).round()}%'
                    : 'Flat (Tap to customize bands & bass)',
                style: const TextStyle(fontSize: 11.5, color: Colors.white60),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                Navigator.of(context).pop();
                showEqualizerSheet(context);
              },
            ),
          ],
        ),
      ),
    );
  }
}

