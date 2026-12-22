import Foundation
#if canImport(CoreGraphics)
import CoreGraphics

public typealias LoomColor = CGColor
public typealias LoomPixelImage = CGImage
public typealias LoomColorSpace = CGColorSpace
#else
public struct LoomColor: Hashable, Sendable {
    public var red: CGFloat
    public var green: CGFloat
    public var blue: CGFloat
    public var alpha: CGFloat

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> LoomColor {
        LoomColor(
            red: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: alpha
        )
    }

    public func copy(alpha: CGFloat) -> LoomColor? {
        LoomColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}

public final class LoomColorSpace: Hashable {
    public static let sRGB = LoomColorSpace(name: "kCGColorSpaceSRGB")!
    public let name: String

    public init?(name: String) { self.name = name }

    public static func == (lhs: LoomColorSpace, rhs: LoomColorSpace) -> Bool { lhs.name == rhs.name }

    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

public final class LoomPixelImage {
    public let width: Int
    public let height: Int
    public let bytesPerRow: Int
    public let pixels: [UInt8]

    public init?(width: Int, height: Int, bytesPerRow: Int, pixels: [UInt8]) {
        guard width > 0, height > 0, bytesPerRow >= width * 4, pixels.count >= bytesPerRow * height else { return nil }
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.pixels = pixels
    }
}
#endif

public extension LoomPixelImage {
    var pixelSize: CGSize { CGSize(width: CGFloat(width), height: CGFloat(height)) }
    func pointSize(scale: CGFloat) -> CGSize {
        let divisor = scale > 0 ? scale : 1
        return CGSize(width: CGFloat(width) / divisor, height: CGFloat(height) / divisor)
    }
}

public func loomChartRGB(_ hex: UInt32, _ alpha: CGFloat = 1) -> LoomColor {
    #if canImport(CoreGraphics)
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    return CGColor(
        colorSpace: space,
        components: [
            CGFloat((hex >> 16) & 0xff) / 255,
            CGFloat((hex >> 8) & 0xff) / 255,
            CGFloat(hex & 0xff) / 255,
            alpha
        ]
    ) ?? CGColor(gray: 0, alpha: 1)
    #else
    return LoomColor.rgb(hex, alpha)
    #endif
}
