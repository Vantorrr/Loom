import Foundation
import XCTest
@testable import LoomGeometry

final class GPUIBitmapUploadTests: XCTestCase {
    func testOpaqueSkipFirstAndBGRAStoreWithoutRedraw() {
        XCTAssertTrue(store(bitmapInfo: LoomGPUIBitmapUpload.bgra))
        XCTAssertTrue(store(bitmapInfo: LoomGPUIBitmapUpload.opaqueSkipFirst))
        XCTAssertTrue(LoomGPUIBitmapUpload.needsOpaqueSkipCheck(bitmapInfo: LoomGPUIBitmapUpload.opaqueSkipFirst))
        XCTAssertFalse(LoomGPUIBitmapUpload.needsOpaqueSkipCheck(bitmapInfo: LoomGPUIBitmapUpload.bgra))
    }

    func testRejectedFormatsStillNeedADraw() {
        XCTAssertFalse(store(bitmapInfo: LoomGPUIBitmapUpload.alphaPremultipliedLast))
        XCTAssertFalse(store(bitmapInfo: LoomGPUIBitmapUpload.alphaPremultipliedFirst))
        XCTAssertFalse(store(bitmapInfo: LoomGPUIBitmapUpload.alphaNoneSkipLast | LoomGPUIBitmapUpload.byteOrder32Little))
        XCTAssertFalse(store(hasDecode: true))
        XCTAssertFalse(store(isMask: true))
        XCTAssertFalse(store(isSRGB: false))
        XCTAssertFalse(store(bitsPerPixel: 24))
        XCTAssertFalse(store(dataCount: 10))
        XCTAssertFalse(store(width: 9000, height: 1, bytesPerRow: 36000, dataCount: 36000))
        XCTAssertTrue(LoomGPUIBitmapUpload.mayStoreBGRA(bitsPerComponent: 8, bitsPerPixel: 32, bitmapInfo: LoomGPUIBitmapUpload.opaqueSkipFirst,
                                                        hasDecode: false, isMask: false, isSRGB: true, width: 8, height: 4, bytesPerRow: 32,
                                                        maximumSide: 8192, maximumPixels: 33_554_432))
        XCTAssertFalse(LoomGPUIBitmapUpload.mayStoreBGRA(bitsPerComponent: 8, bitsPerPixel: 32, bitmapInfo: LoomGPUIBitmapUpload.bgra,
                                                         hasDecode: false, isMask: false, isSRGB: false, width: 8, height: 4, bytesPerRow: 32,
                                                         maximumSide: 8192, maximumPixels: 33_554_432))
    }

    func testSkipChannelMustBeOpaqueBeforeUpload() {
        var opaque = Data(count: 16)
        for index in stride(from: 3, to: 16, by: 4) { opaque[index] = 255 }
        XCTAssertTrue(LoomGPUIBitmapUpload.skipChannelIsOpaque(opaque, width: 2, height: 2, bytesPerRow: 8))
        opaque[7] = 254
        XCTAssertFalse(LoomGPUIBitmapUpload.skipChannelIsOpaque(opaque, width: 2, height: 2, bytesPerRow: 8))
        XCTAssertFalse(LoomGPUIBitmapUpload.skipChannelIsOpaque(Data(count: 4), width: 2, height: 2, bytesPerRow: 8))
    }

    func testPaddedRowsIgnoreThePadBytes() {
        var pixels = Data(count: 16)
        for index in [3, 7, 11, 15] { pixels[index] = 255 }
        pixels[8] = 1
        XCTAssertTrue(LoomGPUIBitmapUpload.skipChannelIsOpaque(pixels, width: 1, height: 2, bytesPerRow: 8))
    }

    private func store(bitsPerComponent: Int = 8, bitsPerPixel: Int = 32, bitmapInfo: UInt32 = LoomGPUIBitmapUpload.bgra,
                       hasDecode: Bool = false, isMask: Bool = false, isSRGB: Bool = true, width: Int = 8, height: Int = 4,
                       bytesPerRow: Int = 32, dataCount: Int = 128) -> Bool {
        LoomGPUIBitmapUpload.storesBGRA(bitsPerComponent: bitsPerComponent, bitsPerPixel: bitsPerPixel, bitmapInfo: bitmapInfo,
                                        hasDecode: hasDecode, isMask: isMask, isSRGB: isSRGB, width: width, height: height,
                                        bytesPerRow: bytesPerRow, dataCount: dataCount, maximumSide: 8192, maximumPixels: 33_554_432)
    }
}
