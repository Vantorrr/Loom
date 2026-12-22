import XCTest
@testable import LoomGeometry

final class GPUIMirrorWalkTests: XCTestCase {
    private let tile = LoomRect(x: 10, y: 10, width: 40, height: 40)
    private let cover = LoomRect(x: 0, y: 0, width: 200, height: 200)

    func testHiddenLayersAreSkipped() {
        XCTAssertTrue(LoomGPUIMirrorWalk.skipsHidden(true))
        XCTAssertFalse(LoomGPUIMirrorWalk.skipsHidden(false))
    }

    func testOnlyFilterAnimationsCountAsUnseenMotion() {
        XCTAssertTrue(LoomGPUIMirrorWalk.unseenMotion(["filters.gaussianBlur.inputRadius"]))
        XCTAssertFalse(LoomGPUIMirrorWalk.unseenMotion([]))
        XCTAssertFalse(LoomGPUIMirrorWalk.unseenMotion(["opacity"]))
        XCTAssertFalse(LoomGPUIMirrorWalk.unseenMotion(["filters.gaussianBlur.inputRadius", "opacity"]))
    }

    func testUnseenMotionReusesACleanEmissionEvenWhenRedrawn() {
        XCTAssertTrue(LoomGPUIMirrorWalk.reusesEmission(clean: true, redrawn: false, unseenMotion: false))
        XCTAssertTrue(LoomGPUIMirrorWalk.reusesEmission(clean: true, redrawn: true, unseenMotion: true))
        XCTAssertFalse(LoomGPUIMirrorWalk.reusesEmission(clean: true, redrawn: true, unseenMotion: false))
        XCTAssertFalse(LoomGPUIMirrorWalk.reusesEmission(clean: false, redrawn: false, unseenMotion: true))
    }

    func testOpaqueCoverMustFillTheBoundsWithoutMaskOrRadius() {
        XCTAssertTrue(LoomGPUIMirrorWalk.covers(hidden: false, opacity: 1, hasFilter: false, cornerRadius: 0, transformIdentity: true,
                                                frame: cover, bounds: cover, hasMask: false, backgroundAlpha: 255, opaqueContents: false))
        XCTAssertTrue(LoomGPUIMirrorWalk.covers(hidden: false, opacity: 1, hasFilter: false, cornerRadius: 0, transformIdentity: true,
                                                frame: cover, bounds: cover, hasMask: false, backgroundAlpha: 0, opaqueContents: true))
        XCTAssertFalse(LoomGPUIMirrorWalk.covers(hidden: false, opacity: 0.8, hasFilter: false, cornerRadius: 0, transformIdentity: true,
                                                 frame: cover, bounds: cover, hasMask: false, backgroundAlpha: 255, opaqueContents: false))
        XCTAssertFalse(LoomGPUIMirrorWalk.covers(hidden: false, opacity: 1, hasFilter: false, cornerRadius: 8, transformIdentity: true,
                                                 frame: cover, bounds: cover, hasMask: false, backgroundAlpha: 255, opaqueContents: false))
        XCTAssertFalse(LoomGPUIMirrorWalk.covers(hidden: false, opacity: 1, hasFilter: false, cornerRadius: 0, transformIdentity: true,
                                                 frame: tile, bounds: cover, hasMask: false, backgroundAlpha: 255, opaqueContents: false))
    }

    func testOnlySiblingsBelowTheCoverIndexAreSkipped() {
        XCTAssertTrue(LoomGPUIMirrorWalk.skipsBelowCover(index: 0, coverIndex: 2))
        XCTAssertTrue(LoomGPUIMirrorWalk.skipsBelowCover(index: 1, coverIndex: 2))
        XCTAssertFalse(LoomGPUIMirrorWalk.skipsBelowCover(index: 2, coverIndex: 2))
        XCTAssertFalse(LoomGPUIMirrorWalk.skipsBelowCover(index: 3, coverIndex: 2))
    }

    func testCoveredGridTilesSkipOnlyWhenMaskedStillAndInsideTheCover() {
        XCTAssertTrue(LoomGPUIMirrorWalk.covered(frame: tile, cover: cover, hidden: false, animated: false, dirty: false,
                                                 shadowOpacity: 0, masksToBounds: true))
        XCTAssertFalse(LoomGPUIMirrorWalk.covered(frame: tile, cover: cover, hidden: false, animated: true, dirty: false,
                                                  shadowOpacity: 0, masksToBounds: true))
        XCTAssertFalse(LoomGPUIMirrorWalk.covered(frame: tile, cover: cover, hidden: false, animated: false, dirty: true,
                                                  shadowOpacity: 0, masksToBounds: true))
        XCTAssertFalse(LoomGPUIMirrorWalk.covered(frame: tile, cover: cover, hidden: false, animated: false, dirty: false,
                                                  shadowOpacity: 0.4, masksToBounds: true))
        XCTAssertFalse(LoomGPUIMirrorWalk.covered(frame: tile, cover: cover, hidden: false, animated: false, dirty: false,
                                                  shadowOpacity: 0, masksToBounds: false))
        XCTAssertFalse(LoomGPUIMirrorWalk.covered(frame: LoomRect(x: 180, y: 10, width: 40, height: 40), cover: cover, hidden: false,
                                                  animated: false, dirty: false, shadowOpacity: 0, masksToBounds: true))
    }
}
