import 'dart:io';
import 'package:material_ui/material_ui.dart';

import '../core/audio_route_service.dart';
import '../core/permission_service.dart';

Future<void> showAudioOutputSheet(BuildContext context) async {
  await PermissionService.instance.ensureBluetoothPermission();
  await AudioRouteService.instance.refreshRouteInfo();
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF140C1F),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) {
      return ValueListenableBuilder<AudioRouteInfo>(
        valueListenable: AudioRouteService.instance.routeNotifier,
        builder: (context, info, _) {
          final isAuto = info.mode == AudioOutputMode.auto;

          return SafeArea(
            child: Padding(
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
                              'Audio Output',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              'Active: ${info.currentDevice}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Colors.amberAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _OutputOptionTile(
                    icon: Icons.bluetooth_audio_rounded,
                    title: 'Bluetooth / AirPods / Buds',
                    subtitle:
                        'Automatically plays through connected earbuds, AirPods, or headphones',
                    selected: isAuto,
                    onTap: () async {
                      await AudioRouteService.instance.setOutputMode(
                        AudioOutputMode.auto,
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  _OutputOptionTile(
                    icon: Icons.speaker_phone_rounded,
                    title: 'Phone Speaker',
                    subtitle:
                        'Force audio output through the phone\'s built-in speaker',
                    selected: !isAuto,
                    onTap: () async {
                      await AudioRouteService.instance.setOutputMode(
                        AudioOutputMode.speaker,
                      );
                    },
                  ),
                  if (Platform.isIOS) ...[
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.of(ctx).pop();
                          await AudioRouteService.instance
                              .openSystemRoutePicker();
                        },
                        icon: const Icon(Icons.airplay_rounded),
                        label: const Text('Choose iOS Bluetooth / AirPlay Device'),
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
        padding: const EdgeInsets.all(14),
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
              size: 26,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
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

