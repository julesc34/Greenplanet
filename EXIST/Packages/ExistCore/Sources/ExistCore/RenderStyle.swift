import Foundation

/// Visual rules shared by every renderer (app Canvas, widget, export, preview tool),
/// so they all look the same.
public enum RenderStyle {
    /// Base radius of a light's core, in points, for `size == 1`.
    public static let coreRadius: Double = 1.1
    /// Halo radius relative to the core.
    public static let haloRatio: Double = 9
    /// Stroke width of connections, in points.
    public static let linkWidth: Double = 0.5

    /// Adaptive exposure: the denser the constellation on screen, the softer each light,
    /// so 5 000 lights never melt into a white blob.
    ///
    /// - Parameters:
    ///   - starCount: lights visible.
    ///   - coveredArea: area (pt²) of the screen region they cover.
    public static func exposure(starCount: Int, coveredArea: Double) -> Double {
        guard starCount > 1 else { return 1 }
        let perStar = max(coveredArea, 1) / Double(starCount)
        return clamp((perStar / 160).squareRoot(), 0.12, 1)
    }

    /// Exposure for a set of view-space points.
    public static func exposure(viewPoints: [SIMD2<Double>]) -> Double {
        exposure(worldPoints: viewPoints, scale: 1)
    }

    /// Exposure for world-space points displayed at `scale` (points per world unit).
    /// Zooming in spreads the lights, so each one may shine more.
    public static func exposure(worldPoints: [SIMD2<Double>], scale: Double) -> Double {
        guard let first = worldPoints.first else { return 1 }
        var minPoint = first, maxPoint = first
        for p in worldPoints {
            minPoint = SIMD2(min(minPoint.x, p.x), min(minPoint.y, p.y))
            maxPoint = SIMD2(max(maxPoint.x, p.x), max(maxPoint.y, p.y))
        }
        let extent = SIMD2(max((maxPoint.x - minPoint.x) * scale, 40), max((maxPoint.y - minPoint.y) * scale, 40))
        // The bounding box overestimates a round cloud's area: ~π/4 of it is really covered.
        return exposure(starCount: worldPoints.count, coveredArea: extent.x * extent.y * 0.785)
    }

    /// Lights grow a little when zooming in, much less than the zoom itself.
    public static func zoomFactor(scale: Double, viewSize: SIMD2<Double>) -> Double {
        let reference = min(viewSize.x, viewSize.y) * 0.8
        return clamp(pow(scale / max(reference, 1), 0.3), 0.7, 2.4)
    }

    public static func core(size: Double, zoom: Double, exposure: Double) -> Double {
        size * coreRadius * zoom * (0.65 + 0.35 * exposure)
    }

    public static func halo(core: Double, brightness: Double, exposure: Double) -> Double {
        core * haloRatio * (0.6 + 0.4 * min(brightness, 1.5)) * (0.4 + 0.6 * exposure)
    }

    public static func haloOpacity(brightness: Double, exposure: Double) -> Double {
        clamp(brightness * 0.5 * (0.25 + 0.75 * exposure), 0, 1)
    }

    public static func coreOpacity(brightness: Double, exposure: Double) -> Double {
        clamp(brightness * (0.55 + 0.45 * exposure), 0, 1)
    }

    public static func linkOpacity(_ opacity: Double, exposure: Double) -> Double {
        clamp(opacity * (0.45 + 0.55 * exposure), 0, 1)
    }
}
