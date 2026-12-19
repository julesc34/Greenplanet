import Foundation

/// Linear-ish RGB in 0...1. Kept free of SwiftUI so the core builds anywhere.
public struct RGB: Sendable, Hashable, Codable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public static let white = RGB(1, 1, 1)

    public func mixed(with other: RGB, _ t: Double) -> RGB {
        RGB(lerp(r, other.r, t), lerp(g, other.g, t), lerp(b, other.b, t))
    }

    public var clamped: RGB { RGB(clamp(r, 0, 1), clamp(g, 0, 1), clamp(b, 0, 1)) }

    /// "#RRGGBB", handy for previews and debugging.
    public var hex: String {
        let c = clamped
        return String(format: "#%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded()))
    }
}

/// The colour of a light depends on the local hour of its birth.
/// Always very pale: these are lights, not colours.
public enum Palette {
    /// (hour, colour) keyframes on a 24 h cycle.
    static let keyframes: [(hour: Double, color: RGB)] = [
        (0.0, RGB(0.72, 0.81, 1.00)),   // deep night: cold blue-white
        (4.5, RGB(0.76, 0.80, 1.00)),
        (6.5, RGB(1.00, 0.83, 0.88)),   // dawn: pink-white
        (9.0, RGB(1.00, 0.97, 0.94)),   // day: pure white
        (16.5, RGB(1.00, 0.96, 0.90)),
        (19.5, RGB(1.00, 0.80, 0.60)),  // dusk: pale amber
        (21.5, RGB(0.84, 0.82, 1.00)),  // evening: lavender-white
        (24.0, RGB(0.72, 0.81, 1.00)),
    ]

    /// Base colour for a local hour, without per-particle variation.
    public static func color(forHour hour: Double) -> RGB {
        let h = hour.truncatingRemainder(dividingBy: 24) + (hour < 0 ? 24 : 0)
        for index in 1..<keyframes.count {
            let a = keyframes[index - 1], b = keyframes[index]
            if h <= b.hour {
                let t = smoothstep(a.hour, b.hour, h)
                return a.color.mixed(with: b.color, t)
            }
        }
        return keyframes[0].color
    }

    /// Final colour of a light: hour colour + a tiny seeded variation, slightly pulled to white.
    public static func birthColor(hour: Double, seed: UInt64) -> RGB {
        let base = color(forHour: hour)
        let jitter = RGB(
            Hash.range(seed, 101, -0.035, 0.035),
            Hash.range(seed, 102, -0.035, 0.035),
            Hash.range(seed, 103, -0.035, 0.035)
        )
        let varied = RGB(base.r + jitter.r, base.g + jitter.g, base.b + jitter.b)
        return varied.mixed(with: .white, Hash.range(seed, 104, 0.0, 0.3)).clamped
    }

    /// Colour of the fine connections.
    public static let link = RGB(0.82, 0.86, 1.0)
}
