import Foundation

/// Fake but realistic constellations, for the debug view, widget previews, tests and
/// still renders. Built with the real birth rules, session by session.
public enum Synthetic {
    public static func generate(count: Int, days: Double, end: Date, seed: UInt64 = 42) -> Constellation {
        guard count > 0 else { return Constellation() }
        var random = SplitMix64(seed: seed)
        let start = end.addingTimeInterval(-days * 86_400)

        // Sessions of 1 to 6 births, spread over the period.
        var births: [(date: Date, session: Int)] = []
        var session = 0
        while births.count < count {
            let size = min(count - births.count, 1 + Int(random.unit() * random.unit() * 6))
            let sessionStart = start.addingTimeInterval(random.unit() * days * 86_400)
            var t = sessionStart
            for _ in 0..<size {
                births.append((t, session))
                t = t.addingTimeInterval(random.range(8, 240))
            }
            session += 1
        }
        births.sort { $0.date < $1.date }

        var constellation = Constellation()
        var focusBySession: [Int: SIMD2<Double>] = [:]
        var lastPoint = SIMD2<Double>.zero
        let calendar = utcCalendar

        // A few loose regions (nuclei) attract sessions, like real habits of touch:
        // the result has clusters, voids and filaments rather than a uniform disk.
        let nucleusCount = 3 + Int(random.unit() * 4)
        let nuclei: [(center: SIMD2<Double>, spread: Double)] = (0..<nucleusCount).map { _ in
            let angle = random.range(0, 2 * .pi)
            let radius = random.range(0.05, 0.6)
            return (SIMD2(cos(angle), sin(angle)) * radius, random.range(0.08, 0.28))
        }

        for birth in births {
            let focus = focusBySession[birth.session] ?? {
                let nucleus = nuclei[Int(random.unit() * Double(nuclei.count))]
                // Gaussian-ish scatter around the nucleus (sum of uniforms).
                let gx = (random.unit() + random.unit() + random.unit() - 1.5) / 1.5
                let gy = (random.unit() + random.unit() + random.unit() - 1.5) / 1.5
                let point = nucleus.center + SIMD2(gx, gy) * nucleus.spread
                focusBySession[birth.session] = point
                return point
            }()
            let step = SIMD2(random.range(-1, 1), random.range(-1, 1)) * 0.06
            let intention = constellation.isEmpty ? focus : (lastPoint.distance(to: focus) < 0.2 ? lastPoint + step : focus + step)
            lastPoint = intention

            let components = calendar.dateComponents([.hour, .minute], from: birth.date)
            let hour = Double(components.hour ?? 0) + Double(components.minute ?? 0) / 60
            let hold = random.range(0.8, 4.5)
            let particle = Engine.makeParticle(
                id: UUID(uuid: uuid(from: &random)),
                intention: intention,
                at: birth.date,
                intensity: Engine.intensity(forHold: hold) ?? 0.2,
                birthHour: hour,
                existing: constellation.particles,
                seed: random.next()
            )
            constellation.append(particle)
        }
        return constellation
    }

    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private static func uuid(from random: inout SplitMix64) -> uuid_t {
        let a = random.next(), b = random.next()
        func byte(_ value: UInt64, _ index: Int) -> UInt8 { UInt8(truncatingIfNeeded: value >> (8 * index)) }
        return (byte(a, 0), byte(a, 1), byte(a, 2), byte(a, 3), byte(a, 4), byte(a, 5), byte(a, 6), byte(a, 7),
                byte(b, 0), byte(b, 1), byte(b, 2), byte(b, 3), byte(b, 4), byte(b, 5), byte(b, 6), byte(b, 7))
    }
}
