import ExistCore
import SwiftUI
import UIKit

/// High-resolution stills of the constellation, drawn by the same renderer as the live scene.
@MainActor
enum ExportRenderer {
    /// A phone wallpaper (screen size, @3x) and a square image (2048 px).
    static func images(for particles: [Particle], at date: Date, wallpaperSize: CGSize) -> [UIImage] {
        [
            render(particles, at: date, size: wallpaperSize, scale: 3, padding: 0.18),
            render(particles, at: date, size: CGSize(width: 1024, height: 1024), scale: 2, padding: 0.12),
        ].compactMap { $0 }
    }

    static func render(_ particles: [Particle], at date: Date, size: CGSize, scale: CGFloat, padding: Double) -> UIImage? {
        let viewSize = SIMD2<Double>(size)
        let scene = Engine.evaluate(particles, at: date, options: .still)
        let transform = Framing.fit(scene.positions, viewSize: viewSize, padding: padding)
        let frame = RenderFrame(
            scene: scene,
            transform: transform,
            zoom: RenderStyle.zoomFactor(scale: transform.scale, viewSize: viewSize),
            exposure: RenderStyle.exposure(worldPoints: scene.positions, scale: transform.scale),
            hold: nil,
            now: date
        )
        let content = ZStack {
            Color.black
            Canvas { context, canvasSize in
                ConstellationRenderer.draw(frame, in: &context, size: canvasSize)
            }
        }
        .frame(width: size.width, height: size.height)

        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

/// The system share sheet.
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
