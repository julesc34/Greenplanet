import Foundation

/// One light of the constellation. Immutable once born.
///
/// Everything visual about a particle (drift, twinkle, fine hue) is derived from
/// `seed` and the current time by the deterministic `Engine`. Nothing else is stored.
public struct Particle: Codable, Identifiable, Sendable, Hashable {
    public let id: UUID
    /// Instant of birth.
    public let createdAt: Date
    /// Seed of every variation of this particle.
    public let seed: UInt64
    /// Base position in world space (disk of radius 1), *before* the slow global rotation.
    /// See `Engine.position(of:at:motion:)`.
    public let anchor: SIMD2<Double>
    /// 0...1, derived from how long the birth gesture was held.
    public let intensity: Double
    /// Local hour of birth (0..<24, fractional). Drives the colour of the light.
    /// Stored rather than recomputed so the colour never changes with the time zone.
    public let birthHour: Double
    /// 0 to 2 connections decided at birth, never recomputed.
    public let links: [UUID]

    public init(
        id: UUID = UUID(),
        createdAt: Date,
        seed: UInt64,
        anchor: SIMD2<Double>,
        intensity: Double,
        birthHour: Double,
        links: [UUID]
    ) {
        self.id = id
        self.createdAt = createdAt
        self.seed = seed
        self.anchor = anchor
        self.intensity = intensity
        self.birthHour = birthHour
        self.links = links
    }
}

/// The whole, append-only life of one person's constellation.
public struct Constellation: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    /// Schema version, for migrations.
    public var version: Int
    /// Append-only, sorted by `createdAt`.
    public private(set) var particles: [Particle]

    public init(particles: [Particle] = []) {
        self.version = Self.currentVersion
        self.particles = particles.sorted { $0.createdAt < $1.createdAt }
    }

    /// Birth of the very first light, if any.
    public var firstLightAt: Date? { particles.first?.createdAt }
    public var lastLightAt: Date? { particles.last?.createdAt }
    public var count: Int { particles.count }
    public var isEmpty: Bool { particles.isEmpty }

    /// Adds a particle. Particles are never modified or removed.
    public mutating func append(_ particle: Particle) {
        if let last = particles.last, particle.createdAt < last.createdAt {
            // Should not happen (clock changes): keep the array sorted anyway.
            let index = particles.firstIndex { $0.createdAt > particle.createdAt } ?? particles.endIndex
            particles.insert(particle, at: index)
        } else {
            particles.append(particle)
        }
    }
}
