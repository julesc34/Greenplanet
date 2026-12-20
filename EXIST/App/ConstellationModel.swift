import ExistCore
import SwiftUI
import UIKit
import WidgetKit

/// A birth gesture in progress. Everything is in view space: the camera is frozen during the
/// gesture, so the light is born exactly under the finger, whatever the zoom.
struct HoldState: Equatable {
    let start: Date
    /// Where the finger landed (the gesture is cancelled if it slides more than 40 pt away).
    let startPoint: SIMD2<Double>
    /// Where the finger is now: the light will be born here.
    var viewPoint: SIMD2<Double>
}

/// Everything the renderer needs for one frame.
struct RenderFrame {
    let scene: ConstellationScene
    let transform: ViewTransform
    let zoom: Double
    let exposure: Double
    let hold: HoldState?
    let now: Date
    /// Shockwaves around newborn lights (off with Reduce Motion and in exports).
    var birthWaves = false
    /// The last ripples of a hold that just ended.
    var echo: HoldEcho? = nil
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
    /// The last ripples of the previous hold, still spreading for a moment.
    private(set) var echo: HoldEcho?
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
            now: now,
            birthWaves: options.birth == .bloom,
            echo: echo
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
        // Freeze exactly what is on screen: nothing moves under the finger during the gesture.
        camera.freeze(current: currentTransform(viewSize: size, now: now).transform)
        hold = HoldState(start: now, startPoint: view, viewPoint: view)
        haptics.beginHold()
    }

    /// The finger slid away: the gesture is not a birth.
    func holdMoved(to point: CGPoint) {
        guard hold != nil else { return }
        let view = SIMD2<Double>(point)
        if view.distance(to: hold!.startPoint) > 40 { holdCancelled(); return }
        hold!.viewPoint = view
    }

    func holdEnded(now: Date) {
        guard let hold else { return }
        self.hold = nil
        leaveEcho(of: hold, now: now)
        guard let intensity = Engine.intensity(forHold: now.timeIntervalSince(hold.start)),
              let shown = camera.frozen else {
            haptics.endHold(born: false) // released too early: the glow just fades, no message
            camera.unfreeze(now: now)
            return
        }
        haptics.endHold(born: true)
        // The frozen view is exactly what is displayed: the light is born under the finger.
        var view = shown
        view.viewSize = lastViewSize
        giveBirth(at: view.toWorld(hold.viewPoint), intensity: intensity, now: now)
        // Then the camera (never the light) glides softly to its new framing.
        camera.unfreeze(now: now)
    }

    func holdCancelled() {
        guard let hold else { return }
        self.hold = nil
        leaveEcho(of: hold, now: .now)
        haptics.endHold(born: false)
        camera.unfreeze(now: .now)
    }

    /// The waves already out keep spreading from where the finger was, pinned to the sky.
    private func leaveEcho(of hold: HoldState, now: Date) {
        guard var view = camera.frozen else { return }
        view.viewSize = lastViewSize
        echo = HoldEcho(start: hold.start, end: now, world: view.toWorld(hold.viewPoint), seed: Ripples.seed(for: hold.start))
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
        let shown = currentTransform(viewSize: lastViewSize, now: now).transform
        giveBirth(at: point, intensity: 0.6, now: now)
        camera.glide(from: shown, now: now)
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

    func panned(by translation: CGPoint, viewSize: CGSize, now: Date) {
        let fit = currentTransform(viewSize: SIMD2<Double>(viewSize), now: now).fit
        camera.pan(by: SIMD2<Double>(translation), fit: fit)
    }

    /// - Parameter velocity: finger velocity at release (points per second), for inertia.
    func navigationEnded(velocity: CGPoint, now: Date) {
        camera.endInteraction(now: now, velocity: SIMD2<Double>(velocity))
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
