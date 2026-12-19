import Foundation

/// The camera is a pure function of time too: it blends the person's own framing
/// (after a pinch or a pan) back to the automatic framing, without any timer.
public struct CameraState: Equatable, Sendable {
    /// Framing chosen by the person, or nil when following the automatic framing.
    public var user: ViewTransform?
    /// When the camera starts drifting back to the automatic framing.
    public var releaseStart: Date = .distantFuture
    public var releaseDuration: TimeInterval = 6

    public init() {}

    /// Seconds without interaction before the camera slowly returns to the whole view.
    public static let idleDelay: TimeInterval = 20
    public static let minimumZoom = 0.5   // relative to the automatic framing
    public static let maximumZoom = 40.0

    public func effective(fit: ViewTransform, now: Date) -> ViewTransform {
        guard var user else { return fit }
        user.viewSize = fit.viewSize
        guard now >= releaseStart else { return user }
        let t = smoothstep(0, releaseDuration, now.timeIntervalSince(releaseStart))
        return t >= 1 ? fit : ViewTransform.interpolate(user, fit, t)
    }

    /// The person touches the camera: freeze the current view as theirs.
    public mutating func beginInteraction(current: ViewTransform) {
        user = current
        releaseStart = .distantFuture
    }

    public mutating func endInteraction(now: Date) {
        releaseStart = now.addingTimeInterval(Self.idleDelay)
        releaseDuration = 6
    }

    /// Double-tap: quick, animated return to the whole view.
    public mutating func returnHome(current: ViewTransform, now: Date) {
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

    public mutating func pan(by translation: SIMD2<Double>) {
        guard let user else { return }
        var moved = user.panned(by: translation)
        // Elastic-ish limit: never wander far outside the world disk.
        let limit = 1.4
        if moved.center.length > limit { moved.center = moved.center / moved.center.length * limit }
        self.user = moved
    }
}
