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

        // 3. The light being called under the finger.
        if let hold = frame.hold {
            drawHold(hold, now: frame.now, glow: &glow, in: &context)
        }
    }

    /// The light being called. A fingertip hides ~20 pt around the touch point, so the visible
    /// signal lives *around* the finger: a wide aura, a ring of light slowly gathering inwards
    /// (never smaller than the fingertip) and a few motes spiralling towards the point.
    /// The point itself (where the light will be born) never moves.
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

        // 2. Gathering ring: contracts from 84 pt to 42 pt (always outside the fingertip), brightens; flashes once when ready.
        let ring = 84 - 42 * eased
        context.opacity = min(1, (0.12 + 0.4 * eased) * fadeIn + 0.4 * pulse)
        context.stroke(
            Path(ellipseIn: CGRect(x: v.x - ring, y: v.y - ring, width: 2 * ring, height: 2 * ring)),
            with: .color(warm), lineWidth: 0.7
        )

        // 3. Motes spiralling in.
        let count = 7
        for index in 0..<count {
            var phase = elapsed * 0.55 + Double(index) / Double(count)
            phase -= phase.rounded(.down)
            let radius = 42 + 64 * (1 - phase)
            let angle = Double(index) * 2 * .pi / Double(count) + elapsed * 0.9 + phase * 1.2
            let p = SIMD2(v.x + cos(angle) * radius, v.y + sin(angle) * radius)
            context.opacity = sin(.pi * phase) * (0.25 + 0.5 * eased) * fadeIn
            context.fill(Path(ellipseIn: CGRect(x: p.x - 1.2, y: p.y - 1.2, width: 2.4, height: 2.4)), with: .color(warm))
        }

        // 4. Past the threshold, a tiny core at the exact birth point (seen as the finger lifts).
        if ready {
            let core = 0.8 + 1.4 * eased
            context.opacity = smoothstep(minimum, minimum + 0.4, elapsed)
            context.fill(Path(ellipseIn: CGRect(x: v.x - core, y: v.y - core, width: 2 * core, height: 2 * core)), with: .color(warm))
        }
        context.opacity = 1
    }
}
