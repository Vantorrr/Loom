import AppKit
import LoomCore

extension LoomLinearGray {
    static func image(_ image: CGImage) -> CGImage {
        guard let bitmap = LoomBitmap(width: image.width, height: image.height, space: LoomRasterSpace.sRGB) else { return image }
        bitmap.context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let drawn = bitmap.makeImage(), let source = drawn.dataProvider?.data else { return image }
        var bytes = [UInt8](source as Data)
        let row = drawn.bytesPerRow
        guard convert(&bytes, width: drawn.width, height: drawn.height, row: row) else { return image }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return image }
        return CGImage(width: drawn.width, height: drawn.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: LoomRasterSpace.sRGB,
                       bitmapInfo: CGBitmapInfo(rawValue: LoomBitmap.bgra), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) ?? image
    }
}
