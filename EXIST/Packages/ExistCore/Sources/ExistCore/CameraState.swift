import Foundation

/// The camera is a pure function of time too: it blends the person's own framing
/// (after a pinch or a pan) back to the automatic framing, without any timer.
///
/// Three rules keep the lights still and the camera alive:
/// 1. During a birth gesture the camera is **frozen**: nothing moves under the finger.
/// 2. After a birth (or any change of the automatic framing) the camera **glides** from where it
///    was to its new framing with a soft ease-in-out. Lights never move; only the camera does.
/// 3. After a pinch or a slide (one or two fingers, with inertia), the person's framing is kept,
///    then slowly returns to the whole view.
public struct CameraState: Equatable, Sendable {
    /// Framing chosen by the person, or nil when following the automatic framing.
    public var user: ViewTransform?
    /// When the camera starts drifting back to the automatic framing.
    public var releaseStart: Date = .distantFuture
    public var releaseDuration: TimeInterval = 6

    /// While set, the camera does not move at all (a birth gesture is in progress).
    public var frozen: ViewTransform?
    /// A glide from this framing to wherever the camera should be, started at `transitionStart`.
    public var transitionFrom: ViewTransform?
    public var transitionStart: Date = .distantPast
    public var transitionDuration: TimeInterval = 1.8

    /// Inertia after a one-finger slide: velocity of the view centre (world units per second)
    /// at release, decaying exponentially from `momentumStart`.
    public var momentum: SIMD2<Double> = .zero
    public var momentumStart: Date = .distantPast

    public init() {}

    /// Seconds without interaction before the camera slowly returns to the whole view.
    public static let idleDelay: TimeInterval = 20
    public static let minimumZoom = 0.5   // relative to the automatic framing
    public static let maximumZoom = 40.0
    /// Duration of the glide after a birth.
    public static let birthGlide: TimeInterval = 1.8
    /// How long a slide keeps gliding after release (time constant of the decay).
    public static let momentumTimeConstant: TimeInterval = 0.35
    /// Fastest accepted slide, in points per second.
    public static let maximumFlingSpeed: Double = 3_000

    /// Soft acceleration and deceleration (quintic "smootherstep": zero speed and zero
    /// acceleration at both ends, so the start and the stop are imperceptible).
    public static func easeInOut(_ x: Double) -> Double {
        let t = clamp(x, 0, 1)
        return t * t * t * (t * (6 * t - 15) + 10)
    }

    public func effective(fit: ViewTransform, now: Date) -> ViewTransform {
        if var frozen {
            frozen.viewSize = fit.viewSize
            return frozen
        }
        let target = settled(fit: fit, now: now)
        guard var from = transitionFrom else { return target }
        let progress = now.timeIntervalSince(transitionStart) / transitionDuration
        guard progress < 1 else { return target }
        from.viewSize = fit.viewSize
        return ViewTransform.interpolate(from, target, Self.easeInOut(progress))
    }

    /// Where the camera wants to be, ignoring freezes and glides.
    private func settled(fit: ViewTransform, now: Date) -> ViewTransform {
        guard var user else { return fit }
        user.viewSize = fit.viewSize
        if momentum != .zero, now > momentumStart {
            let tau = Self.momentumTimeConstant
            user.center += momentum * tau * (1 - exp(-now.timeIntervalSince(momentumStart) / tau))
        }
        guard now >= releaseStart else { return user }
        let t = Self.easeInOut(now.timeIntervalSince(releaseStart) / releaseDuration)
        return t >= 1 ? fit : ViewTransform.interpolate(user, fit, t)
    }

    // MARK: Birth gesture

    /// A finger lands to give birth: freeze exactly what is on screen.
    public mutating func freeze(current: ViewTransform) {
        frozen = current
    }

    /// The gesture ends (birth or not): glide from the frozen view to the new framing.
    public mutating func unfreeze(now: Date, duration: TimeInterval = CameraState.birthGlide) {
        guard let frozen else { return }
        self.frozen = nil
        glide(from: frozen, now: now, duration: duration)
    }

    /// Starts a soft glide from `current` (what is on screen now) to the camera's target.
    public mutating func glide(from current: ViewTransform, now: Date, duration: TimeInterval = CameraState.birthGlide) {
        transitionFrom = current
        transitionStart = now
        transitionDuration = max(duration, 0.01)
    }

    // MARK: Pinch, pan, double tap

    /// The person touches the camera: take the current view as theirs.
    public mutating func beginInteraction(current: ViewTransform) {
        frozen = nil
        transitionFrom = nil
        momentum = .zero
        user = current
        releaseStart = .distantFuture
    }

    /// - Parameter velocity: finger velocity at release, in view points per second (inertia).
    public mutating func endInteraction(now: Date, velocity: SIMD2<Double> = .zero) {
        releaseStart = now.addingTimeInterval(Self.idleDelay)
        releaseDuration = 6
        if let user, velocity.length > 30 {
            let speed = min(velocity.length, Self.maximumFlingSpeed)
            momentum = -(velocity / velocity.length * speed) / user.scale
            momentumStart = now
        } else {
            momentum = .zero
        }
    }

    /// Double-tap: quick, eased return to the whole view.
    public mutating func returnHome(current: ViewTransform, now: Date) {
        frozen = nil
        transitionFrom = nil
        momentum = .zero
        user = current
        releaseStart = now
        releaseDuration = 0.9
    }

    /// Applies a zoom, kept within sensible limits around the automatic framing.
    public mutating func zoom(by factor: Double, around focus: SIMD2<Double>, fit: ViewTransform) {
        guard let user else { return }
        let minimum = fit.scale * Self.minimumZoom, maximum = fit.scale * Self.maximumZoom
        let target = clamp(user.scale * factor, minimum, maximum)
        self.user = user.zoomed(by: target / user.scale, around: focus)
    }

    /// Moves the view, never so far that the constellation is lost.
    public mutating func pan(by translation: SIMD2<Double>, fit: ViewTransform) {
        guard let user else { return }
        var moved = user.panned(by: translation)
        let visibleHalf = max(fit.viewSize.x, fit.viewSize.y) / 2 / fit.scale
        let limit = 0.5 + visibleHalf
        let offset = moved.center - fit.center
        if offset.length > limit { moved.center = fit.center + offset / offset.length * limit }
        self.user = moved
    }
}
