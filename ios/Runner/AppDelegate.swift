import AVFoundation
import AVKit
import CallKit
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, CXCallObserverDelegate {
  private var audioRouteChannel: FlutterMethodChannel?
  private var currentMode: String = "auto"
  private var selectedDeviceId: String?
  private let callObserver = CXCallObserver()
  private var wasCallActive = false
  private var volumeObserver: NSKeyValueObservation?
  private lazy var hiddenVolumeView: MPVolumeView = {
    let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
    view.isHidden = true
    return view
  }()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    configureAudioSession(mode: currentMode, deviceId: selectedDeviceId)
    callObserver.setDelegate(self, queue: DispatchQueue.main)

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleAudioRouteChange),
      name: AVAudioSession.routeChangeNotification,
      object: nil
    )

    volumeObserver = AVAudioSession.sharedInstance().observe(
      \.outputVolume,
      options: [.new]
    ) { [weak self] session, _ in
      DispatchQueue.main.async {
        self?.audioRouteChannel?.invokeMethod("onVolumeChanged", arguments: Double(session.outputVolume))
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()
    let channel = FlutterMethodChannel(
      name: "com.example.music_player/audio_route",
      binaryMessenger: messenger
    )
    self.audioRouteChannel = channel

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "getAudioRouteInfo":
        result(self.buildRouteInfo())
      case "setOutputMode":
        let args = call.arguments as? [String: Any]
        let mode = (args?["mode"] as? String) ?? "auto"
        let deviceId = args?["deviceId"] as? String
        self.currentMode = mode
        self.selectedDeviceId = deviceId
        self.configureAudioSession(mode: mode, deviceId: deviceId)
        result(self.buildRouteInfo())
      case "openSystemRoutePicker":
        DispatchQueue.main.async {
          let opened = self.triggerSystemRoutePicker()
          result(opened)
        }
      case "getVolume":
        result(Double(AVAudioSession.sharedInstance().outputVolume))
      case "setVolume":
        let args = call.arguments as? [String: Any]
        let vol = (args?["volume"] as? Double) ?? 0.5
        DispatchQueue.main.async {
          self.setSystemVolume(Float(vol))
          result(Double(AVAudioSession.sharedInstance().outputVolume))
        }
      case "applyEqualizer", "applySoftEq":
        result(true)
      case "getEqualizerInfo":
        result([
          "supported": false,
          "minDb": -12.0,
          "maxDb": 12.0,
          "centerFreqsHz": [60, 230, 910, 3600, 14000],
        ])
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
    let anyActive = callObserver.calls.contains { !$0.hasEnded }
    if anyActive && !wasCallActive {
      wasCallActive = true
      audioRouteChannel?.invokeMethod("onCallStateChanged", arguments: "started")
    } else if !anyActive && wasCallActive {
      wasCallActive = false
      configureAudioSession(mode: currentMode, deviceId: selectedDeviceId)
      audioRouteChannel?.invokeMethod("onCallStateChanged", arguments: "ended")
    }
  }

  private func setSystemVolume(_ volume: Float) {
    let clamped = max(0.0, min(1.0, volume))
    if let slider = hiddenVolumeView.subviews.first(where: { $0 is UISlider }) as? UISlider {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
        slider.value = clamped
      }
    }
  }

  private func configureAudioSession(mode: String, deviceId: String?) {
    let session = AVAudioSession.sharedInstance()
    do {
      if mode == "speaker" {
        try session.setCategory(
          .playAndRecord,
          mode: .default,
          options: [.defaultToSpeaker, .allowBluetoothA2DP, .allowAirPlay]
        )
        try session.setActive(true)
        try session.overrideOutputAudioPort(.speaker)
      } else {
        try session.setCategory(.playback, mode: .default, options: [])
        if let targetId = deviceId,
           let inputs = session.availableInputs,
           let match = inputs.first(where: { $0.uid == targetId || $0.portName == targetId }) {
          try? session.setPreferredInput(match)
        } else {
          try? session.setPreferredInput(nil)
        }
        try session.setActive(true)
      }
    } catch {
      NSLog("AVAudioSession configuration error: \(error)")
    }
  }

  private func portCategoryString(_ portType: AVAudioSession.Port) -> String {
    switch portType {
    case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
      return "bluetooth"
    case .headphones, .headsetMic:
      return "headphones"
    case .airPlay:
      return "airplay"
    case .builtInSpeaker, .builtInReceiver:
      return "speaker"
    default:
      return "other"
    }
  }

  private func buildRouteInfo() -> [String: Any] {
    let session = AVAudioSession.sharedInstance()
    let outputs = session.currentRoute.outputs
    var isBluetooth = false
    var isHeadphones = false
    var activeDeviceName = "iPhone Speaker"
    var activeDeviceId = "built_in_speaker"

    var devices: [[String: Any]] = [
      [
        "id": "built_in_speaker",
        "name": "iPhone Speaker",
        "type": "speaker",
        "isActive": false,
      ]
    ]
    var seenIds = Set<String>(["built_in_speaker"])

    for output in outputs {
      let cat = portCategoryString(output.portType)
      let isBuiltIn = (cat == "speaker")
      let devId = isBuiltIn ? "built_in_speaker" : output.uid

      if cat == "bluetooth" || cat == "airplay" {
        isBluetooth = true
        activeDeviceName = output.portName
        activeDeviceId = devId
      } else if cat == "headphones" {
        isHeadphones = true
        if !isBluetooth {
          activeDeviceName = output.portName
          activeDeviceId = devId
        }
      } else if isBuiltIn && !isBluetooth && !isHeadphones {
        activeDeviceName = "iPhone Speaker"
        activeDeviceId = "built_in_speaker"
      }

      if !seenIds.contains(devId) {
        seenIds.insert(devId)
        devices.append([
          "id": devId,
          "name": output.portName,
          "type": cat,
          "isActive": true,
        ])
      } else if let idx = devices.firstIndex(where: { ($0["id"] as? String) == devId }) {
        devices[idx]["isActive"] = true
      }
    }

    if let inputs = session.availableInputs {
      for input in inputs {
        let cat = portCategoryString(input.portType)
        if cat == "bluetooth" || cat == "headphones" {
          if !seenIds.contains(input.uid) {
            seenIds.insert(input.uid)
            devices.append([
              "id": input.uid,
              "name": input.portName,
              "type": cat,
              "isActive": activeDeviceId == input.uid || activeDeviceName == input.portName,
            ])
          }
        }
      }
    }

    return [
      "currentDevice": activeDeviceName,
      "currentDeviceId": activeDeviceId,
      "selectedDeviceId": selectedDeviceId ?? "",
      "isBluetoothConnected": isBluetooth,
      "isHeadphonesConnected": isHeadphones,
      "mode": currentMode,
      "devices": devices,
    ]
  }

  private func triggerSystemRoutePicker() -> Bool {
    let picker = AVRoutePickerView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    picker.prioritizesVideoDevices = false
    for subview in picker.subviews {
      if let button = subview as? UIButton {
        button.sendActions(for: .touchUpInside)
        return true
      }
    }
    return false
  }

  @objc private func handleAudioRouteChange(_ notification: Notification) {
    if currentMode == "auto" {
      configureAudioSession(mode: "auto", deviceId: selectedDeviceId)
    }
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.audioRouteChannel?.invokeMethod("onRouteChanged", arguments: self.buildRouteInfo())
    }
  }
}
