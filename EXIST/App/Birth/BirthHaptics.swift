import CoreHaptics
import ExistCore

/// The feel of a birth: a continuous vibration that keeps growing stronger while holding
/// (up to full power), a tick when the light is ready (minimum hold reached), and a
/// strong "pop" when it is born.
/// Silent on devices without a Taptic Engine and in the Simulator.
@MainActor
final class BirthHaptics {
    private var engine: CHHapticEngine?
    private var holdPlayer: CHHapticAdvancedPatternPlayer?

    init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = true
            engine.resetHandler = { [weak self] in
                Task { @MainActor in try? self?.engine?.start() }
            }
            self.engine = engine
        } catch {
            engine = nil
        }
    }

    func beginHold() {
        guard let engine else { return }
        do {
            try engine.start()
            let minimum = Engine.Tuning.minimumHold
            let maximum = Engine.Tuning.maximumHold
            // One continuous rumble, felt from the first instant and growing to the strongest
            // the Taptic Engine can give; it stays at full power while the finger stays.
            let crescendo = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.2),
                ],
                relativeTime: 0,
                duration: 30 // the longest continuous event Core Haptics accepts
            )
            let ready = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.7),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
                ],
                relativeTime: minimum
            )
            let intensity = CHHapticParameterCurve(
                parameterID: .hapticIntensityControl,
                controlPoints: [
                    .init(relativeTime: 0, value: 0.22),
                    .init(relativeTime: minimum, value: 0.42),
                    .init(relativeTime: (minimum + maximum) / 2, value: 0.7),
                    .init(relativeTime: maximum, value: 1.0),
                ],
                relativeTime: 0
            )
            let sharpness = CHHapticParameterCurve(
                parameterID: .hapticSharpnessControl,
                controlPoints: [
                    .init(relativeTime: 0, value: 0),
                    .init(relativeTime: maximum, value: 0.45),
                ],
                relativeTime: 0
            )
            let pattern = try CHHapticPattern(events: [crescendo, ready], parameterCurves: [intensity, sharpness])
            let player = try engine.makeAdvancedPlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            holdPlayer = player
        } catch {
            holdPlayer = nil
        }
    }

    func endHold(born: Bool) {
        try? holdPlayer?.stop(atTime: CHHapticTimeImmediate)
        holdPlayer = nil
        guard born, let engine else { return }
        do {
            let pop = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.7),
                ],
                relativeTime: 0
            )
            let afterglow = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.35),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.1),
                ],
                relativeTime: 0.02,
                duration: 0.4
            )
            let fade = CHHapticParameterCurve(
                parameterID: .hapticIntensityControl,
                controlPoints: [.init(relativeTime: 0, value: 1), .init(relativeTime: 0.42, value: 0)],
                relativeTime: 0
            )
            let pattern = try CHHapticPattern(events: [pop, afterglow], parameterCurves: [fade])
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {}
    }
}
