import AVFoundation
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  // Wave-3 original music/SFX (puzzlequest/audio): first-party channel
  // instead of a third-party audio plugin. Music loops via AVAudioPlayer;
  // one-shot effects keep a player per asset so rapid repeats overlap
  // naturally. The .ambient session category respects the silent switch
  // and mixes with other apps' audio, as expected for a casual game.
  private var musicPlayer: AVAudioPlayer?
  private var musicAsset: String?
  private var sfxPlayers: [String: AVAudioPlayer] = [:]

  private func bundledAssetURL(_ asset: String) -> URL? {
    // Only our bundled sounds; never an arbitrary path from Dart.
    guard asset.hasPrefix("assets/sounds/"), !asset.contains("..") else {
      return nil
    }
    let key = FlutterDartProject.lookupKey(forAsset: asset)
    let paths = [
      Bundle.main.bundleURL.appendingPathComponent("Frameworks/App.framework")
        .appendingPathComponent(key),
      Bundle.main.bundleURL.appendingPathComponent(key)
    ]
    return paths.first(where: { FileManager.default.fileExists(atPath: $0.path) })
  }

  private func playMusic(asset: String, volume: Float, loop: Bool) -> Bool {
    do {
      try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
      try AVAudioSession.sharedInstance().setActive(true)
    } catch {
      // Session failure must never block the game; playback may still work.
    }
    if let player = musicPlayer, musicAsset == asset {
      player.numberOfLoops = loop ? -1 : 0
      player.volume = min(max(volume, 0), 1)
      if !player.isPlaying { player.play() } // resume position
      return true
    }
    guard let url = bundledAssetURL(asset) else { return false }
    do {
      let player = try AVAudioPlayer(contentsOf: url)
      player.numberOfLoops = loop ? -1 : 0
      player.volume = min(max(volume, 0), 1)
      player.prepareToPlay()
      musicPlayer = player
      musicAsset = asset
      player.play()
      return true
    } catch {
      musicPlayer = nil
      musicAsset = nil
      return false
    }
  }

  private func playSfx(asset: String, volume: Float) -> Bool {
    let clamped = min(max(volume, 0), 1)
    if clamped <= 0 { return true }
    if let player = sfxPlayers[asset] {
      player.volume = clamped
      player.currentTime = 0
      player.play()
      return true
    }
    guard let url = bundledAssetURL(asset) else { return false }
    do {
      let player = try AVAudioPlayer(contentsOf: url)
      player.volume = clamped
      player.prepareToPlay()
      sfxPlayers[asset] = player
      player.play()
      return true
    } catch {
      return false
    }
  }

  private func installAudioChannel(_ controller: FlutterViewController) {
    let audio = FlutterMethodChannel(
      name: "puzzlequest/audio", binaryMessenger: controller.binaryMessenger)
    audio.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(false); return }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "playMusic":
        result(self.playMusic(
          asset: args["asset"] as? String ?? "",
          volume: Float(args["volume"] as? Double ?? 0.7),
          loop: args["loop"] as? Bool ?? true))
      case "setMusicVolume":
        self.musicPlayer?.volume =
          min(max(Float(args["volume"] as? Double ?? 0.7), 0), 1)
        result(true)
      case "pauseMusic":
        self.musicPlayer?.pause()
        result(true)
      case "playSfx":
        result(self.playSfx(
          asset: args["asset"] as? String ?? "",
          volume: Float(args["volume"] as? Double ?? 0.9)))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
  // APNs custom notification sounds must be inside the app bundle or the
  // app's Library/Sounds directory. The Flutter asset is checked in from the
  // same original WAV as Android's notification channel sound.
  private func installPushSound() {
    let key = FlutterDartProject.lookupKey(forAsset: "assets/sounds/puzzlequest_chime.wav")
    let paths = [
      Bundle.main.bundleURL.appendingPathComponent("Frameworks/App.framework").appendingPathComponent(key),
      Bundle.main.bundleURL.appendingPathComponent(key)
    ]
    guard let source = paths.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
      return
    }
    guard let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else {
      return
    }
    let directory = library.appendingPathComponent("Sounds", isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let destination = directory.appendingPathComponent("puzzlequest_chime.wav")
      try Data(contentsOf: source).write(to: destination, options: .atomic)
    } catch {
      // Failure to install a custom tone must never prevent app startup.
    }
  }

  override func application(_ application: UIApplication,
                            didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    installPushSound()
    if let flutterController = window?.rootViewController as? FlutterViewController {
      installAudioChannel(flutterController)
      let notifications = FlutterMethodChannel(
        name: "puzzlequest/notifications", binaryMessenger: flutterController.binaryMessenger)
      notifications.setMethodCallHandler { call, result in
        switch call.method {
        case "status":
          UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
              result(settings.authorizationStatus == .authorized ||
                     settings.authorizationStatus == .provisional)
            }
          }
        case "request":
          UNUserNotificationCenter.current().requestAuthorization(
            options: [.alert, .badge, .sound]
          ) { granted, _ in
            DispatchQueue.main.async {
              if granted { application.registerForRemoteNotifications() }
              result(granted)
            }
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
