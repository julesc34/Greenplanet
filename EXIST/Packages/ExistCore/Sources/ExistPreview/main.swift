import ExistCore
import Foundation

// exist-preview: renders a still of a synthetic constellation as SVG, with the exact same
// engine as the app. Useful to tune the art without a device.
//
//   swift run exist-preview --count 500 --days 120 --width 390 --height 844 --out out.svg
//   options: --seed N  --later-days D (render D days after the last birth)  --age-seconds S

let arguments: [String: String] = {
    var parsed: [String: String] = [:]
    var iterator = CommandLine.arguments.dropFirst().makeIterator()
    while let key = iterator.next() {
        if key.hasPrefix("--"), let value = iterator.next() { parsed[String(key.dropFirst(2))] = value }
    }
    return parsed
}()
func number(_ key: String, _ fallback: Double) -> Double { arguments[key].flatMap(Double.init) ?? fallback }

let count = Int(number("count", 300))
let days = number("days", max(7, Double(count) / 6))
let width = number("width", 390)
let height = number("height", 844)
let seed = UInt64(number("seed", 42))
let output = arguments["out"] ?? "constellation.svg"
let end = Date(timeIntervalSinceReferenceDate: 820_000_000)

let constellation = Synthetic.generate(count: count, days: days, end: end, seed: seed)
let ageSeconds = number("age-seconds", 30)
let renderDate = (constellation.lastLightAt ?? end)
    .addingTimeInterval(ageSeconds + number("later-days", 0) * 86_400)
let scene = Engine.evaluate(constellation.particles, at: renderDate, options: .widget)
let size = SIMD2(width, height)
let transform = Framing.fit(scene.positions, viewSize: size)

// Same visual rules as the app's Canvas renderer (App/Scene/ConstellationRenderer.swift).
let zoom = RenderStyle.zoomFactor(scale: transform.scale, viewSize: size)
let exposure = RenderStyle.exposure(viewPoints: scene.stars.map { transform.toView($0.position) })
var svg = """
<svg xmlns="http://www.w3.org/2000/svg" width="\(width)" height="\(height)" viewBox="0 0 \(width) \(height)">
<defs>__GRADIENTS__</defs>
<rect width="100%" height="100%" fill="#000"/>
<g style="mix-blend-mode:normal">

"""
func f(_ v: Double) -> String { String(format: "%.2f", v) }
for link in scene.links {
    let a = transform.toView(scene.stars[link.from].position)
    let b0 = transform.toView(scene.stars[link.to].position)
    let b = a + (b0 - a) * link.progress
    svg += "<line x1=\"\(f(a.x))\" y1=\"\(f(a.y))\" x2=\"\(f(b.x))\" y2=\"\(f(b.y))\" stroke=\"\(Palette.link.hex)\" stroke-opacity=\"\(f(RenderStyle.linkOpacity(link.opacity, exposure: exposure)))\" stroke-width=\"\(RenderStyle.linkWidth)\"/>\n"
}
svg += "</g><g style=\"isolation:isolate\">\n"
var gradients: [String: String] = [:]
var defs = ""
for star in scene.stars {
    let v = transform.toView(star.position)
    let core = RenderStyle.core(size: star.size, zoom: zoom, exposure: exposure)
    let halo = RenderStyle.halo(core: core, brightness: star.brightness, exposure: exposure)
    let haloOpacity = RenderStyle.haloOpacity(brightness: star.brightness, exposure: exposure)
    let hex = star.color.hex
    if gradients[hex] == nil {
        let id = "g\(gradients.count)"
        let stops = [(0.0, 1.0), (0.12, 0.55), (0.35, 0.16), (0.7, 0.03), (1.0, 0.0)]
            .map { "<stop offset=\"\($0.0)\" stop-color=\"\(hex)\" stop-opacity=\"\($0.1)\"/>" }.joined()
        gradients[hex] = id
        defs += "<radialGradient id=\"\(id)\">\(stops)</radialGradient>"
    }
    svg += "<circle cx=\"\(f(v.x))\" cy=\"\(f(v.y))\" r=\"\(f(halo))\" fill=\"url(#\(gradients[hex]!))\" opacity=\"\(f(haloOpacity))\" style=\"mix-blend-mode:plus-lighter\"/>\n"
    svg += "<circle cx=\"\(f(v.x))\" cy=\"\(f(v.y))\" r=\"\(f(core))\" fill=\"\(star.color.hex)\" opacity=\"\(f(RenderStyle.coreOpacity(brightness: star.brightness, exposure: exposure)))\" style=\"mix-blend-mode:plus-lighter\"/>\n"
}
svg += "</g></svg>\n"
svg = svg.replacingOccurrences(of: "__GRADIENTS__", with: defs)

try svg.write(toFile: output, atomically: true, encoding: .utf8)
print("exposure \(f(exposure)), \(scene.stars.count) lights, \(scene.links.count) links → \(output)")
