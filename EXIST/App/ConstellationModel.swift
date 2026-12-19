import ExistCore
import SwiftUI
import UIKit
import WidgetKit

/// A birth gesture in progress.
struct HoldState: Equatable {
    let start: Date
    let viewPoint: SIMD2<Double>
    /// Where the light will be born, in world space, frozen when the finger lands.
    let worldPoint: SIMD2<Double>
}

/// Everything the renderer needs for one frame.
struct RenderFrame {
    let scene: ConstellationScene
    let transform: ViewTransform
    let zoom: Double
    let exposure: Double
    let hold: HoldState?
    let now: Date
}

struct ExportPayload: Identifiable {
    let id = UUID()
    let images: [UIImage]
}

@MainActor
@Observable
final class ConstellationModel {
    private(set) var constellation = Constellation()
    private(set) var isLoaded = false
    /// Debug only: a synthetic constellation, never saved.
    private(set) var isSynthetic = false
    private(set) var hold: HoldState?
    private(set) var camera = CameraState()
    var infoVisible = false
    var exportPayload: ExportPayload?

    @ObservationIgnored private var store: ConstellationStore?
    @ObservationIgnored private let haptics = BirthHaptics()
    @ObservationIgnored private var infoTask: Task<Void, Never>?
    @ObservationIgnored private var lastViewSize = SIMD2<Double>(390, 844)

    init() {
        #if DEBUG
        // Scheme argument "-EXISTSynthetic 500" shows a fake constellation (not saved).
        let synthetic = UserDefaults.standard.integer(forKey: "EXISTSynthetic")
        if synthetic > 0 {
            constellation = Synthetic.generate(count: synthetic, days: max(30, Double(synthetic) / 6), end: .now)
            isSynthetic = true
            isLoaded = true
            return
        }
        #endif
        let store = ConstellationStore(directory: SharedContainer.directory())
        self.store = store
        Task { await self.load() }
    }

    private func load() async {
        guard let store else { return }
        do {
            constellation = try await store.load()
        } catch {
            // Both the file and its backup are unreadable (they were moved aside, not lost).
            constellation = Constellation()
        }
        isLoaded = true
    }

    // MARK: - Frames

    func frame(at now: Date, viewSize: CGSize, options: EngineOptions) -> RenderFrame {
        let size = SIMD2<Double>(viewSize)
        let scene = Engine.evaluate(constellation.particles, at: now, options: options)
        let fit = automaticFraming(scene: scene, size: size, now: now, motion: options.motion)
        let transform = camera.effective(fit: fit, now: now)
        return RenderFrame(
            scene: scene,
            transform: transform,
            zoom: RenderStyle.zoomFactor(scale: transform.scale, viewSize: size),
            exposure: RenderStyle.exposure(worldPoints: scene.positions, scale: transform.scale),
            hold: hold,
            now: now
        )
    }

    /// The whole constellation, with a very slow breathing zoom.
    private func automaticFraming(scene: ConstellationScene, size: SIMD2<Double>, now: Date, motion: Bool) -> ViewTransform {
        var fit = Framing.fit(scene.positions, viewSize: size)
        if motion {
            fit.scale *= 1 + 0.02 * sin(2 * .pi * now.timeIntervalSinceReferenceDate / 48)
        }
        return fit
    }

    private func currentTransform(viewSize: SIMD2<Double>, now: Date) -> (transform: ViewTransform, fit: ViewTransform) {
        let scene = Engine.evaluate(constellation.particles, at: now, options: .still)
        let fit = automaticFraming(scene: scene, size: viewSize, now: now, motion: true)
        return (camera.effective(fit: fit, now: now), fit)
    }

    // MARK: - Birth gesture

    func holdBegan(at point: CGPoint, viewSize: CGSize, now: Date) {
        guard isLoaded else { return }
        let size = SIMD2<Double>(viewSize)
        lastViewSize = size
        let view = SIMD2<Double>(point)
        let world = currentTransform(viewSize: size, now: now).transform.toWorld(view)
        hold = HoldState(start: now, viewPoint: view, worldPoint: world)
        haptics.beginHold()
    }

    /// The finger slid away: the gesture is not a birth.
    func holdMoved(to point: CGPoint) {
        guard let hold else { return }
        if SIMD2<Double>(point).distance(to: hold.viewPoint) > 40 { holdCancelled() }
    }

    func holdEnded(now: Date) {
        guard let hold else { return }
        self.hold = nil
        guard let intensity = Engine.intensity(forHold: now.timeIntervalSince(hold.start)) else {
            haptics.endHold(born: false) // released too early: the glow just fades, no message
            return
        }
        haptics.endHold(born: true)
        giveBirth(at: hold.worldPoint, intensity: intensity, now: now)
    }

    func holdCancelled() {
        guard hold != nil else { return }
        hold = nil
        haptics.endHold(born: false)
    }

    /// VoiceOver action: the hold gesture is hard to perform with VoiceOver on.
    func createAccessibleLight() {
        let now = Date()
        var random = SystemRandomNumberGenerator()
        let anchor: SIMD2<Double>
        if let last = constellation.particles.last {
            anchor = Engine.position(of: last, at: now.timeIntervalSinceReferenceDate, motion: false)
        } else {
            anchor = .zero
        }
        let angle = Double.random(in: 0..<(2 * .pi), using: &random)
        let point = anchor + SIMD2(cos(angle), sin(angle)) * Double.random(in: 0.04...0.12, using: &random)
        giveBirth(at: point, intensity: 0.6, now: now)
        UIAccessibility.post(notification: .announcement, argument: "Une lumière est née.")
    }

    private func giveBirth(at world: SIMD2<Double>, intensity: Double, now: Date) {
        let components = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        let hour = Double(components.hour ?? 0) + Double(components.minute ?? 0) / 60 + Double(components.second ?? 0) / 3_600
        let particle = Engine.makeParticle(
            intention: world,
            at: now,
            intensity: intensity,
            birthHour: hour,
            existing: constellation.particles,
            seed: UInt64.random(in: .min ... .max)
        )
        constellation.append(particle)
        persist(particle)
    }

    private func persist(_ particle: Particle) {
        guard let store, !isSynthetic else { return }
        Task {
            do {
                try await store.append(particle)
                WidgetCenter.shared.reloadAllTimelines()
            } catch {
                print("EXIST: could not save the new light: \(error)")
            }
        }
    }

    // MARK: - Camera

    func navigationBegan(viewSize: CGSize, now: Date) {
        holdCancelled()
        let size = SIMD2<Double>(viewSize)
        lastViewSize = size
        camera.beginInteraction(current: currentTransform(viewSize: size, now: now).transform)
    }

    func pinched(by factor: CGFloat, around focus: CGPoint, viewSize: CGSize, now: Date) {
        let fit = currentTransform(viewSize: SIMD2<Double>(viewSize), now: now).fit
        camera.zoom(by: Double(factor), around: SIMD2<Double>(focus), fit: fit)
    }

    func panned(by translation: CGPoint) {
        camera.pan(by: SIMD2<Double>(translation))
    }

    func navigationEnded(now: Date) {
        camera.endInteraction(now: now)
    }

    func returnHome(now: Date) {
        let current = currentTransform(viewSize: lastViewSize, now: now).transform
        camera.returnHome(current: current, now: now)
    }

    // MARK: - The only figure of the app

    func showInfo() {
        guard !constellation.isEmpty else { return }
        infoVisible = true
        infoTask?.cancel()
        infoTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            infoVisible = false
        }
    }

    // MARK: - Export

    func requestExport(viewSize: CGSize) {
        holdCancelled()
        guard !constellation.isEmpty else { return }
        let images = ExportRenderer.images(for: constellation.particles, at: .now, wallpaperSize: viewSize)
        guard !images.isEmpty else { return }
        exportPayload = ExportPayload(images: images)
    }
}
