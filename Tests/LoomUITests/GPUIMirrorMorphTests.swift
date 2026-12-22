#if DEBUG && os(macOS)
import AppKit
import XCTest
@testable import LoomUI

final class GPUIMirrorMorphTests: XCTestCase {
    private var root = CALayer()
    private var mirror = GPUIMirror()
    private var sink = GPUIRecordingSink()

    override func setUp() {
        root = CALayer()
        root.isGeometryFlipped = true
        root.frame = CGRect(x: 0, y: 0, width: 200, height: 120)
        mirror = GPUIMirror()
        mirror.hook = nil
        sink = GPUIRecordingSink()
    }

    @discardableResult
    private func record() -> (natives: [CGRect], animates: Bool) {
        mirror.frame(root: root, size: root.bounds.size, scale: 2, time: 1, sink: sink)
    }

    private func photo(_ width: Int, _ height: Int, skip: UInt8 = 255) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: LoomRasterSpace.sRGB,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        guard skip != 255, let data = image.dataProvider?.data else { return image }
        var pixels = [UInt8](data as Data)
        pixels[3] = skip
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try XCTUnwrap(CGDataProvider(data: Data(pixels) as CFData))
        return try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                     space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                     provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
    }

    func testOpaqueSkipFirstPhotosUploadTheSamePixelsAsADraw() throws {
        let source = try photo(16, 8)
        let layer = CALayer()
        layer.delegate = LoomActionlessDelegate.shared
        layer.frame = CGRect(x: 0, y: 0, width: 40, height: 40)
        layer.contents = source
        root.addSublayer(layer)
        record()
        let upload = try XCTUnwrap(sink.uploads.first)
        XCTAssertEqual([upload.width, upload.height], [source.width, source.height])
        let drawn = try XCTUnwrap(CGContext(data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: source.width * 4,
                                            space: LoomRasterSpace.sRGB, bitmapInfo: LoomBitmap.bgra))
        drawn.interpolationQuality = .none
        drawn.setBlendMode(.copy)
        drawn.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        let expected = [UInt8](try XCTUnwrap(drawn.makeImage()?.dataProvider?.data as Data?))
        let pixels = [UInt8](upload.bgra)
        let rows = (0 ..< upload.height).flatMap { pixels[($0 * upload.bytesPerRow) ..< ($0 * upload.bytesPerRow + upload.width * 4)] }
        XCTAssertEqual(rows, expected)
        record()
        XCTAssertEqual(sink.uploads.count, 0)
        XCTAssertEqual(mirror.resources.uploads, 1)
    }

    func testSkipFirstImagesWithAClearSkipChannelStillMatchADraw() throws {
        let source = try photo(8, 4, skip: 0)
        let layer = CALayer()
        layer.delegate = LoomActionlessDelegate.shared
        layer.frame = CGRect(x: 0, y: 0, width: 20, height: 20)
        layer.contents = source
        root.addSublayer(layer)
        record()
        let upload = try XCTUnwrap(sink.uploads.first)
        let drawn = try XCTUnwrap(CGContext(data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: source.width * 4,
                                            space: LoomRasterSpace.sRGB, bitmapInfo: LoomBitmap.bgra))
        drawn.interpolationQuality = .none
        drawn.setBlendMode(.copy)
        drawn.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        let expected = [UInt8](try XCTUnwrap(drawn.makeImage()?.dataProvider?.data as Data?))
        let pixels = [UInt8](upload.bgra)
        let rows = (0 ..< upload.height).flatMap { pixels[($0 * upload.bytesPerRow) ..< ($0 * upload.bytesPerRow + upload.width * 4)] }
        XCTAssertEqual(rows, expected)
    }

    func testHiddenGridTilesAreNotVisited() {
        let grid = CALayer()
        grid.delegate = LoomActionlessDelegate.shared
        grid.frame = root.bounds
        root.addSublayer(grid)
        for index in 0 ..< 6 {
            let tile = CALayer()
            tile.delegate = LoomActionlessDelegate.shared
            tile.frame = CGRect(x: CGFloat(index) * 20, y: 0, width: 18, height: 18)
            tile.backgroundColor = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
            tile.isHidden = index > 1
            grid.addSublayer(tile)
        }
        record()
        XCTAssertEqual(sink.quads.count, 2)
        XCTAssertLessThanOrEqual(mirror.statistics.visited, 3)
    }

    func testBlurOnlyAnimationReusesTheUnchangedGrid() {
        let grid = CALayer()
        grid.delegate = LoomActionlessDelegate.shared
        grid.frame = root.bounds
        grid.filters = [LoomBlur.filter(0)]
        root.addSublayer(grid)
        for index in 0 ..< 12 {
            let tile = CALayer()
            tile.delegate = LoomActionlessDelegate.shared
            tile.frame = CGRect(x: CGFloat(index % 4) * 24, y: CGFloat(index / 4) * 24, width: 20, height: 20)
            tile.backgroundColor = CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
            tile.masksToBounds = true
            grid.addSublayer(tile)
        }
        record()
        let first = sink.quads
        let blur = LoomBlur.basic(from: 0, to: 18, duration: 0.35, timing: CAMediaTimingFunction(name: .easeInEaseOut))
        grid.add(blur, forKey: LoomBlur.animationKey)
        CATransaction.flush()
        record()
        XCTAssertEqual(sink.quads, first)
        let visited = mirror.statistics.visited
        record()
        XCTAssertEqual(sink.quads, first)
        XCTAssertLessThan(mirror.statistics.visited, 12)
        XCTAssertLessThanOrEqual(mirror.statistics.visited, visited)
        XCTAssertTrue(mirror.statistics.reused > 0)
        let next = CALayer()
        next.delegate = LoomActionlessDelegate.shared
        next.frame = CGRect(x: 0, y: 80, width: 20, height: 20)
        next.backgroundColor = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        grid.addSublayer(next)
        record()
        XCTAssertEqual(sink.quads.count, first.count + 1)
    }

    func testSiblingPaintedAboveAnOpaqueCoverIsNotSkipped() {
        let grid = CALayer()
        grid.delegate = LoomActionlessDelegate.shared
        grid.frame = root.bounds
        root.addSublayer(grid)
        for index in 0 ..< 3 {
            let tile = CALayer()
            tile.delegate = LoomActionlessDelegate.shared
            tile.frame = CGRect(x: CGFloat(index) * 20, y: 0, width: 18, height: 18)
            tile.backgroundColor = CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
            tile.masksToBounds = true
            grid.addSublayer(tile)
        }
        let cover = CALayer()
        cover.delegate = LoomActionlessDelegate.shared
        cover.frame = grid.bounds
        cover.backgroundColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        grid.addSublayer(cover)
        let photo = CALayer()
        photo.delegate = LoomActionlessDelegate.shared
        photo.frame = CGRect(x: 40, y: 20, width: 80, height: 60)
        photo.backgroundColor = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        photo.masksToBounds = true
        grid.addSublayer(photo)
        record()
        XCTAssertEqual(sink.quads.map(\.fill), [0x000000FF, 0xFF0000FF])
        XCTAssertGreaterThan(mirror.statistics.skipped, 0)
        record()
        XCTAssertEqual(sink.quads.map(\.fill), [0x000000FF, 0xFF0000FF])
    }

    func testOpaqueCoverSkipsMaskedTilesBehindIt() {
        let grid = CALayer()
        grid.delegate = LoomActionlessDelegate.shared
        grid.frame = root.bounds
        root.addSublayer(grid)
        for index in 0 ..< 4 {
            let tile = CALayer()
            tile.delegate = LoomActionlessDelegate.shared
            tile.frame = CGRect(x: CGFloat(index) * 20, y: 0, width: 18, height: 18)
            tile.backgroundColor = CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
            tile.masksToBounds = true
            grid.addSublayer(tile)
        }
        let cover = CALayer()
        cover.delegate = LoomActionlessDelegate.shared
        cover.frame = grid.bounds
        cover.backgroundColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        grid.addSublayer(cover)
        record()
        XCTAssertEqual(sink.quads.count, 1)
        XCTAssertGreaterThan(mirror.statistics.skipped, 0)
        record()
        XCTAssertEqual(sink.quads.count, 1)
    }
}
#endif
