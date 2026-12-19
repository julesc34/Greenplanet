import Foundation

/// SplitMix64: tiny, fast and identical on every platform.
/// Used instead of the system generator so the art is reproducible everywhere.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform double in [0, 1).
    public mutating func unit() -> Double {
        Double(next() >> 11) * 0x1.0p-53
    }

    public mutating func range(_ lower: Double, _ upper: Double) -> Double {
        lower + (upper - lower) * unit()
    }
}

/// Stateless hashing helpers: "the n-th random number of this seed".
public enum Hash {
    public static func mix(_ seed: UInt64, _ salt: UInt64) -> UInt64 {
        var generator = SplitMix64(seed: seed ^ (salt &* 0xD6E8_FEB8_6659_FD93))
        _ = generator.next()
        return generator.next()
    }

    /// Uniform double in [0, 1) for (seed, salt).
    public static func unit(_ seed: UInt64, _ salt: UInt64) -> Double {
        Double(mix(seed, salt) >> 11) * 0x1.0p-53
    }

    public static func range(_ seed: UInt64, _ salt: UInt64, _ lower: Double, _ upper: Double) -> Double {
        lower + (upper - lower) * unit(seed, salt)
    }
}

// MARK: - Small maths helpers

@inlinable
public func clamp<T: Comparable>(_ value: T, _ lower: T, _ upper: T) -> T {
    min(max(value, lower), upper)
}

@inlinable
public func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    a + (b - a) * t
}

@inlinable
public func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
    guard edge1 != edge0 else { return x < edge0 ? 0 : 1 }
    let t = clamp((x - edge0) / (edge1 - edge0), 0, 1)
    return t * t * (3 - 2 * t)
}

extension SIMD2 where Scalar == Double {
    @inlinable
    public var length: Double { (x * x + y * y).squareRoot() }

    @inlinable
    public func rotated(by angle: Double) -> SIMD2<Double> {
        let c = cos(angle), s = sin(angle)
        return SIMD2(x * c - y * s, x * s + y * c)
    }

    @inlinable
    public func distance(to other: SIMD2<Double>) -> Double { (self - other).length }
}
