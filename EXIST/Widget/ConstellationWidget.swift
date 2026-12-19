import ExistCore
import SwiftUI
import WidgetKit

@main
struct ExistWidgetBundle: WidgetBundle {
    var body: some Widget {
        ConstellationWidget()
    }
}

struct ConstellationWidget: Widget {
    static let kind = "ExistConstellation"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ConstellationProvider()) { entry in
            ConstellationWidgetView(entry: entry)
        }
        .configurationDisplayName("EXIST")
        .description("Ta constellation, vivante.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - Timeline

struct ConstellationEntry: TimelineEntry {
    let date: Date
    let particles: [Particle]
}

/// A widget never animates continuously: it shows a sequence of snapshots.
/// Each entry is the constellation computed by the same deterministic engine at that
/// instant, so over the day it slowly turns, exactly like in the app.
struct ConstellationProvider: TimelineProvider {
    static let step: TimeInterval = 30 * 60
    static let entryCount = 24 // 12 hours

    func placeholder(in context: Context) -> ConstellationEntry {
        ConstellationEntry(date: .now, particles: Synthetic.generate(count: 60, days: 40, end: .now, seed: 7).particles)
    }

    func getSnapshot(in context: Context, completion: @escaping (ConstellationEntry) -> Void) {
        let particles = Self.loadParticles()
        if context.isPreview, particles.isEmpty {
            // Widget gallery: show what it can become.
            completion(placeholder(in: context))
        } else {
            completion(ConstellationEntry(date: .now, particles: particles))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ConstellationEntry>) -> Void) {
        let particles = Self.loadParticles()
        let now = Date()
        let entries = (0..<Self.entryCount).map { index in
            ConstellationEntry(date: now.addingTimeInterval(Double(index) * Self.step), particles: particles)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    /// The widget reads only the light snapshot written by the app (memory budget).
    static func loadParticles() -> [Particle] {
        ConstellationStore.loadSnapshot(directory: SharedContainer.directory())?.particles ?? []
    }
}

// MARK: - View

struct ConstellationWidgetView: View {
    let entry: ConstellationEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var isAccessory: Bool {
        family == .accessoryCircular || family == .accessoryRectangular
    }

    var body: some View {
        GeometryReader { geometry in
            if entry.particles.isEmpty {
                emptyState(size: geometry.size)
            } else {
                constellation(size: geometry.size)
            }
        }
        .containerBackground(for: .widget) {
            if isAccessory { Color.clear } else { Color.black }
        }
        .widgetURL(URL(string: "exist://constellation"))
    }

    // MARK: Layout per family

    private struct FamilyLayout {
        var maxStars: Int
        var coreFraction: Double
        var padding: Double
        var halos: Bool
        var sizeFactor: Double
    }

    private var layout: FamilyLayout {
        switch family {
        case .systemSmall: FamilyLayout(maxStars: 250, coreFraction: 0.75, padding: 0.1, halos: true, sizeFactor: 0.9)
        case .systemMedium: FamilyLayout(maxStars: 250, coreFraction: 1, padding: 0.08, halos: true, sizeFactor: 0.9)
        case .accessoryCircular: FamilyLayout(maxStars: 40, coreFraction: 0.8, padding: 0.14, halos: false, sizeFactor: 1.3)
        case .accessoryRectangular: FamilyLayout(maxStars: 80, coreFraction: 1, padding: 0.08, halos: false, sizeFactor: 1.1)
        default: FamilyLayout(maxStars: 250, coreFraction: 1, padding: 0.1, halos: true, sizeFactor: 1)
        }
    }

    /// For tiny families keep the most intense lights only.
    private var selectedParticles: [Particle] {
        guard entry.particles.count > layout.maxStars else { return entry.particles }
        return entry.particles
            .sorted { $0.intensity > $1.intensity }
            .prefix(layout.maxStars)
            .sorted { $0.createdAt < $1.createdAt }
    }

    // MARK: Drawing

    @ViewBuilder
    private func constellation(size: CGSize) -> some View {
        let layout = self.layout
        let viewSize = SIMD2(Double(size.width), Double(size.height))
        let scene = Engine.evaluate(selectedParticles, at: entry.date, options: .widget)
        let transform = Framing.fit(
            scene.positions, viewSize: viewSize, padding: layout.padding,
            minimumHalfExtent: 0.25, coreFraction: layout.coreFraction
        )
        let zoom = RenderStyle.zoomFactor(scale: transform.scale, viewSize: viewSize) * layout.sizeFactor
        let exposure = RenderStyle.exposure(worldPoints: scene.positions, scale: transform.scale)
        let fullColor = renderingMode == .fullColor

        ZStack {
            linksPath(scene: scene, transform: transform)
                .stroke(
                    (fullColor ? Color(Palette.link) : .white).opacity(linkOpacity(scene: scene, exposure: exposure)),
                    lineWidth: RenderStyle.linkWidth
                )

            // Stable identities: when a new light appears, WidgetKit fades it in.
            ForEach(scene.stars) { star in
                WidgetStar(
                    color: fullColor ? Color(star.color) : .white,
                    core: RenderStyle.core(size: star.size, zoom: zoom, exposure: exposure),
                    halo: layout.halos ? RenderStyle.halo(
                        core: RenderStyle.core(size: star.size, zoom: zoom, exposure: exposure),
                        brightness: star.brightness, exposure: exposure
                    ) : 0,
                    haloOpacity: RenderStyle.haloOpacity(brightness: star.brightness, exposure: exposure),
                    coreOpacity: isAccessory ? 1 : RenderStyle.coreOpacity(brightness: star.brightness, exposure: exposure),
                    additive: fullColor
                )
                .position(transform.toView(star.position).cgPoint)
                .transition(.opacity)
            }
        }
        .compositingGroup()
        .widgetAccentable()
    }

    private func linksPath(scene: ConstellationScene, transform: ViewTransform) -> Path {
        var path = Path()
        for link in scene.links {
            path.move(to: transform.toView(scene.stars[link.from].position).cgPoint)
            path.addLine(to: transform.toView(scene.stars[link.to].position).cgPoint)
        }
        return path
    }

    private func linkOpacity(scene: ConstellationScene, exposure: Double) -> Double {
        guard !scene.links.isEmpty else { return 0 }
        let mean = scene.links.map(\.opacity).reduce(0, +) / Double(scene.links.count)
        return RenderStyle.linkOpacity(mean, exposure: exposure) * (isAccessory ? 1.6 : 1)
    }

    /// No light yet: a single faint point that breathes from one entry to the next.
    private func emptyState(size: CGSize) -> some View {
        let phase = sin(entry.date.timeIntervalSinceReferenceDate / ConstellationProvider.step * .pi)
        return Circle()
            .fill(.white)
            .frame(width: 3, height: 3)
            .opacity(0.25 + 0.15 * (phase + 1) / 2)
            .position(x: size.width / 2, y: size.height / 2)
            .widgetAccentable()
    }
}

/// One light: a radial glow and a small core.
private struct WidgetStar: View {
    let color: Color
    let core: Double
    let halo: Double
    let haloOpacity: Double
    let coreOpacity: Double
    let additive: Bool

    var body: some View {
        ZStack {
            if halo > 2 {
                Circle()
                    .fill(RadialGradient(
                        stops: [
                            .init(color: color, location: 0),
                            .init(color: color.opacity(0.55), location: 0.12),
                            .init(color: color.opacity(0.16), location: 0.35),
                            .init(color: color.opacity(0.03), location: 0.7),
                            .init(color: color.opacity(0), location: 1),
                        ],
                        center: .center, startRadius: 0, endRadius: halo
                    ))
                    .frame(width: 2 * halo, height: 2 * halo)
                    .opacity(haloOpacity)
            }
            Circle()
                .fill(color)
                .frame(width: 2 * core, height: 2 * core)
                .opacity(coreOpacity)
        }
        .blendMode(additive ? .plusLighter : .normal)
    }
}

// MARK: - Xcode previews

#Preview("Petit", as: .systemSmall) {
    ConstellationWidget()
} timeline: {
    let demo = Synthetic.generate(count: 120, days: 60, end: .now, seed: 3).particles
    ConstellationEntry(date: .now, particles: demo)
    ConstellationEntry(date: .now.addingTimeInterval(6 * 3_600), particles: demo)
}

#Preview("Grand", as: .systemLarge) {
    ConstellationWidget()
} timeline: {
    ConstellationEntry(date: .now, particles: Synthetic.generate(count: 400, days: 120, end: .now, seed: 5).particles)
}

#Preview("Vide", as: .systemSmall) {
    ConstellationWidget()
} timeline: {
    ConstellationEntry(date: .now, particles: [])
}
