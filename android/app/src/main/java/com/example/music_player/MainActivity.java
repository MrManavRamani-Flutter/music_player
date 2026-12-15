package com.example.music_player;

import android.content.Context;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.os.Build;
import androidx.annotation.NonNull;
import com.ryanheise.audioservice.AudioServiceActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.util.HashMap;
import java.util.Map;

public class MainActivity extends AudioServiceActivity {
    private static final String CHANNEL = "com.example.music_player/audio_route";
    private String currentMode = "auto";

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);

        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL)
            .setMethodCallHandler((call, result) -> {
                AudioManager audioManager = (AudioManager) getSystemService(Context.AUDIO_SERVICE);
                switch (call.method) {
                    case "getAudioRouteInfo":
                        result.success(getRouteInfo(audioManager));
                        break;
                    case "setOutputMode":
                        String mode = call.argument("mode");
                        if ("speaker".equals(mode)) {
                            currentMode = "speaker";
                            if (audioManager != null) {
                                audioManager.setMode(AudioManager.MODE_IN_COMMUNICATION);
                                audioManager.stopBluetoothSco();
                                audioManager.setBluetoothScoOn(false);
                                audioManager.setSpeakerphoneOn(true);
                            }
                        } else {
                            currentMode = "auto";
                            if (audioManager != null) {
                                audioManager.setSpeakerphoneOn(false);
                                audioManager.setMode(AudioManager.MODE_NORMAL);
                            }
                        }
                        result.success(getRouteInfo(audioManager));
                        break;
                    case "openSystemRoutePicker":
                        result.success(false);
                        break;
                    default:
                        result.notImplemented();
                }
            });
    }

    private Map<String, Object> getRouteInfo(AudioManager audioManager) {
        Map<String, Object> info = new HashMap<>();
        boolean btConnected = false;
        boolean wiredConnected = false;
        String deviceName = "Phone Speaker";

        if (audioManager != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            AudioDeviceInfo[] devices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS);
            for (AudioDeviceInfo d : devices) {
                int type = d.getType();
                if (type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                    type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    type == AudioDeviceInfo.TYPE_BLE_SPEAKER) {
                    btConnected = true;
                    CharSequence product = d.getProductName();
                    if (product != null && product.length() > 0) {
                        deviceName = product.toString();
                    } else {
                        deviceName = "Bluetooth Audio";
                    }
                } else if (type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                           type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                           type == AudioDeviceInfo.TYPE_USB_HEADSET) {
                    wiredConnected = true;
                    if (!btConnected) {
                        deviceName = "Wired Headphones";
                    }
                }
            }
        }

        if ("speaker".equals(currentMode)) {
            deviceName = "Phone Speaker (Forced)";
        }

        info.put("currentDevice", deviceName);
        info.put("isBluetoothConnected", btConnected);
        info.put("isHeadphonesConnected", wiredConnected);
        info.put("mode", currentMode);
        return info;
    }
}
