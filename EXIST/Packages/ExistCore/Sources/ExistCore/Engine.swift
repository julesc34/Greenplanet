import Foundation

// MARK: - Output of the engine

/// Visual state of one light at a given instant.
public struct StarState: Sendable, Identifiable, Equatable {
    public let id: UUID
    /// World position (disk of radius ~1, y pointing down like the screen).
    public var position: SIMD2<Double>
    /// Brightness, ~0.2...1 once settled; can exceed 1 during the birth bloom.
    public var brightness: Double
    /// Relative size factor (~0.5...2.5).
    public var size: Double
    public var color: RGB
    /// Seconds since birth.
    public var age: TimeInterval
    public var intensity: Double
}

/// A fine connection between two stars (indices into `ConstellationScene.stars`).
public struct LinkState: Sendable, Equatable {
    public var from: Int
    public var to: Int
    /// 0...1
    public var opacity: Double
    /// 0...1: how much of the line is drawn (it traces itself after a birth).
    public var progress: Double
}

public struct ConstellationScene: Sendable, Equatable {
    public var time: Date
    public var stars: [StarState]
    public var links: [LinkState]

    public var positions: [SIMD2<Double>] { stars.map(\.position) }
}

/// How a newborn light enters the scene.
public enum BirthStyle: Sendable, Equatable {
    /// Flash, then settles (app).
    case bloom
    /// Simple fade-in (Reduce Motion).
    case fade
    /// Already there (widget, export): the widget animates new lights itself between entries.
    case instant
}

/// What the renderer wants the engine to compute.
public struct EngineOptions: Sendable, Equatable {
    /// Per-particle drift and link breathing.
    public var motion: Bool
    /// Fast, subtle twinkle (app only, never in widgets).
    public var twinkle: Bool
    public var birth: BirthStyle
    /// > 1 with "Increase Contrast".
    public var brightnessBoost: Double

    public init(motion: Bool = true, twinkle: Bool = true, birth: BirthStyle = .bloom, brightnessBoost: Double = 1) {
        self.motion = motion
        self.twinkle = twinkle
        self.birth = birth
        self.brightnessBoost = brightnessBoost
    }

    public static let app = EngineOptions()
    public static let reducedMotion = EngineOptions(motion: false, twinkle: false, birth: .fade)
    public static let widget = EngineOptions(motion: false, twinkle: false, birth: .instant)
    public static let still = EngineOptions(motion: false, twinkle: false, birth: .instant)
}

// MARK: - Engine

/// The deterministic heart of EXIST.
///
/// `scene = Engine.evaluate(particles, at: t)` is a pure function: the app, the widget,
/// an exported image or a future synced device all draw exactly the same constellation
/// for the same instant, without any simulation state.
public enum Engine {

    // MARK: Parameters

    public enum Tuning {
        /// Minimum hold for a birth (seconds). Below: nothing is born.
        public static let minimumHold: TimeInterval = 0.8
        /// Hold duration giving the maximum intensity.
        public static let maximumHold: TimeInterval = 4.0
        /// Two births closer than this belong to the same "session" and are linked.
        public static let sessionGap: TimeInterval = 10 * 60
        /// Radius in which a newborn looks for a neighbour to connect to.
        public static let linkRadius: Double = 0.22
        /// A session's thread is not drawn across the sky: beyond this distance, no session link.
        public static let sessionLinkMaxDistance: Double = 0.35
        /// Particles never go beyond this radius.
        public static let softEdge: Double = 0.94
        /// One full turn of the constellation, in seconds (≈ 7 months).
        public static let rotationPeriod: TimeInterval = 210 * 86_400
        /// Inner regions turn slightly faster than outer ones (a galaxy-like shear).
        public static let rotationShear: Double = 0.08
        /// Brightness never falls below this share of the original, however old the light.
        public static let agingFloor: Double = 0.58
        /// Time constant of aging, in days.
        public static let agingDays: Double = 45
        /// Duration of the line drawing itself after a birth.
        public static let linkTraceDuration: TimeInterval = 2.2
    }

    // MARK: Birth

    /// Intensity (0...1) for a hold of `duration` seconds, or `nil` if too short to give birth.
    public static func intensity(forHold duration: TimeInterval) -> Double? {
        guard duration >= Tuning.minimumHold else { return nil }
        let x = clamp((duration - Tuning.minimumHold) / (Tuning.maximumHold - Tuning.minimumHold), 0, 1)
        let eased = 1 - (1 - x) * (1 - x)
        return 0.15 + 0.85 * eased
    }

    /// Creates a new particle born at `date`, where the person touched (`intention`, world space
    /// *as currently displayed*).
    ///
    /// - The final position is the intention plus a small seeded offset, kept inside the world disk.
    /// - The particle is linked to the previous one if it belongs to the same session, and maybe
    ///   to its nearest neighbour.
    public static func makeParticle(
        id: UUID = UUID(),
        intention: SIMD2<Double>,
        at date: Date,
        intensity: Double,
        birthHour: Double,
        existing: [Particle],
        seed: UInt64
    ) -> Particle {
        let t = date.timeIntervalSinceReferenceDate

        // 1. Position: intention + small generative offset, softly kept inside the disk.
        let angle = Hash.range(seed, 1, 0, 2 * .pi)
        let distance = Hash.range(seed, 2, 0.008, 0.035)
        var point = intention + SIMD2(cos(angle), sin(angle)) * distance
        let radius = point.length
        if radius > Tuning.softEdge {
            let pulledIn = Tuning.softEdge - Hash.range(seed, 3, 0, 0.08)
            point = point / radius * pulledIn
        }

        // 2. Store the anchor *before* rotation, so that at birth the light is exactly here.
        let anchor = point.rotated(by: -rotationAngle(radius: point.length, at: t))

        // 3. Connections.
        var links: [UUID] = []
        if let previous = existing.last,
           t - previous.createdAt.timeIntervalSinceReferenceDate < Tuning.sessionGap,
           t >= previous.createdAt.timeIntervalSinceReferenceDate,
           position(of: previous, at: t, motion: false).distance(to: point) < Tuning.sessionLinkMaxDistance {
            links.append(previous.id)
        }
        let probability = links.isEmpty ? 0.75 : 0.35
        if Hash.unit(seed, 4) < probability {
            var best: (id: UUID, distance: Double)?
            for other in existing where !links.contains(other.id) {
                let d = position(of: other, at: t, motion: false).distance(to: point)
                if d < Tuning.linkRadius, d < (best?.distance ?? .infinity) {
                    best = (other.id, d)
                }
            }
            if let best { links.append(best.id) }
        }

        return Particle(
            id: id,
            createdAt: date,
            seed: seed,
            anchor: anchor,
            intensity: clamp(intensity, 0, 1),
            birthHour: birthHour,
            links: Array(links.prefix(2))
        )
    }

    // MARK: Time

    /// Global rotation angle for a given radius at absolute time `t` (seconds since 2001).
    public static func rotationAngle(radius: Double, at t: TimeInterval) -> Double {
        let shear = 1 + Tuning.rotationShear * (1 - clamp(radius, 0, 1))
        return 2 * .pi * (t / Tuning.rotationPeriod) * shear
    }

    /// World position of a particle at absolute time `t`.
    public static func position(of particle: Particle, at t: TimeInterval, motion: Bool) -> SIMD2<Double> {
        let base = particle.anchor.rotated(by: rotationAngle(radius: particle.anchor.length, at: t))
        guard motion else { return base }
        let seed = particle.seed
        let amplitude = Hash.range(seed, 10, 0.002, 0.007)
        let periodX = Hash.range(seed, 11, 50, 190)
        let periodY = Hash.range(seed, 12, 60, 210)
        let phaseX = Hash.range(seed, 13, 0, 2 * .pi)
        let phaseY = Hash.range(seed, 14, 0, 2 * .pi)
        // Relative to the wobble at birth, so a newborn appears exactly where it was placed.
        let birth = particle.createdAt.timeIntervalSinceReferenceDate
        let wobble = SIMD2(
            sin(2 * .pi * t / periodX + phaseX) - sin(2 * .pi * birth / periodX + phaseX),
            cos(2 * .pi * t / periodY + phaseY) - cos(2 * .pi * birth / periodY + phaseY)
        )
        return base + wobble * amplitude
    }

    // MARK: Evaluation

    /// The whole constellation at `date`. Particles born after `date` are not shown.
    public static func evaluate(
        _ particles: [Particle],
        at date: Date,
        options: EngineOptions = .app
    ) -> ConstellationScene {
        let t = date.timeIntervalSinceReferenceDate
        var stars: [StarState] = []
        stars.reserveCapacity(particles.count)
        var indexByID: [UUID: Int] = [:]
        indexByID.reserveCapacity(particles.count)

        for particle in particles {
            let age = t - particle.createdAt.timeIntervalSinceReferenceDate
            guard age >= 0 else { continue }
            indexByID[particle.id] = stars.count
            stars.append(star(for: particle, age: age, t: t, options: options))
        }

        var links: [LinkState] = []
        links.reserveCapacity(stars.count)
        for particle in particles {
            guard let to = indexByID[particle.id], !particle.links.isEmpty else { continue }
            let newer = stars[to]
            for linkID in particle.links {
                guard let from = indexByID[linkID] else { continue }
                let older = stars[from]
                let progress: Double
                switch options.birth {
                case .bloom: progress = smoothstep(0, Tuning.linkTraceDuration, newer.age)
                case .fade: progress = smoothstep(0, 0.6, newer.age)
                case .instant: progress = 1
                }
                let settled = min(agingFactor(age: older.age), agingFactor(age: newer.age))
                var opacity = 0.26 * settled * (0.6 + 0.4 * min(older.intensity, newer.intensity))
                if options.motion {
                    let phase = Hash.range(particle.seed, 20, 0, 2 * .pi)
                    opacity *= 0.85 + 0.15 * sin(2 * .pi * t / 23 + phase)
                }
                links.append(LinkState(from: from, to: to, opacity: clamp(opacity * options.brightnessBoost, 0, 1), progress: progress))
            }
        }

        return ConstellationScene(time: date, stars: stars, links: links)
    }

    /// Slow, never-ending fading of old lights towards `agingFloor`.
    public static func agingFactor(age: TimeInterval) -> Double {
        let days = max(0, age) / 86_400
        return Tuning.agingFloor + (1 - Tuning.agingFloor) * exp(-days / Tuning.agingDays)
    }

    static func star(for particle: Particle, age: TimeInterval, t: TimeInterval, options: EngineOptions) -> StarState {
        let seed = particle.seed
        let base = 0.40 + 0.60 * particle.intensity
        let aging = agingFactor(age: age)

        var emergence = 1.0, bloom = 1.0, sizeBloom = 1.0
        switch options.birth {
        case .bloom:
            emergence = smoothstep(0, 0.35, age)
            bloom = 1 + 1.6 * exp(-age / 0.9)
            sizeBloom = 1 + 0.7 * exp(-age / 1.2)
        case .fade:
            emergence = smoothstep(0, 1.2, age)
        case .instant:
            break
        }

        var twinkle = 1.0
        if options.twinkle {
            let p1 = Hash.range(seed, 30, 2.5, 6.5), p2 = Hash.range(seed, 31, 0.9, 2.2)
            let f1 = Hash.range(seed, 32, 0, 2 * .pi), f2 = Hash.range(seed, 33, 0, 2 * .pi)
            twinkle = 1 + 0.09 * sin(2 * .pi * t / p1 + f1) + 0.04 * sin(2 * .pi * t / p2 + f2)
        }

        let brightness = base * aging * bloom * emergence * twinkle * options.brightnessBoost
        let size = (0.55 + 0.95 * particle.intensity) * sizeBloom * (0.4 + 0.6 * emergence)

        return StarState(
            id: particle.id,
            position: position(of: particle, at: t, motion: options.motion),
            brightness: brightness,
            size: size,
            color: Palette.birthColor(hour: particle.birthHour, seed: seed),
            age: age,
            intensity: particle.intensity
        )
    }
}
