import Foundation
import Testing
@testable import ExistCore

private let reference = Date(timeIntervalSinceReferenceDate: 820_000_000) // late 2026

private func particle(_ seconds: TimeInterval, intensity: Double = 0.5, existing: [Particle] = [], at point: SIMD2<Double> = .zero, seed: UInt64 = 7) -> Particle {
    Engine.makeParticle(
        intention: point,
        at: reference.addingTimeInterval(seconds),
        intensity: intensity,
        birthHour: 21.25,
        existing: existing,
        seed: seed
    )
}

@Suite("Random")
struct RandomTests {
    @Test func splitMixMatchesReferenceValues() {
        var generator = SplitMix64(seed: 0)
        #expect(generator.next() == 0xE220_A839_7B1D_CDAF)
        #expect(generator.next() == 0x6E78_9E6A_A1B9_65F4)
    }

    @Test func hashIsStableAndInRange() {
        for salt in 0..<1_000 as Range<UInt64> {
            let value = Hash.unit(123, salt)
            #expect(value >= 0 && value < 1)
            #expect(value == Hash.unit(123, salt))
        }
        #expect(Hash.unit(1, 1) != Hash.unit(1, 2))
    }
}

@Suite("Engine")
struct EngineTests {
    @Test func holdBelowThresholdGivesNothing() {
        #expect(Engine.intensity(forHold: 0.2) == nil)
        #expect(Engine.intensity(forHold: 0.79) == nil)
    }

    @Test func intensityGrowsWithHoldAndIsCapped() throws {
        let short = try #require(Engine.intensity(forHold: 0.8))
        let medium = try #require(Engine.intensity(forHold: 2))
        let long = try #require(Engine.intensity(forHold: 4))
        let longer = try #require(Engine.intensity(forHold: 30))
        #expect(short < medium && medium < long)
        #expect(long == longer)
        #expect(abs(long - 1) < 1e-12)
    }

    @Test func newbornAppearsWhereItWasPlaced() {
        let intention = SIMD2(0.3, -0.2)
        let p = particle(0, at: intention)
        let t = p.createdAt.timeIntervalSinceReferenceDate
        let still = Engine.position(of: p, at: t, motion: false)
        let moving = Engine.position(of: p, at: t, motion: true)
        #expect(still.distance(to: intention) < 0.04)  // only the small generative offset
        #expect(still.distance(to: moving) < 1e-9)     // the wobble starts at zero
    }

    @Test func particlesStayInsideTheWorldDisk() {
        let p = particle(0, at: SIMD2(5, 5))
        #expect(p.anchor.length <= Engine.Tuning.softEdge + 1e-9)
    }

    @Test func constellationSlowlyTurns() {
        let p = particle(0, at: SIMD2(0.5, 0))
        let t = p.createdAt.timeIntervalSinceReferenceDate
        let now = Engine.position(of: p, at: t, motion: false)
        let inAMonth = Engine.position(of: p, at: t + 30 * 86_400, motion: false)
        let inAnHour = Engine.position(of: p, at: t + 3_600, motion: false)
        #expect(now.distance(to: inAnHour) < 0.001)  // imperceptible within a session
        #expect(now.distance(to: inAMonth) > 0.2)    // obvious after weeks
        #expect(abs(now.length - inAMonth.length) < 1e-9) // a rotation, not a drift away
    }

    @Test func evaluationIsDeterministic() {
        let constellation = Synthetic.generate(count: 300, days: 90, end: reference)
        let a = Engine.evaluate(constellation.particles, at: reference, options: .app)
        let b = Engine.evaluate(constellation.particles, at: reference, options: .app)
        #expect(a == b)
        #expect(a.stars.count == 300)
    }

    @Test func futureParticlesAreHidden() {
        let first = particle(0)
        let second = particle(60, existing: [first], seed: 8)
        let scene = Engine.evaluate([first, second], at: reference.addingTimeInterval(30))
        #expect(scene.stars.map(\.id) == [first.id])
        #expect(scene.links.isEmpty)
    }

    @Test func sameSessionBirthsAreLinked() {
        let first = particle(0)
        let second = particle(120, existing: [first], seed: 9)
        #expect(second.links.first == first.id)
        // Hours later, far away: no session link to the previous light.
        let later = particle(3 * 3_600, existing: [first, second], at: SIMD2(0.9, 0), seed: 10)
        #expect(!later.links.contains(second.id))
    }

    @Test func sessionThreadIsNotDrawnAcrossTheSky() {
        let first = particle(0, at: SIMD2(-0.6, 0))
        let far = particle(60, existing: [first], at: SIMD2(0.6, 0), seed: 13)
        #expect(!far.links.contains(first.id))
    }

    @Test func neverMoreThanTwoLinks() {
        let constellation = Synthetic.generate(count: 500, days: 30, end: reference, seed: 3)
        #expect(constellation.particles.allSatisfy { $0.links.count <= 2 })
        #expect(constellation.particles.contains { !$0.links.isEmpty })
    }

    @Test func birthBloomThenSettles() {
        let p = particle(0, intensity: 0.8)
        let born = p.createdAt
        let star = { (seconds: TimeInterval) in
            Engine.evaluate([p], at: born.addingTimeInterval(seconds), options: EngineOptions(twinkle: false)).stars[0]
        }
        #expect(star(0).brightness == 0)                  // emerges from nothing
        #expect(star(0.5).brightness > star(30).brightness) // flash
        #expect(star(400 * 86_400).brightness > 0.2)      // never disappears
        #expect(star(400 * 86_400).brightness < star(30).brightness)
    }

    @Test func widgetShowsANewbornImmediately() {
        let first = particle(0)
        let second = particle(60, existing: [first], seed: 12)
        let scene = Engine.evaluate([first, second], at: second.createdAt.addingTimeInterval(0.05), options: .widget)
        #expect(scene.stars[1].brightness > 0.2)
        #expect(scene.links.first?.progress == 1)
    }

    @Test func linkTracesItself() {
        let first = particle(0)
        let second = particle(60, existing: [first], seed: 11)
        let early = Engine.evaluate([first, second], at: second.createdAt.addingTimeInterval(0.5)).links[0]
        let late = Engine.evaluate([first, second], at: second.createdAt.addingTimeInterval(10)).links[0]
        #expect(early.progress > 0 && early.progress < 1)
        #expect(late.progress == 1)
    }

    @Test func colourFollowsTheHourAndStaysPale() {
        let night = Palette.color(forHour: 2)
        let dusk = Palette.color(forHour: 19.5)
        #expect(night.b > night.r)   // cold
        #expect(dusk.r > dusk.b)     // warm
        for hour in stride(from: 0.0, to: 24, by: 0.5) {
            let c = Palette.birthColor(hour: hour, seed: UInt64(hour * 10))
            #expect(min(c.r, c.g, c.b) > 0.5) // never saturated
        }
    }
}

@Suite("Framing")
struct FramingTests {
    @Test func everyPointIsVisible() {
        let constellation = Synthetic.generate(count: 400, days: 60, end: reference)
        let points = Engine.evaluate(constellation.particles, at: reference, options: .still).positions
        let size = SIMD2(390.0, 844.0)
        let transform = Framing.fit(points, viewSize: size)
        for p in points {
            let v = transform.toView(p)
            #expect(v.x >= 0 && v.x <= size.x && v.y >= 0 && v.y <= size.y)
        }
    }

    @Test func roundTripWorldView() {
        let t = ViewTransform(center: SIMD2(0.1, -0.2), scale: 300, viewSize: SIMD2(390, 844))
        let p = SIMD2(0.42, 0.17)
        #expect(t.toWorld(t.toView(p)).distance(to: p) < 1e-12)
        let zoomed = t.zoomed(by: 2.5, around: SIMD2(100, 600))
        #expect(zoomed.toView(t.toWorld(SIMD2(100, 600))).distance(to: SIMD2(100, 600)) < 1e-9)
    }

    @Test func lonelyLightDoesNotFillTheScreen() {
        let transform = Framing.fit([SIMD2(0.2, 0.2)], viewSize: SIMD2(390, 844))
        #expect(transform.scale < 1_000)
        #expect(transform.toView(SIMD2(0.2, 0.2)).distance(to: SIMD2(195, 422)) < 1e-9)
    }
}

@Suite("Persistence")
struct PersistenceTests {
    func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("exist-tests-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func codableRoundTrip() throws {
        let constellation = Synthetic.generate(count: 50, days: 10, end: reference)
        let data = try ConstellationStore.encoder.encode(constellation)
        let decoded = try ConstellationStore.decode(data)
        #expect(decoded == constellation)
        #expect(decoded.version == Constellation.currentVersion)
    }

    @Test func appendPersistsAndWritesSnapshot() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConstellationStore(directory: directory)
        #expect(try await store.load().isEmpty)

        let first = particle(0)
        try await store.append(first)
        try await store.append(particle(30, existing: [first], seed: 99))

        let reloaded = try await ConstellationStore(directory: directory).load()
        #expect(reloaded.count == 2)
        let snapshot = try #require(ConstellationStore.loadSnapshot(directory: directory))
        #expect(snapshot.totalCount == 2)
        #expect(snapshot.particles.count == 2)
    }

    @Test func unreadableFileFallsBackToBackupAndIsKeptAside() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConstellationStore(directory: directory)
        let first = particle(0)
        try await store.append(first)
        try await store.append(particle(30, existing: [first], seed: 5))

        // Corrupt the main file.
        let main = directory.appendingPathComponent(ConstellationStore.mainFileName)
        try Data("not json".utf8).write(to: main)

        let recovered = try await ConstellationStore(directory: directory).load()
        #expect(recovered.count == 1) // the backup is the previous version
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(files.contains { $0.hasPrefix("constellation.unreadable-") })
    }
}

@Suite("Widget snapshot")
struct SnapshotTests {
    @Test func smallConstellationIsKeptWhole() {
        let constellation = Synthetic.generate(count: 40, days: 10, end: reference)
        let snapshot = WidgetSnapshot.make(from: constellation)
        #expect(snapshot.particles == constellation.particles)
    }

    @Test func largeConstellationIsSampled() {
        let constellation = Synthetic.generate(count: 2_000, days: 365, end: reference)
        let snapshot = WidgetSnapshot.make(from: constellation, limit: 250)
        #expect(snapshot.particles.count == 250)
        #expect(snapshot.totalCount == 2_000)
        // The newest light is always there.
        #expect(snapshot.particles.last?.id == constellation.particles.last?.id)
        // Links only point inside the snapshot.
        let ids = Set(snapshot.particles.map(\.id))
        #expect(snapshot.particles.allSatisfy { $0.links.allSatisfy(ids.contains) })
        // Sorted by birth.
        #expect(zip(snapshot.particles, snapshot.particles.dropFirst()).allSatisfy { $0.createdAt <= $1.createdAt })
    }
}

@Suite("Phrases")
struct PhrasesTests {
    var paris: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }

    @Test func countsAreGroupedTheFrenchWay() {
        #expect(Phrases.lights(1) == "1 lumière")
        #expect(Phrases.lights(12) == "12 lumières")
        #expect(Phrases.lights(1_247) == "1\u{202F}247 lumières")
        #expect(Phrases.lights(1_000_000) == "1\u{202F}000\u{202F}000 lumières")
    }

    @Test func infoLine() {
        let first = paris.date(from: DateComponents(year: 2026, month: 3, day: 3, hour: 22))!
        #expect(Phrases.infoLine(count: 1_247, since: first, calendar: paris) == "1\u{202F}247 lumières · depuis le 3 mars 2026")
        let firstOfMay = paris.date(from: DateComponents(year: 2026, month: 5, day: 1, hour: 9))!
        #expect(Phrases.infoLine(count: 2, since: firstOfMay, calendar: paris) == "2 lumières · depuis le 1er mai 2026")
    }

    @Test func accessibilitySummary() {
        let now = paris.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 23))!
        let tonight = paris.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 21, minute: 14))!
        #expect(Phrases.accessibilitySummary(count: 312, lastLight: tonight, now: now, calendar: paris)
                == "Ta constellation compte 312 lumières. La plus récente est née ce soir, à 21 h 14.")
        let yesterday = paris.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 8, minute: 5))!
        #expect(Phrases.accessibilitySummary(count: 1, lastLight: yesterday, now: now, calendar: paris)
                == "Ta constellation compte une lumière. Elle est née hier, à 8 h 05.")
    }
}

@Suite("Camera")
struct CameraTests {
    let fit = ViewTransform(center: .zero, scale: 300, viewSize: SIMD2(390, 844))

    @Test func followsTheAutomaticFramingByDefault() {
        #expect(CameraState().effective(fit: fit, now: reference) == fit)
    }

    @Test func keepsTheUserFramingThenSlowlyReturns() {
        var camera = CameraState()
        camera.beginInteraction(current: fit)
        camera.zoom(by: 3, around: SIMD2(195, 422), fit: fit)
        camera.endInteraction(now: reference)
        let during = camera.effective(fit: fit, now: reference.addingTimeInterval(5))
        #expect(abs(during.scale - 900) < 1e-9)
        let returning = camera.effective(fit: fit, now: reference.addingTimeInterval(CameraState.idleDelay + 3))
        #expect(returning.scale < 900 && returning.scale > 300)
        let back = camera.effective(fit: fit, now: reference.addingTimeInterval(CameraState.idleDelay + 7))
        #expect(back == fit)
    }

    @Test func zoomIsLimited() {
        var camera = CameraState()
        camera.beginInteraction(current: fit)
        camera.zoom(by: 1_000, around: SIMD2(195, 422), fit: fit)
        #expect(camera.user!.scale <= fit.scale * CameraState.maximumZoom + 1e-9)
        camera.zoom(by: 0.0001, around: SIMD2(195, 422), fit: fit)
        #expect(camera.user!.scale >= fit.scale * CameraState.minimumZoom - 1e-9)
    }

    @Test func doubleTapReturnsQuickly() {
        var camera = CameraState()
        camera.beginInteraction(current: fit)
        camera.pan(by: SIMD2(100, 0))
        let current = camera.effective(fit: fit, now: reference)
        camera.returnHome(current: current, now: reference)
        #expect(camera.effective(fit: fit, now: reference.addingTimeInterval(1)) == fit)
    }
}
