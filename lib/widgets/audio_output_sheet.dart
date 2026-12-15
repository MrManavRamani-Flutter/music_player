import 'dart:io';
import 'package:material_ui/material_ui.dart';

import '../core/audio_route_service.dart';
import '../core/permission_service.dart';

Future<void> showAudioOutputSheet(BuildContext context) async {
  await PermissionService.instance.ensureBluetoothPermission();
  await AudioRouteService.instance.refreshRouteInfo();
  await AudioRouteService.instance.refreshVolume();
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF140C1F),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) {
      return ValueListenableBuilder<AudioRouteInfo>(
        valueListenable: AudioRouteService.instance.routeNotifier,
        builder: (context, info, _) {
          final isAutoAll =
              info.mode == AudioOutputMode.auto && info.selectedDeviceId == null;
          final isSpeakerForced = info.mode == AudioOutputMode.speaker;

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Icon(
                        info.isBluetoothConnected
                            ? Icons.bluetooth_audio_rounded
                            : info.isHeadphonesConnected
                            ? Icons.headphones_rounded
                            : Icons.volume_up_rounded,
                        color: Colors.purpleAccent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Audio Output Options',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              'Playing on: ${info.currentDevice}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Colors.amberAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh Devices',
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: Colors.white70,
                        ),
                        onPressed: () =>
                            AudioRouteService.instance.refreshRouteInfo(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'ROUTING MODE',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: Colors.white54,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _OutputOptionTile(
                    icon: Icons.auto_awesome_rounded,
                    title: 'Auto (Smart Route)',
                    subtitle:
                        'Automatically switches to connected AirPods, Buds, or Headphones',
                    selected: isAutoAll,
                    onTap: () => AudioRouteService.instance.setOutputMode(
                      AudioOutputMode.auto,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _OutputOptionTile(
                    icon: Icons.speaker_phone_rounded,
                    title: 'Phone Speaker Only',
                    subtitle:
                        'Force playback on phone speaker even if Bluetooth is connected',
                    selected: isSpeakerForced,
                    onTap: () => AudioRouteService.instance.setOutputMode(
                      AudioOutputMode.speaker,
                      deviceId: 'built_in_speaker',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'MUSIC VOLUME',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: Colors.white54,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ValueListenableBuilder<double>(
                    valueListenable: AudioRouteService.instance.volumeNotifier,
                    builder: (_, vol, _) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.1),
                          ),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              icon: Icon(
                                vol <= 0.01
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_down_rounded,
                                color: Colors.white70,
                              ),
                              onPressed: () => AudioRouteService.instance
                                  .setSystemVolume(vol <= 0.01 ? 0.5 : 0.0),
                            ),
                            Expanded(
                              child: Slider.adaptive(
                                value: vol,
                                min: 0.0,
                                max: 1.0,
                                onChanged: (v) => AudioRouteService.instance
                                    .setSystemVolume(v),
                              ),
                            ),
                            Text(
                              '${(vol * 100).round()}%',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.amberAccent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'CONNECTED DEVICES (TAP TO PLAY ON SPECIFIC DEVICE)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: Colors.white54,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...info.devices.map((device) {
                    final isSelected =
                        (device.type == 'speaker' && isSpeakerForced) ||
                        (!isSpeakerForced &&
                            (info.selectedDeviceId == device.id ||
                                (info.selectedDeviceId == null &&
                                    device.isActive)));
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _OutputOptionTile(
                        icon: _iconForDeviceType(device.type),
                        title: device.name,
                        subtitle: device.isActive
                            ? 'Currently active output'
                            : 'Tap to switch playback to this device',
                        selected: isSelected,
                        onTap: () async {
                          await AudioRouteService.instance.selectSpecificDevice(
                            device,
                          );
                        },
                      ),
                    );
                  }),
                  if (Platform.isIOS) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.of(ctx).pop();
                          await AudioRouteService.instance
                              .openSystemRoutePicker();
                        },
                        icon: const Icon(Icons.airplay_rounded),
                        label: const Text(
                          'Switch Bluetooth / AirPlay Device (iOS Picker)',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

IconData _iconForDeviceType(String type) {
  switch (type) {
    case 'bluetooth':
      return Icons.bluetooth_audio_rounded;
    case 'headphones':
      return Icons.headphones_rounded;
    case 'airplay':
      return Icons.airplay_rounded;
    case 'speaker':
    default:
      return Icons.speaker_rounded;
  }
}

class _OutputOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _OutputOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: selected
              ? Colors.deepPurpleAccent.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? Colors.purpleAccent.withValues(alpha: 0.8)
                : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: selected ? Colors.purpleAccent : Colors.white70,
              size: 24,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Colors.white60,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? Colors.amberAccent : Colors.white38,
            ),
          ],
        ),
      ),
    );
  }
}
