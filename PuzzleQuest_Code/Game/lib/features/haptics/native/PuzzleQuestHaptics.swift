import CoreHaptics
import Flutter
import UIKit

/// PuzzleQuest haptics — iOS handler for the `puzzlequest/haptics`
/// channel (mega wave). NEW file, not yet wired: the integrator adds it
/// to the Runner target and registers it from AppDelegate (see README in
/// this folder and docs/18_MEGA_HAPTICS_AR.md). Until then the Dart side
/// falls back to Flutter HapticFeedback automatically.
///
/// Protocol: playPattern {event: String, pulses: [{delayMs, durationMs,
/// intensity 0..1}]} -> Bool handled. cancel -> Bool.
///
/// CoreHaptics gives true per-pulse intensity/sharpness on iPhone 8+;
/// older/unsupported devices degrade to UIKit feedback generators,
/// choosing notification-style feedback for failure events.
private var puzzleQuestHapticsAssociatedKey: UInt8 = 0

final class PuzzleQuestHaptics {
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?

    static func register(with messenger: FlutterBinaryMessenger) {
        let instance = PuzzleQuestHaptics()
        let channel = FlutterMethodChannel(
            name: "puzzlequest/haptics", binaryMessenger: messenger)
        channel.setMethodCallHandler { call, result in
            switch call.method {
            case "playPattern":
                let args = call.arguments as? [String: Any]
                let event = args?["event"] as? String ?? ""
                let pulses = args?["pulses"] as? [[String: Any]] ?? []
                result(instance.play(event: event, pulses: pulses))
            case "cancel":
                instance.player?.cancel { _ in }
                result(true)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
        // Keep the handler (and its engine) alive for the app lifetime.
        objc_setAssociatedObject(
            channel, &puzzleQuestHapticsAssociatedKey, instance,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private func play(event: String, pulses: [[String: Any]]) -> Bool {
        guard !pulses.isEmpty else { return false }
        if CHHapticEngine.capabilitiesForHardware().supportsHaptics {
            return playCoreHaptics(pulses: pulses)
        }
        return playUIKitFallback(event: event, pulses: pulses)
    }

    private func playCoreHaptics(pulses: [[String: Any]]) -> Bool {
        do {
            if engine == nil {
                engine = try CHHapticEngine()
                engine?.resetHandler = { [weak self] in
                    try? self?.engine?.start()
                }
            }
            try engine?.start()

            var events: [CHHapticEvent] = []
            var cursor: TimeInterval = 0
            for pulse in pulses {
                let delay = (pulse["delayMs"] as? NSNumber)?.doubleValue ?? 0
                let duration = (pulse["durationMs"] as? NSNumber)?.doubleValue ?? 0
                let intensity = (pulse["intensity"] as? NSNumber)?.doubleValue ?? 0.5
                guard duration > 0 else { continue }
                cursor += delay / 1000.0
                // Short pulses read as crisp transients (ticks/thumps);
                // longer ones as sustained rumbles (win finale, failure tail).
                let type: CHHapticEvent.EventType =
                    duration <= 70 ? .hapticTransient : .hapticContinuous
                events.append(CHHapticEvent(
                    eventType: type,
                    parameters: [
                        CHHapticEventParameter(
                            parameterID: .hapticIntensity,
                            value: Float(min(max(intensity, 0), 1))),
                        CHHapticEventParameter(
                            parameterID: .hapticSharpness,
                            value: type == .hapticTransient ? 0.7 : 0.35),
                    ],
                    relativeTime: cursor,
                    duration: duration / 1000.0))
                cursor += duration / 1000.0
            }
            guard !events.isEmpty, let engine = engine else { return false }
            let pattern = try CHHapticPattern(events: events, parameters: [])
            player = try engine.makePlayer(with: pattern)
            try player?.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            return false // Dart side falls back to HapticFeedback.
        }
    }

    private func playUIKitFallback(event: String, pulses: [[String: Any]]) -> Bool {
        let failureEvents: Set<String> = [
            "wrongPlacement", "errorShake", "purchaseFailure",
        ]
        if failureEvents.contains(event) {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return true
        }
        let peak = pulses.compactMap {
            ($0["intensity"] as? NSNumber)?.doubleValue
        }.max() ?? 0.5
        let style: UIImpactFeedbackGenerator.FeedbackStyle =
            peak >= 0.8 ? .heavy : (peak >= 0.55 ? .medium : .light)
        UIImpactFeedbackGenerator(style: style).impactOccurred()
        return true
    }
}
