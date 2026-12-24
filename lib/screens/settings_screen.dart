import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_service.dart';
import '../core/audio_route_service.dart';
import '../providers/library_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/audio_output_sheet.dart';
import '../widgets/equalizer_sheet.dart';
import 'download_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  String _readableSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final library = context.watch<LibraryProvider>();

    return Scaffold(
      backgroundColor: theme.scaffoldBackground,
      appBar: AppBar(
        toolbarHeight: 46,
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Settings & Themes',
          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.8, -0.9),
            radius: 1.4,
            colors: theme.backgroundGradient,
          ),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _sectionHeader(Icons.palette_rounded, 'CONCERT THEME PRESETS', theme),
                const SizedBox(height: 10),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: AppThemePreset.values.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount:
                        MediaQuery.sizeOf(context).width >= 600 ? 4 : 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio:
                        MediaQuery.sizeOf(context).width >= 600 ? 1.85 : 2.1,
                  ),
              itemBuilder: (ctx, i) {
                final p = AppThemePreset.values[i];
                final selected = theme.preset == p;
                return InkWell(
                  onTap: () => theme.setPreset(p),
                  borderRadius: BorderRadius.circular(16),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          p.primary.withValues(alpha: selected ? 0.85 : 0.35),
                          p.secondary.withValues(alpha: selected ? 0.85 : 0.35),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.14),
                        width: selected ? 1.8 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                p.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            if (selected)
                              const Icon(
                                Icons.check_circle_rounded,
                                size: 17,
                                color: Colors.white,
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          p.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.82),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            _glassCard(
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: Icon(
                      Icons.dark_mode_rounded,
                      color: theme.preset.primary,
                    ),
                    title: const Text('AMOLED Pure Black Mode'),
                    subtitle: const Text(
                      'True black background for OLED displays & battery saving',
                      style: TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                    value: theme.amoledBlack,
                    onChanged: theme.setAmoledBlack,
                  ),
                  const Divider(color: Colors.white12, height: 1),
                  SwitchListTile(
                    secondary: Icon(
                      Icons.auto_awesome_rounded,
                      color: theme.preset.secondary,
                    ),
                    title: const Text('Dynamic Album-Art Colors'),
                    subtitle: const Text(
                      'Adapts Player & Mini-Player glow from current album cover',
                      style: TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                    value: theme.dynamicAlbumColors,
                    onChanged: theme.setDynamicAlbumColors,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 22),
            _sectionHeader(
              Icons.downloading_rounded,
              'AUTO-DOWNLOAD & OFFLINE SYNC',
              theme,
            ),
            const SizedBox(height: 10),
            _glassCard(
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: Icon(
                      Icons.offline_bolt_rounded,
                      color: theme.preset.primary,
                    ),
                    title: const Text('Auto-Sync Top Trending'),
                    subtitle: Text(
                      library.autoSyncTrendingEnabled
                          ? 'Active — turn OFF to stop, turn ON to resume'
                          : 'Stopped — turn ON anytime to resume remaining tracks',
                      style: const TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                    value: library.autoSyncTrendingEnabled,
                    onChanged: library.setAutoSyncTrendingEnabled,
                  ),
                  const Divider(color: Colors.white12, height: 1),
                  SwitchListTile(
                    secondary: Icon(
                      Icons.repeat_on_rounded,
                      color: theme.preset.secondary,
                    ),
                    title: const Text('Auto-Download on 3+ Plays'),
                    subtitle: const Text(
                      'Automatically save songs you listen to 3 times',
                      style: TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                    value: library.autoDownloadOnThreePlays,
                    onChanged: library.setAutoDownloadOnThreePlays,
                  ),
                  const Divider(color: Colors.white12, height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.folder_copy_rounded,
                      color: Colors.greenAccent,
                    ),
                    title: const Text('Manage Offline Vault'),
                    subtitle: Text(
                      '${library.downloadedSongs.length} downloaded • ${library.activeDownloads.length} downloading',
                      style: const TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const DownloadScreen()),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 22),
            _sectionHeader(
              Icons.graphic_eq_rounded,
              'AUDIO & PLAYBACK',
              theme,
            ),
            const SizedBox(height: 10),
            _glassCard(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Streaming & Download Quality',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: AudioQualityPref.values.map((q) {
                            final isSel = theme.audioQuality == q;
                            return ChoiceChip(
                              label: Text(q.label),
                              selected: isSel,
                              selectedColor: theme.preset.secondary.withValues(
                                alpha: 0.45,
                              ),
                              onSelected: (_) => theme.setAudioQuality(q),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                  const Divider(color: Colors.white12, height: 1),
                  SwitchListTile(
                    secondary: Icon(
                      Icons.hearing_rounded,
                      color: theme.earCareEnabled
                          ? Colors.greenAccent
                          : Colors.white54,
                    ),
                    title: const Text('Ear Care & Soft Sound Mode'),
                    subtitle: const Text(
                      'Softens harsh peaks & protects ears on AirPods / Earbuds',
                      style: TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                    value: theme.earCareEnabled,
                    onChanged: theme.setEarCareEnabled,
                  ),
                  const Divider(color: Colors.white12, height: 1),
                  SwitchListTile(
                    secondary: Icon(
                      Icons.waves_rounded,
                      color: theme.preset.primary,
                    ),
                    title: const Text('Smooth Soft Fade-In'),
                    subtitle: const Text(
                      'Gently ramps volume up instead of sudden loud starts',
                      style: TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                    value: theme.smoothFadeIn,
                    onChanged: theme.setSmoothFadeIn,
                  ),
                  if (theme.earCareEnabled) ...[
                    const Divider(color: Colors.white12, height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Safe Max Earbud Volume Cap',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                '${(theme.earSafeMaxVolume * 100).round()}%',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.greenAccent,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: theme.earSafeMaxVolume,
                            min: 0.45,
                            max: 1.0,
                            divisions: 11,
                            activeColor: Colors.greenAccent,
                            onChanged: theme.setEarSafeMaxVolume,
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Divider(color: Colors.white12, height: 1),
                  ListTile(
                    leading: Icon(
                      Icons.equalizer_rounded,
                      color: theme.eqEnabled
                          ? theme.preset.primary
                          : Colors.white70,
                    ),
                    title: const Text('5-Band Equalizer & Bass Boost'),
                    subtitle: Text(
                      theme.eqEnabled
                          ? '${theme.eqPresetName} • Bass ${(theme.bassBoostStrength * 100).round()}%'
                          : 'Flat (Tap to customize frequency bands & bass)',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white60,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => showEqualizerSheet(context),
                  ),
                  const Divider(color: Colors.white12, height: 1),
                  ValueListenableBuilder<AudioRouteInfo>(
                    valueListenable: AudioRouteService.instance.routeNotifier,
                    builder: (_, route, _) => ListTile(
                      leading: Icon(
                        route.isBluetoothConnected
                            ? Icons.bluetooth_audio_rounded
                            : Icons.volume_up_rounded,
                        color: Colors.lightBlueAccent,
                      ),
                      title: const Text('Audio Output & Volume'),
                      subtitle: Text(
                        'Active: ${route.currentDevice}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white60,
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showAudioOutputSheet(context),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 22),
            _sectionHeader(Icons.storage_rounded, 'STORAGE & CACHE', theme),
            const SizedBox(height: 10),
            _glassCard(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(
                      Icons.sd_storage_rounded,
                      color: Colors.amberAccent,
                    ),
                    title: const Text('Offline Storage Used'),
                    subtitle: Text(
                      library.totalOfflineBytes > 0
                          ? '${library.downloadedSongs.length} tracks • ${_readableSize(library.totalOfflineBytes)} (permanent)'
                          : '${library.downloadedSongs.length} tracks (permanent)',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white60,
                      ),
                    ),
                  ),
                  const Divider(color: Colors.white12, height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.cleaning_services_rounded,
                      color: Colors.orangeAccent,
                    ),
                    title: const Text('Clear API Memory Cache'),
                    subtitle: const Text(
                      'Forces fresh results on next search without deleting offline songs',
                      style: TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                    onTap: () {
                      ApiService.instance.clearCache();
                      showAppSnackBar(
                        context,
                        'API memory cache cleared',
                        icon: Icons.cleaning_services_rounded,
                      );
                    },
                  ),
                ],
              ),
            ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(IconData icon, String title, ThemeProvider theme) {
    return Row(
      children: [
        Icon(icon, size: 17, color: theme.preset.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.9,
            color: Colors.white60,
          ),
        ),
      ],
    );
  }

  Widget _glassCard({required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.055),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: child,
    );
  }
}

