import ExistCore
import SwiftUI

/// The waves around the finger and around a newborn light, tuned to feel like ripples in still
/// water rather than a machine:
/// - each wave is born small and *transparent* under the finger, swells, then thins out,
///   so nothing ever pops in or out;
/// - it spreads fast at first then slows down, and widens as it fades;
/// - waves come at slightly irregular intervals, each with its own strength;
/// - when the finger lifts, the waves already out keep spreading and fade on their own
///   (the "echo"), anchored to the sky.
/// Same numbers as the web mock-up (Maquette/index.html, Ripples).
enum Ripples {
    /// Seconds a wave lives.
    static let life: Double = 2.8
    /// Seconds between two waves, at the start of the hold and at full charge.
    static let interval: (start: Double, full: Double) = (1.15, 0.6)
    /// Each interval varies by up to ±30 %.
    static let jitter: Double = 0.3
    /// The aura and the last waves' fade after the finger lifts.
    static let echoFade: Double = 0.6
    /// Duration of the wave that leaves a newborn light.
    static let birthLife: Double = 2.6

    struct Wave {
        /// Seconds since this wave left the finger.
        let age: Double
        /// How charged the light was when the wave left (0...1).
        let charge: Double
        /// 0.7...1.3: no two waves are quite the same.
        let strength: Double
    }

    /// A per-gesture seed, so two holds never ripple alike.
    static func seed(for start: Date) -> Double {
        start.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 997)
    }

    /// Cheap deterministic noise in 0..<1 (identical in the mock-up).
    static func noise(_ seed: Double, _ index: Int) -> Double {
        let x = sin(seed * 12.9898 + Double(index) * 78.233) * 43_758.5453
        return x - x.rounded(.down)
    }

    /// How charged the light is after `elapsed` seconds of hold (0...1, eased).
    static func charge(_ elapsed: Double) -> Double {
        let p = smoothstep(0, Engine.Tuning.maximumHold, elapsed)
        return 1 - (1 - p) * (1 - p)
    }

    /// The waves alive `elapsed` seconds after the hold began. No new wave leaves after
    /// `releasedAfter` (seconds after the start), but those already out keep spreading.
    static func waves(elapsed: Double, releasedAfter: Double?, seed: Double) -> [Wave] {
        let lastEmission = min(elapsed, releasedAfter ?? .infinity)
        var result: [Wave] = []
        var t = 0.05
        var index = 0
        while t <= lastEmission {
            let c = charge(t)
            let age = elapsed - t
            if age < life {
                result.append(Wave(age: age, charge: c, strength: 0.7 + 0.6 * noise(seed, index + 1_000)))
            }
            let base = interval.start + (interval.full - interval.start) * c
            t += base * (1 - jitter + 2 * jitter * noise(seed, index))
            index += 1
        }
        return result
    }

    /// Radius, thickness and opacity of a hold wave.
    static func shape(of wave: Wave) -> (radius: Double, thickness: Double, opacity: Double) {
        let u = clamp(wave.age / life, 0, 1)
        let spread = 1 - pow(1 - u, 2.2)                       // fast, then slowing down
        let envelope = smoothstep(0, 0.2, u) * pow(1 - u, 1.8)  // swells in, thins out
        return (
            12 + (95 + 45 * wave.charge) * spread,
            7 + 20 * u,
            envelope * wave.strength * (0.08 + 0.2 * wave.charge)
        )
    }

    /// Radius, thickness and opacity of the wave leaving a newborn light, or nil once gone.
    static func birthShape(age: Double, intensity: Double) -> (radius: Double, thickness: Double, opacity: Double)? {
        guard age >= 0, age < birthLife else { return nil }
        let u = age / birthLife
        let spread = 1 - pow(1 - u, 2.4)
        let envelope = smoothstep(0, 0.15, u) * pow(1 - u, 2)
        return (8 + (60 + 70 * intensity) * spread, 8 + 24 * u, envelope * (0.06 + 0.12 * intensity))
    }

    /// "The light is ready": a soft swell that rises and settles (never a flash).
    static func readySwell(elapsed: Double) -> Double {
        let x = (elapsed - Engine.Tuning.minimumHold) / 0.3
        return x > 0 ? x * exp(1 - x) : 0
    }

    /// Radial profile of a wave, from its inner edge (0) to its outer edge (1): a soft trailing
    /// tail and a slightly crisper front, like a real ripple. Precomputed once.
    static let profile: [(location: Double, alpha: Double)] = (0...16).map { i in
        let x = Double(i) / 16
        guard i > 0, i < 16 else { return (x, 0) }
        let d = x - 0.6
        let width = d < 0 ? 0.3 : 0.17
        return (x, exp(-(d * d) / (width * width)))
    }

    /// Draws one wave.
    static func drawWave(at center: SIMD2<Double>, radius: Double, thickness: Double, opacity: Double, color: Color, in context: inout GraphicsContext) {
        guard opacity > 0.003, radius > 0 else { return }
        let outer = radius + thickness
        let inner = max(0, radius - thickness)
        context.opacity = 1
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - outer, y: center.y - outer, width: 2 * outer, height: 2 * outer)),
            with: .radialGradient(
                Gradient(stops: profile.map { .init(color: color.opacity(min(1, opacity) * $0.alpha), location: $0.location) }),
                center: center.cgPoint, startRadius: inner, endRadius: outer
            )
        )
    }
}

/// A hold that just ended: its last waves keep spreading from where the finger was, in world
/// space (they follow the sky while the camera glides), and the aura fades.
struct HoldEcho: Equatable {
    let start: Date
    let end: Date
    let world: SIMD2<Double>
    let seed: Double

    func isOver(at now: Date) -> Bool {
        now.timeIntervalSince(end) > Ripples.life
    }
}
