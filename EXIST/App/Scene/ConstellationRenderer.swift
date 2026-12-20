import ExistCore
import SwiftUI

/// A soft white radial glow, generated once, tinted per light at draw time.
/// Drawing a pre-rendered sprite is far cheaper than blurring every light every frame.
enum GlowSprite {
    nonisolated(unsafe) static let cgImage: CGImage = make(size: 128)

    /// Same falloff as the preview tool (exist-preview) and the widget.
    static let stops: [(location: CGFloat, alpha: CGFloat)] = [
        (0, 1), (0.12, 0.55), (0.35, 0.16), (0.7, 0.03), (1, 0),
    ]

    private static func make(size: Int) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let colors = stops.map { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: $0.alpha) } as CFArray
        let locations = stops.map(\.location)
        let gradient = CGGradient(colorsSpace: space, colors: colors, locations: locations)!
        let center = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: CGFloat(size) / 2, options: [])
        return context.makeImage()!
    }

    static var image: Image {
        Image(decorative: cgImage, scale: 1).renderingMode(.template)
    }
}

/// Draws a `RenderFrame` into a SwiftUI `Canvas`. Used by the live scene and the export.
enum ConstellationRenderer {
    private static let linkBuckets = 8
    private static let maxLinkOpacity = 0.35

    static func draw(_ frame: RenderFrame, in context: inout GraphicsContext, size: CGSize) {
        let stars = frame.scene.stars
        let transform = frame.transform
        let exposure = frame.exposure
        let bounds = CGRect(origin: .zero, size: size)
        context.blendMode = .plusLighter

        // 1. Connections, grouped by opacity so thousands of lines cost a few strokes.
        let linkColor = Color(Palette.link)
        var buckets = Array(repeating: Path(), count: linkBuckets)
        for link in frame.scene.links {
            let a = transform.toView(stars[link.from].position)
            let end = transform.toView(stars[link.to].position)
            let opacity = RenderStyle.linkOpacity(link.opacity, exposure: exposure)
            if link.progress < 1 {
                // A newborn's line traces itself: drawn on its own.
                let b = a + (end - a) * link.progress
                var path = Path()
                path.move(to: a.cgPoint)
                path.addLine(to: b.cgPoint)
                context.stroke(path, with: .color(linkColor.opacity(opacity)), lineWidth: RenderStyle.linkWidth)
                continue
            }
            let segment = CGRect(x: min(a.x, end.x), y: min(a.y, end.y), width: abs(a.x - end.x), height: abs(a.y - end.y))
            guard segment.insetBy(dx: -1, dy: -1).intersects(bounds) else { continue }
            let index = min(linkBuckets - 1, Int(opacity / maxLinkOpacity * Double(linkBuckets)))
            buckets[index].move(to: a.cgPoint)
            buckets[index].addLine(to: end.cgPoint)
        }
        for index in 0..<linkBuckets where !buckets[index].isEmpty {
            let opacity = (Double(index) + 0.5) / Double(linkBuckets) * maxLinkOpacity
            context.stroke(buckets[index], with: .color(linkColor.opacity(opacity)), lineWidth: RenderStyle.linkWidth)
        }

        // 2. Lights: tinted glow sprite + small bright core.
        var glow = context.resolve(GlowSprite.image)
        for star in stars where star.brightness > 0.001 {
            let v = transform.toView(star.position)
            let core = RenderStyle.core(size: star.size, zoom: frame.zoom, exposure: exposure)
            let halo = RenderStyle.halo(core: core, brightness: star.brightness, exposure: exposure)
            guard bounds.insetBy(dx: -halo, dy: -halo).contains(v.cgPoint) else { continue }
            let color = Color(star.color)
            if halo >= 2.5 {
                glow.shading = .color(color)
                context.opacity = RenderStyle.haloOpacity(brightness: star.brightness, exposure: exposure)
                context.draw(glow, in: CGRect(x: v.x - halo, y: v.y - halo, width: 2 * halo, height: 2 * halo))
            }
            context.opacity = RenderStyle.coreOpacity(brightness: star.brightness, exposure: exposure)
            context.fill(Path(ellipseIn: CGRect(x: v.x - core, y: v.y - core, width: 2 * core, height: 2 * core)), with: .color(color))
        }
        context.opacity = 1

        // 3. Birth shockwaves: they leave each newborn light and follow it while the camera glides.
        if frame.birthWaves {
            for star in stars where star.age < birthWaveDuration {
                let t = star.age / birthWaveDuration
                let w = 1 - pow(1 - t, 3) // fast, then slowing down
                drawWave(
                    at: transform.toView(star.position),
                    radius: 16 + (110 + 170 * star.intensity) * w,
                    thickness: 6 + 22 * (1 - w),
                    opacity: pow(1 - t, 2) * (0.3 + 0.45 * star.intensity),
                    color: Color(star.color), in: &context
                )
            }
            context.opacity = 1
        }

        // 4. The light being called under the finger.
        if let hold = frame.hold {
            drawHold(hold, now: frame.now, glow: &glow, in: &context)
        }
    }

    /// A soft, thick ring of light: a shockwave.
    static func drawWave(at center: SIMD2<Double>, radius: Double, thickness: Double, opacity: Double, color: Color, in context: inout GraphicsContext) {
        guard opacity > 0.003, radius > 0 else { return }
        let outer = radius + thickness
        let inner = max(0, radius - thickness)
        context.opacity = 1
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - outer, y: center.y - outer, width: 2 * outer, height: 2 * outer)),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: color.opacity(0), location: 0),
                    .init(color: color.opacity(opacity), location: 0.5),
                    .init(color: color.opacity(0), location: 1),
                ]),
                center: center.cgPoint, startRadius: inner, endRadius: outer
            )
        )
    }

    /// Duration of the shockwave that leaves a newborn light.
    static let birthWaveDuration: TimeInterval = 2.6

    /// Hold shockwaves: waves per second at the start and at full charge (two waves in flight,
    /// each takes 1 / rate seconds to spread out). Slow and calm, quickening only a little.
    static let holdWaveRate: (start: Double, full: Double) = (0.4, 0.8)

    /// Progress of the hold shockwaves after `elapsed` seconds: the integral of a rate that rises
    /// with the charge, so the waves quicken smoothly and never jump or slow down.
    static func holdWavePhase(elapsed: Double) -> Double {
        let maximum = Engine.Tuning.maximumHold
        let span = min(elapsed, maximum)
        let steps = 24
        var charged = 0.0
        for i in 0..<steps {   // midpoint rule over [0, span]
            let t = (Double(i) + 0.5) / Double(steps) * span
            let p = smoothstep(0, maximum, t)
            charged += (1 - pow(1 - p, 2)) * span / Double(steps)
        }
        let a = holdWaveRate.start, b = holdWaveRate.full - holdWaveRate.start
        return a * elapsed + b * (charged + max(0, elapsed - maximum))
    }

    /// The light being called. A fingertip hides ~20 pt around the touch point, so the visible
    /// signal lives *around* the finger: a wide aura and slow shockwaves leaving the finger,
    /// brighter as the light charges. Nothing orbits; the point itself never moves.
    /// Same drawing as the web mock-up (Maquette/index.html, drawHold).
    private static func drawHold(_ hold: HoldState, now: Date, glow: inout GraphicsContext.ResolvedImage, in context: inout GraphicsContext) {
        let minimum = Engine.Tuning.minimumHold
        let elapsed = max(0, now.timeIntervalSince(hold.start))
        let progress = smoothstep(0, Engine.Tuning.maximumHold, elapsed)
        let eased = 1 - pow(1 - progress, 2)
        let ready = elapsed >= minimum
        let pulse = ready ? exp(-(elapsed - minimum) / 0.35) : 0   // "the light is ready"
        let fadeIn = smoothstep(0, 0.25, elapsed)
        let v = hold.viewPoint
        let warm = Color(.sRGB, red: 1, green: 0.95, blue: 0.88, opacity: 1)

        // 1. Aura, wider than the fingertip.
        let aura = 46 + 64 * eased
        glow.shading = .color(warm)
        context.opacity = (0.10 + 0.28 * eased + 0.25 * pulse) * fadeIn
        context.draw(glow, in: CGRect(x: v.x - aura, y: v.y - aura, width: 2 * aura, height: 2 * aura))

        // 2. Shockwaves: thick, soft, slow waves leaving the finger, a little more often and
        //    brighter as the light charges. They start outside the fingertip.
        let wavePhase = holdWavePhase(elapsed: elapsed)
        for index in 0..<2 {
            var w = wavePhase + Double(index) / 2
            w -= w.rounded(.down)
            drawWave(
                at: v, radius: 30 + 110 * w, thickness: 10 + 16 * eased,
                opacity: min(1, pow(1 - w, 1.5) * (0.18 + 0.5 * eased) * fadeIn + 0.35 * pulse * (1 - w)),
                color: warm, in: &context
            )
        }

        // 3. Past the threshold, a tiny core at the exact birth point (seen as the finger lifts).
        if ready {
            let core = 0.8 + 1.4 * eased
            context.opacity = smoothstep(minimum, minimum + 0.4, elapsed)
            context.fill(Path(ellipseIn: CGRect(x: v.x - core, y: v.y - core, width: 2 * core, height: 2 * core)), with: .color(warm))
        }
        context.opacity = 1
    }
}
