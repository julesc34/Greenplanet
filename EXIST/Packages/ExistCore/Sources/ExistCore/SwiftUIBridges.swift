// Small bridges between the core's types and SwiftUI / CoreGraphics.
// Compiled only on Apple platforms (the core itself builds and tests on Linux too).
#if canImport(SwiftUI)
import CoreGraphics
import SwiftUI

extension Color {
    public init(_ rgb: RGB) {
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1)
    }
}

extension SIMD2 where Scalar == Double {
    public init(_ point: CGPoint) {
        self.init(Double(point.x), Double(point.y))
    }

    public init(_ size: CGSize) {
        self.init(Double(size.width), Double(size.height))
    }

    public var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}
#endif
