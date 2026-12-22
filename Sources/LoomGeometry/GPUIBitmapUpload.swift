import Foundation

public enum LoomGPUIBitmapUpload {
    public static let alphaNone: UInt32 = 0
    public static let alphaPremultipliedLast: UInt32 = 1
    public static let alphaPremultipliedFirst: UInt32 = 2
    public static let alphaNoneSkipLast: UInt32 = 5
    public static let alphaNoneSkipFirst: UInt32 = 6
    public static let byteOrderMask: UInt32 = 0x7000
    public static let byteOrder32Little: UInt32 = 2 << 12
    public static let bgra: UInt32 = alphaPremultipliedFirst | byteOrder32Little
    public static let opaqueSkipFirst: UInt32 = alphaNoneSkipFirst | byteOrder32Little
    public static let alphaMask: UInt32 = 0x1F

    public static func mayStoreBGRA(bitsPerComponent: Int, bitsPerPixel: Int, bitmapInfo: UInt32, hasDecode: Bool, isMask: Bool,
                                    isSRGB: Bool, width: Int, height: Int, bytesPerRow: Int,
                                    maximumSide: Int, maximumPixels: Int) -> Bool {
        guard bitsPerComponent == 8, bitsPerPixel == 32, !hasDecode, !isMask, isSRGB else { return false }
        guard width > 0, height > 0, max(width, height) <= maximumSide, width * height <= maximumPixels else { return false }
        guard bytesPerRow >= width * 4 else { return false }
        return bitmapInfo == bgra || bitmapInfo == opaqueSkipFirst
    }

    public static func storesBGRA(bitsPerComponent: Int, bitsPerPixel: Int, bitmapInfo: UInt32, hasDecode: Bool, isMask: Bool,
                                  isSRGB: Bool, width: Int, height: Int, bytesPerRow: Int, dataCount: Int,
                                  maximumSide: Int, maximumPixels: Int) -> Bool {
        mayStoreBGRA(bitsPerComponent: bitsPerComponent, bitsPerPixel: bitsPerPixel, bitmapInfo: bitmapInfo, hasDecode: hasDecode,
                     isMask: isMask, isSRGB: isSRGB, width: width, height: height, bytesPerRow: bytesPerRow,
                     maximumSide: maximumSide, maximumPixels: maximumPixels) && dataCount == bytesPerRow * height
    }

    public static func needsOpaqueSkipCheck(bitmapInfo: UInt32) -> Bool {
        bitmapInfo == opaqueSkipFirst
    }

    public static func skipChannelIsOpaque(_ data: Data, width: Int, height: Int, bytesPerRow: Int) -> Bool {
        guard width > 0, height > 0, bytesPerRow >= width * 4, data.count >= bytesPerRow * height else { return false }
        for row in 0 ..< height {
            var at = data.startIndex + row * bytesPerRow + 3
            let end = data.startIndex + row * bytesPerRow + width * 4
            while at < end {
                if data[at] != 255 { return false }
                at += 4
            }
        }
        return true
    }
}
