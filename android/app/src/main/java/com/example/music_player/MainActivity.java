package com.example.music_player;

import android.content.Context;
import android.database.ContentObserver;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.media.audiofx.Equalizer;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import androidx.annotation.NonNull;
import com.ryanheise.audioservice.AudioServiceActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

public class MainActivity extends AudioServiceActivity {
    private static final String CHANNEL = "com.example.music_player/audio_route";
    private String currentMode = "auto";
    private String selectedDeviceId = "";
    private boolean speakerOverrideApplied = false;
    private Equalizer softEqualizer;
    private int lastAudioSessionId = -1;
    private MethodChannel routeChannel;
    private ContentObserver volumeObserver;
    private double lastObservedVolume = -1.0;

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);

        routeChannel = new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL);
        registerVolumeObserver();
        routeChannel.setMethodCallHandler((call, result) -> {
                AudioManager audioManager = (AudioManager) getSystemService(Context.AUDIO_SERVICE);
                switch (call.method) {
                    case "getAudioRouteInfo":
                        result.success(getRouteInfo(audioManager));
                        break;
                    case "setOutputMode":
                        String mode = call.argument("mode");
                        String deviceId = call.argument("deviceId");
                        currentMode = mode != null ? mode : "auto";
                        selectedDeviceId = deviceId != null ? deviceId : "";
                        applyAndroidRoute(audioManager, currentMode, selectedDeviceId);
                        result.success(getRouteInfo(audioManager));
                        break;
                    case "openSystemRoutePicker":
                        result.success(false);
                        break;
                    case "getVolume":
                        result.success(getMediaVolume(audioManager));
                        break;
                    case "setVolume":
                        Double vol = call.argument("volume");
                        setMediaVolume(audioManager, vol != null ? vol : 0.5);
                        result.success(getMediaVolume(audioManager));
                        break;
                    case "applySoftEq":
                        Integer sid = call.argument("sessionId");
                        Boolean enabled = call.argument("enabled");
                        applyAndroidSoftEqualizer(
                            sid != null ? sid : -1,
                            enabled != null ? enabled : true
                        );
                        result.success(true);
                        break;
                    default:
                        result.notImplemented();
                }
            });
    }

    private void registerVolumeObserver() {
        if (volumeObserver != null) return;
        volumeObserver = new ContentObserver(new Handler(Looper.getMainLooper())) {
            @Override
            public void onChange(boolean selfChange) {
                super.onChange(selfChange);
                AudioManager am = (AudioManager) getSystemService(Context.AUDIO_SERVICE);
                double vol = getMediaVolume(am);
                if (Math.abs(vol - lastObservedVolume) > 0.01 && routeChannel != null) {
                    lastObservedVolume = vol;
                    routeChannel.invokeMethod("onVolumeChanged", vol);
                }
            }
        };
        getApplicationContext().getContentResolver().registerContentObserver(
            Settings.System.CONTENT_URI,
            true,
            volumeObserver
        );
    }

    @Override
    protected void onDestroy() {
        if (volumeObserver != null) {
            getApplicationContext().getContentResolver().unregisterContentObserver(volumeObserver);
            volumeObserver = null;
        }
        if (softEqualizer != null) {
            try {
                softEqualizer.release();
            } catch (Exception ignored) {}
            softEqualizer = null;
        }
        super.onDestroy();
    }

    private void applyAndroidSoftEqualizer(int sessionId, boolean enabled) {
        if (sessionId <= 0) return;
        try {
            if (softEqualizer == null || lastAudioSessionId != sessionId) {
                if (softEqualizer != null) {
                    softEqualizer.release();
                }
                softEqualizer = new Equalizer(0, sessionId);
                lastAudioSessionId = sessionId;
            }
            short numBands = softEqualizer.getNumberOfBands();
            short[] range = softEqualizer.getBandLevelRange();
            short minLevel = range[0];
            for (short band = 0; band < numBands; band++) {
                int centerFreqHz = softEqualizer.getCenterFreq(band) / 1000;
                if (enabled && centerFreqHz >= 3500) {
                    // Gently attenuate harsh high-treble ear-fatigue frequencies (~ -4 dB)
                    short softCut = (short) Math.max(minLevel, -400);
                    softEqualizer.setBandLevel(band, softCut);
                } else {
                    softEqualizer.setBandLevel(band, (short) 0);
                }
            }
            softEqualizer.setEnabled(enabled);
        } catch (Exception ignored) {
        }
    }

    private double getMediaVolume(AudioManager am) {
        if (am == null) return 0.5;
        int max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
        if (max <= 0) return 0.5;
        int cur = am.getStreamVolume(AudioManager.STREAM_MUSIC);
        return (double) cur / (double) max;
    }

    private void setMediaVolume(AudioManager am, double volume) {
        if (am == null) return;
        double clamped = Math.max(0.0, Math.min(1.0, volume));
        int max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
        int target = (int) Math.round(clamped * max);
        am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0);
    }

    @SuppressWarnings("deprecation")
    private void applyLegacyRouteFallback(AudioManager audioManager, boolean speaker) {
        if (speaker) {
            audioManager.setMode(AudioManager.MODE_IN_COMMUNICATION);
            audioManager.stopBluetoothSco();
            audioManager.setBluetoothScoOn(false);
            audioManager.setSpeakerphoneOn(true);
        } else {
            audioManager.setSpeakerphoneOn(false);
            audioManager.setMode(AudioManager.MODE_NORMAL);
        }
    }

    private void applyAndroidRoute(AudioManager audioManager, String mode, String deviceId) {
        if (audioManager == null) return;

        if ("speaker".equals(mode)) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                for (AudioDeviceInfo d : audioManager.getAvailableCommunicationDevices()) {
                    if (d.getType() == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER) {
                        audioManager.setCommunicationDevice(d);
                        break;
                    }
                }
                audioManager.setMode(AudioManager.MODE_IN_COMMUNICATION);
            } else {
                applyLegacyRouteFallback(audioManager, true);
            }
            speakerOverrideApplied = true;
            return;
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            if (deviceId != null && !deviceId.isEmpty()) {
                for (AudioDeviceInfo d : audioManager.getAvailableCommunicationDevices()) {
                    if (String.valueOf(d.getId()).equals(deviceId)) {
                        audioManager.setCommunicationDevice(d);
                        speakerOverrideApplied = true;
                        return;
                    }
                }
            }
            if (speakerOverrideApplied) {
                audioManager.clearCommunicationDevice();
                audioManager.setMode(AudioManager.MODE_NORMAL);
                speakerOverrideApplied = false;
            }
        } else if (speakerOverrideApplied) {
            applyLegacyRouteFallback(audioManager, false);
            speakerOverrideApplied = false;
        }
    }

    private Map<String, Object> getRouteInfo(AudioManager audioManager) {
        Map<String, Object> info = new HashMap<>();
        List<Map<String, Object>> devicesList = new ArrayList<>();
        boolean btConnected = false;
        boolean wiredConnected = false;
        String deviceName = "Phone Speaker";
        String activeId = "built_in_speaker";

        Map<String, Object> speakerItem = new HashMap<>();
        speakerItem.put("id", "built_in_speaker");
        speakerItem.put("name", "Phone Speaker");
        speakerItem.put("type", "speaker");
        speakerItem.put("isActive", true);
        devicesList.add(speakerItem);

        if (audioManager != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            AudioDeviceInfo[] devices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS);
            for (AudioDeviceInfo d : devices) {
                int type = d.getType();
                String idStr = String.valueOf(d.getId());
                if (type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                    type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    type == AudioDeviceInfo.TYPE_BLE_SPEAKER) {
                    btConnected = true;
                    CharSequence product = d.getProductName();
                    String btName = (product != null && product.length() > 0)
                        ? product.toString()
                        : "Bluetooth Audio";
                    deviceName = btName;
                    activeId = idStr;

                    Map<String, Object> item = new HashMap<>();
                    item.put("id", idStr);
                    item.put("name", btName);
                    item.put("type", "bluetooth");
                    item.put("isActive", !"speaker".equals(currentMode));
                    devicesList.add(item);
                    speakerItem.put("isActive", "speaker".equals(currentMode));
                } else if (type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                           type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                           type == AudioDeviceInfo.TYPE_USB_HEADSET) {
                    wiredConnected = true;
                    if (!btConnected) {
                        deviceName = "Wired Headphones";
                        activeId = idStr;
                    }
                    Map<String, Object> item = new HashMap<>();
                    item.put("id", idStr);
                    item.put("name", "Wired Headphones");
                    item.put("type", "headphones");
                    item.put("isActive", !"speaker".equals(currentMode) && !btConnected);
                    devicesList.add(item);
                    speakerItem.put("isActive", "speaker".equals(currentMode));
                }
            }
        }

        if ("speaker".equals(currentMode)) {
            deviceName = "Phone Speaker (Forced)";
            activeId = "built_in_speaker";
        }

        info.put("currentDevice", deviceName);
        info.put("currentDeviceId", activeId);
        info.put("selectedDeviceId", selectedDeviceId);
        info.put("isBluetoothConnected", btConnected);
        info.put("isHeadphonesConnected", wiredConnected);
        info.put("mode", currentMode);
        info.put("devices", devicesList);
        return info;
    }
}
