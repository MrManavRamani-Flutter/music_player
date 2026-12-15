import AVFoundation
import AVKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var audioRouteChannel: FlutterMethodChannel?
  private var currentMode: String = "auto"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    configureAudioSession(mode: currentMode)
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleAudioRouteChange),
      name: AVAudioSession.routeChangeNotification,
      object: nil
    )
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
        self.currentMode = mode
        self.configureAudioSession(mode: mode)
        result(self.buildRouteInfo())
      case "openSystemRoutePicker":
        DispatchQueue.main.async {
          let opened = self.triggerSystemRoutePicker()
          result(opened)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func configureAudioSession(mode: String) {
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
        try session.setCategory(
          .playback,
          mode: .default,
          options: [.allowBluetoothA2DP, .allowAirPlay]
        )
        try session.overrideOutputAudioPort(.none)
        try session.setActive(true)
      }
    } catch {
      NSLog("AVAudioSession configuration error: \(error)")
    }
  }

  private func buildRouteInfo() -> [String: Any] {
    let session = AVAudioSession.sharedInstance()
    let outputs = session.currentRoute.outputs
    var isBluetooth = false
    var isHeadphones = false
    var deviceName = "iPhone Speaker"

    for output in outputs {
      switch output.portType {
      case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
        isBluetooth = true
        deviceName = output.portName
      case .headphones, .headsetMic:
        isHeadphones = true
        if !isBluetooth {
          deviceName = output.portName
        }
      case .airPlay:
        isBluetooth = true
        deviceName = output.portName
      case .builtInSpeaker, .builtInReceiver:
        if !isBluetooth && !isHeadphones {
          deviceName = "iPhone Speaker"
        }
      default:
        break
      }
    }

    return [
      "currentDevice": deviceName,
      "isBluetoothConnected": isBluetooth,
      "isHeadphonesConnected": isHeadphones,
      "mode": currentMode,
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
      configureAudioSession(mode: "auto")
    }
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.audioRouteChannel?.invokeMethod("onRouteChanged", arguments: self.buildRouteInfo())
    }
  }
}
