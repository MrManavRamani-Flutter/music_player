import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PermissionService {
  PermissionService._();

  static final PermissionService instance = PermissionService._();
  static const String _askedStartupKey = 'asked_startup_permissions_v1';

  /// Requests non-intrusive permissions (notifications for media controls)
  /// strictly AFTER the app has opened HomeScreen, and only once.
  Future<void> requestPostStartupPermissions() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final alreadyAsked = sp.getBool(_askedStartupKey) ?? false;
      if (alreadyAsked) return;

      await sp.setBool(_askedStartupKey, true);

      final notifStatus = await Permission.notification.status;
      if (notifStatus.isDenied) {
        await Permission.notification.request();
      }
    } catch (e) {
      debugPrint('Post-startup permission check skipped: $e');
    }
  }

  /// Just-in-time permission when the user opens Bluetooth / Audio Output controls.
  Future<bool> ensureBluetoothPermission() async {
    try {
      if (Platform.isAndroid) {
        final status = await Permission.bluetoothConnect.status;
        if (status.isGranted) return true;
        final res = await Permission.bluetoothConnect.request();
        return res.isGranted;
      }
      // iOS handles Bluetooth/AirPods routing via AVAudioSession without extra prompt.
      return true;
    } catch (e) {
      debugPrint('Bluetooth permission check error: $e');
      return true;
    }
  }

  /// Just-in-time permission when the user triggers a song download.
  /// App-scoped MusicDownloads works on iOS & Android 10+ without storage prompt.
  Future<bool> ensureDownloadPermission() async {
    try {
      if (Platform.isAndroid) {
        // On Android 13+, Permission.storage is obsolete for app-scoped storage;
        // only request if not permanently denied on legacy Android devices.
        final status = await Permission.storage.status;
        if (status.isGranted || status.isPermanentlyDenied) return true;
        await Permission.storage.request();
      }
      return true;
    } catch (e) {
      debugPrint('Download permission check error: $e');
      return true;
    }
  }
}

