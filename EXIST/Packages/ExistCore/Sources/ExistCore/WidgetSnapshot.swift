import Foundation

/// A light version of the constellation for the widget extension (tight memory budget).
///
/// The widget runs the same `Engine` on these particles, so it stays perfectly in step
/// with the app.
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public static let defaultLimit = 250

    public var version: Int
    public var generatedAt: Date
    /// Total number of lights in the full constellation.
    public var totalCount: Int
    public var firstLightAt: Date?
    /// At most `defaultLimit` particles, sorted by birth. Links point only inside this set.
    public var particles: [Particle]

    public init(version: Int = Self.currentVersion, generatedAt: Date, totalCount: Int, firstLightAt: Date?, particles: [Particle]) {
        self.version = version
        self.generatedAt = generatedAt
        self.totalCount = totalCount
        self.firstLightAt = firstLightAt
        self.particles = particles
    }

    public static let empty = WidgetSnapshot(generatedAt: .distantPast, totalCount: 0, firstLightAt: nil, particles: [])

    /// Picks the most meaningful lights: the newest, the most intense, and an even
    /// sampling of the rest so old regions of the constellation stay represented.
    public static func make(from constellation: Constellation, limit: Int = defaultLimit, now: Date = Date()) -> WidgetSnapshot {
        let all = constellation.particles
        let selected: [Particle]
        if all.count <= limit {
            selected = all
        } else {
            var chosen = Set<Int>()
            // Newest third.
            let newestCount = limit / 3
            for index in (all.count - newestCount)..<all.count { chosen.insert(index) }
            // Most intense quarter among the rest.
            let intenseCount = limit / 4
            let byIntensity = all.indices
                .filter { !chosen.contains($0) }
                .sorted { all[$0].intensity > all[$1].intensity }
            for index in byIntensity.prefix(intenseCount) { chosen.insert(index) }
            // Even sampling of what remains.
            let remaining = all.indices.filter { !chosen.contains($0) }
            let slots = limit - chosen.count
            if slots > 0, !remaining.isEmpty {
                let step = Double(remaining.count) / Double(slots)
                for slot in 0..<slots {
                    chosen.insert(remaining[min(remaining.count - 1, Int(Double(slot) * step))])
                }
            }
            selected = chosen.sorted().map { all[$0] }
        }

        let ids = Set(selected.map(\.id))
        let pruned = selected.map { particle in
            Particle(
                id: particle.id,
                createdAt: particle.createdAt,
                seed: particle.seed,
                anchor: particle.anchor,
                intensity: particle.intensity,
                birthHour: particle.birthHour,
                links: particle.links.filter(ids.contains)
            )
        }
        return WidgetSnapshot(
            generatedAt: now,
            totalCount: constellation.count,
            firstLightAt: constellation.firstLightAt,
            particles: pruned
        )
    }
}
