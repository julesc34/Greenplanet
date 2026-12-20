import Foundation

/// Maps world space to view space (points). y points down in both.
public struct ViewTransform: Sendable, Equatable {
    /// World point shown at the centre of the view.
    public var center: SIMD2<Double>
    /// View points per world unit.
    public var scale: Double
    /// View size in points.
    public var viewSize: SIMD2<Double>

    public init(center: SIMD2<Double>, scale: Double, viewSize: SIMD2<Double>) {
        self.center = center
        self.scale = scale
        self.viewSize = viewSize
    }

    public func toView(_ world: SIMD2<Double>) -> SIMD2<Double> {
        viewSize / 2 + (world - center) * scale
    }

    public func toWorld(_ view: SIMD2<Double>) -> SIMD2<Double> {
        center + (view - viewSize / 2) / scale
    }

    /// Zooms by `factor` keeping the world point under `focus` (view space) fixed.
    public func zoomed(by factor: Double, around focus: SIMD2<Double>) -> ViewTransform {
        let anchor = toWorld(focus)
        var result = self
        result.scale = scale * factor
        result.center = anchor - (focus - viewSize / 2) / result.scale
        return result
    }

    /// Moves the content by a view-space translation.
    public func panned(by translation: SIMD2<Double>) -> ViewTransform {
        var result = self
        result.center = center - translation / scale
        return result
    }

    /// Interpolates centre linearly and scale geometrically (zooms feel even).
    public static func interpolate(_ a: ViewTransform, _ b: ViewTransform, _ t: Double) -> ViewTransform {
        let t = clamp(t, 0, 1)
        if t == 0 { return ViewTransform(center: a.center, scale: a.scale, viewSize: b.viewSize) }
        if t == 1 { return b }
        let scale = exp(lerp(log(a.scale), log(b.scale), t))
        return ViewTransform(center: a.center + (b.center - a.center) * t, scale: scale, viewSize: b.viewSize)
    }
}

public enum Framing {
    /// A transform that shows `points` (world space) inside a view of `viewSize`.
    ///
    /// - Parameters:
    ///   - padding: share of the view kept empty on each side.
    ///   - minimumHalfExtent: never zoom closer than this (world units), so one lonely light
    ///     floats in a large void instead of filling the screen.
    ///   - coreFraction: < 1 frames only the densest share of the lights (small widgets).
    public static func fit(
        _ points: [SIMD2<Double>],
        viewSize: SIMD2<Double>,
        padding: Double = 0.14,
        minimumHalfExtent: Double = 0.32,
        coreFraction: Double = 1
    ) -> ViewTransform {
        let size = SIMD2(max(viewSize.x, 1), max(viewSize.y, 1))
        guard !points.isEmpty else {
            let scale = min(size.x, size.y) * (1 - 2 * padding) / (2 * minimumHalfExtent)
            return ViewTransform(center: .zero, scale: scale, viewSize: size)
        }

        var selected = points
        if coreFraction < 1, points.count > 4 {
            let centroid = points.reduce(SIMD2<Double>.zero, +) / Double(points.count)
            let sorted = points.sorted { $0.distance(to: centroid) < $1.distance(to: centroid) }
            let keep = max(3, Int((Double(points.count) * coreFraction).rounded(.up)))
            selected = Array(sorted.prefix(keep))
        }

        var minPoint = selected[0], maxPoint = selected[0]
        for p in selected {
            minPoint = SIMD2(min(minPoint.x, p.x), min(minPoint.y, p.y))
            maxPoint = SIMD2(max(maxPoint.x, p.x), max(maxPoint.y, p.y))
        }
        let center = (minPoint + maxPoint) / 2
        let half = SIMD2(
            max((maxPoint.x - minPoint.x) / 2, minimumHalfExtent),
            max((maxPoint.y - minPoint.y) / 2, minimumHalfExtent)
        )
        let available = size * (1 - 2 * padding)
        let scale = min(available.x / (2 * half.x), available.y / (2 * half.y))
        return ViewTransform(center: center, scale: scale, viewSize: size)
    }
}
