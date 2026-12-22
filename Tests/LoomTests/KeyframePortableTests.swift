import XCTest
import LoomCore
import LoomGeometry
@testable import LoomUI

final class KeyframePortableTests: XCTestCase {
    private func frames(values: [String: [Double]] = [:], lists: [String: [Value]] = [:], times: [Double]? = nil) -> LoomKeyframes {
        var k = LoomKeyframes(values: values, times: times, duration: 1, repeatCount: 1, autoreverse: false, delay: 0, timing: .named("linear"))
        k.lists = lists
        return k
    }

    func testFoldsOffsetOnlyWhenMatrixAndTrackCountsMatch() {
        let matched = frames(values: ["x": [0, 10]], lists: ["matrix": [.list([]), .list([])]])
        XCTAssertTrue(LoomKeyframeGeometry.foldsOffset(matched, "x"))
        XCTAssertFalse(LoomKeyframeGeometry.foldsOffset(matched, "y"))
        XCTAssertFalse(LoomKeyframeGeometry.foldsOffset(matched, "scale"))
        let mismatched = frames(values: ["x": [0, 10, 20]], lists: ["matrix": [.list([]), .list([])]])
        XCTAssertFalse(LoomKeyframeGeometry.foldsOffset(mismatched, "x"))
    }

    func testMatrixParsesAffineAndSixteenValueLists() {
        let affine = LoomKeyframeGeometry.matrix(.list([.double(1), .double(0), .double(0), .double(1), .double(4), .double(5)]))
        XCTAssertEqual(affine?.m41, 4)
        XCTAssertEqual(affine?.m42, 5)
        let full = LoomKeyframeGeometry.matrix(.record(["matrix": .list((0..<16).map { .double(Double($0 == 0 || $0 == 5 || $0 == 10 || $0 == 15 ? 1 : 0)) })]))
        XCTAssertEqual(full, .identity)
        XCTAssertNil(LoomKeyframeGeometry.matrix(.double(1)))
        XCTAssertNil(LoomKeyframeGeometry.matrix(.list([.double(1), .double(2)])))
    }

    func testMatricesNeedTwoFramesAndFoldOffsets() {
        XCTAssertNil(LoomKeyframeGeometry.matrices(frames(lists: ["matrix": [.list([.double(1), .double(0), .double(0), .double(1), .double(0), .double(0)])]]), model: .identity))
        let k = frames(
            values: ["x": [0, 8], "y": [0, -3]],
            lists: ["matrix": [
                .list([.double(1), .double(0), .double(0), .double(1), .double(0), .double(0)]),
                .list([.double(1), .double(0), .double(0), .double(1), .double(0), .double(0)]),
            ]]
        )
        let poses = LoomKeyframeGeometry.matrices(k, model: .identity)
        XCTAssertEqual(poses?.count, 2)
        XCTAssertEqual(poses?[1].m41, 8)
        XCTAssertEqual(poses?[1].m42, -3)
    }

    func testRectsStandardizeAndRejectShortMaskLists() {
        XCTAssertNil(LoomKeyframeGeometry.rects(frames(lists: ["maskRect": [.list([.double(0), .double(0), .double(1), .double(1)])]])))
        let k = frames(lists: ["maskRect": [
            .list([.double(10), .double(10), .double(-4), .double(-6)]),
            .list([.double(0), .double(0), .double(2)]),
        ]])
        let rects = LoomKeyframeGeometry.rects(k)
        XCTAssertEqual(rects?[0], CGRect(x: 6, y: 4, width: 4, height: 6))
        XCTAssertEqual(rects?[1], .zero)
    }

    func testClipKeepsInteriorAndCutsEachEdge() {
        let rect = CGRect(x: 0, y: 0, width: 10, height: 10)
        let inside = [CGPoint(x: 2, y: 2), CGPoint(x: 8, y: 2), CGPoint(x: 8, y: 8), CGPoint(x: 2, y: 8)]
        XCTAssertEqual(LoomKeyframeGeometry.clip(inside, to: rect).count, 4)
        let left = [CGPoint(x: -4, y: 2), CGPoint(x: 4, y: 2), CGPoint(x: 4, y: 8), CGPoint(x: -4, y: 8)]
        let clippedLeft = LoomKeyframeGeometry.clip(left, to: rect)
        XCTAssertTrue(clippedLeft.allSatisfy { $0.x >= -0.0001 })
        XCTAssertTrue(clippedLeft.contains { abs($0.x) < 0.0001 })
        let right = [CGPoint(x: 6, y: 2), CGPoint(x: 14, y: 2), CGPoint(x: 14, y: 8), CGPoint(x: 6, y: 8)]
        XCTAssertTrue(LoomKeyframeGeometry.clip(right, to: rect).allSatisfy { $0.x <= 10.0001 })
        let bottom = [CGPoint(x: 2, y: -3), CGPoint(x: 8, y: -3), CGPoint(x: 8, y: 4), CGPoint(x: 2, y: 4)]
        XCTAssertTrue(LoomKeyframeGeometry.clip(bottom, to: rect).allSatisfy { $0.y >= -0.0001 })
        let top = [CGPoint(x: 2, y: 6), CGPoint(x: 8, y: 6), CGPoint(x: 8, y: 14), CGPoint(x: 2, y: 14)]
        XCTAssertTrue(LoomKeyframeGeometry.clip(top, to: rect).allSatisfy { $0.y <= 10.0001 })
        XCTAssertTrue(LoomKeyframeGeometry.clip([CGPoint(x: 20, y: 20), CGPoint(x: 22, y: 20), CGPoint(x: 22, y: 22)], to: rect).isEmpty)
    }

    func testPolygonIdentityClipAndSingularTransform() {
        let bounds = CGRect(x: 0, y: 0, width: 20, height: 10)
        let rect = CGRect(x: 2, y: 1, width: 8, height: 6)
        let polygon = LoomKeyframeGeometry.polygon(rect, bounds: bounds, anchor: CGPoint(x: 10, y: 5), transform: .identity)
        XCTAssertFalse(polygon.isEmpty)
        XCTAssertTrue(polygon.allSatisfy { $0.x >= 1.999 && $0.x <= 10.001 && $0.y >= 0.999 && $0.y <= 7.001 })
        var singular = LoomTransform3D.identity
        singular.m11 = 0
        singular.m22 = 0
        singular.m12 = 0
        singular.m21 = 0
        XCTAssertTrue(LoomKeyframeGeometry.polygon(rect, bounds: bounds, anchor: CGPoint(x: 10, y: 5), transform: singular).isEmpty)
    }

    func testPolygonPerspectiveForwardAndBackwardRoundTrip() {
        let bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
        var transform = LoomTransform3D.identity
        transform.m14 = 0.002
        transform.m24 = 0.001
        let polygon = LoomKeyframeGeometry.polygon(CGRect(x: 0, y: 0, width: 40, height: 40), bounds: bounds, anchor: CGPoint(x: 20, y: 20), transform: transform)
        XCTAssertEqual(polygon.count, 4)
        XCTAssertTrue(polygon.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }

    func testPaddedMaskRepeatsLastVertexToTwelvePoints() {
        XCTAssertEqual(LoomKeyframeGeometry.padded([], origin: .zero), Array(repeating: CGPoint.zero, count: 12))
        let padded = LoomKeyframeGeometry.padded([CGPoint(x: 3, y: 4), CGPoint(x: 5, y: 6)], origin: CGPoint(x: 1, y: 1))
        XCTAssertEqual(padded.count, 12)
        XCTAssertEqual(padded[0], CGPoint(x: 2, y: 3))
        XCTAssertEqual(padded[1], CGPoint(x: 4, y: 5))
        XCTAssertEqual(padded[11], CGPoint(x: 4, y: 5))
    }

    func testMaskPolygonsFollowRectCountAndPad() {
        let k = frames(lists: ["maskRect": [
            .list([.double(0), .double(0), .double(10), .double(10)]),
            .list([.double(1), .double(1), .double(8), .double(8)]),
        ]])
        let polygons = LoomKeyframeGeometry.maskPolygons(k, bounds: CGRect(x: 0, y: 0, width: 10, height: 10), anchorPoint: CGPoint(x: 0.5, y: 0.5), transform: .identity)
        XCTAssertEqual(polygons?.count, 2)
        XCTAssertEqual(polygons?[0].count, 12)
    }

    func testConjugationKeepsIdentityAndHonorsZeroScale() {
        let conjugated = LoomKeyframeGeometry.conjugated(.identity, sx: 0, sy: 0, pivot: CGPoint(x: 4, y: 5))
        XCTAssertEqual(conjugated.m11, 1, accuracy: 1e-9)
        XCTAssertEqual(conjugated.m22, 1, accuracy: 1e-9)
        XCTAssertEqual(conjugated.m41, 0, accuracy: 1e-9)
        XCTAssertEqual(conjugated.m13, 0)
        XCTAssertEqual(conjugated.m33, 1)
        let scaled = LoomKeyframeGeometry.conjugated(LoomTransform3D.identity.scaledBy(x: 2, y: 3, z: 1), sx: 2, sy: 3, pivot: .zero)
        XCTAssertEqual(scaled.m11, 2, accuracy: 1e-9)
        XCTAssertEqual(scaled.m22, 3, accuracy: 1e-9)
    }

    func testMirroredTransformsInvertTheSourcePose() {
        let source = LoomTransform3D.identity.translatedBy(x: 5, y: 0, z: 0)
        let values = [source.concatenating(LoomTransform3D.identity.translatedBy(x: 2, y: 3, z: 0))]
        let mirrored = LoomKeyframeGeometry.mirrored(values, source: source, sx: 1, sy: 1, pivot: .zero)
        XCTAssertEqual(mirrored[0].m41, 2, accuracy: 1e-6)
        XCTAssertEqual(mirrored[0].m42, 3, accuracy: 1e-6)
    }

    func testSampleUsesCustomTimesAndZeroLengthSpans() {
        XCTAssertEqual(LoomKeyframeMirroring.sample([4], times: nil, at: 0.5), 4)
        XCTAssertEqual(LoomKeyframeMirroring.sample([], times: nil, at: 0.5), 0)
        XCTAssertEqual(LoomKeyframeMirroring.sample([0, 10], times: [0, 1], at: 0.25), 2.5)
        XCTAssertEqual(LoomKeyframeMirroring.sample([0, 10, 20], times: [0, 0.2, 1], at: 0.1), 5)
        XCTAssertEqual(LoomKeyframeMirroring.sample([0, 10], times: [0.5, 0.5], at: 0.5), 0)
        XCTAssertEqual(LoomKeyframeMirroring.sample([0, 10], times: [0, 1], at: 2), 10)
        XCTAssertEqual(LoomKeyframeMirroring.sample([3, 9], times: [0.2, 0.8], at: 0), 3)
    }

    func testTransformPlanResamplesMismatchedTrackLengths() {
        let k = frames(values: ["x": [0, 10, 20], "scale": [1, 2]], times: [0, 0.5, 1])
        let plan = LoomKeyframeMirroring.transformPlan(k)
        XCTAssertEqual(plan?.count, 3)
        XCTAssertEqual(plan?.uniform, false)
        XCTAssertNil(plan?.times)
        let mid = LoomKeyframeMirroring.trackValue(k, track: "scale", index: 1, fallback: 1, uniform: false, fractions: plan!.fractions)
        XCTAssertEqual(mid, 1.5, accuracy: 1e-9)
        XCTAssertEqual(LoomKeyframeMirroring.trackValue(k, track: "rotation", index: 0, fallback: 0, uniform: false, fractions: plan!.fractions), 0)
    }

    func testPoseHonorsYSignAnchorAndModelConcatenation() {
        let up = LoomKeyframeMirroring.pose(x: 0, y: 10, scale: 1, scaleX: 1, scaleY: 1, rotation: 0, ySign: 1, size: CGSize(width: 20, height: 20), anchor: CGPoint(x: 0.5, y: 0.5), model: .identity)
        let down = LoomKeyframeMirroring.pose(x: 0, y: 10, scale: 1, scaleX: 1, scaleY: 1, rotation: 0, ySign: -1, size: CGSize(width: 20, height: 20), anchor: CGPoint(x: 0.5, y: 0.5), model: .identity)
        XCTAssertEqual(up.m42, 10, accuracy: 1e-9)
        XCTAssertEqual(down.m42, -10, accuracy: 1e-9)
        let scaled = LoomKeyframeMirroring.pose(x: 0, y: 0, scale: 2, scaleX: 1, scaleY: 1, rotation: 0, ySign: 1, size: CGSize(width: 10, height: 10), anchor: CGPoint(x: 0, y: 0), model: .identity)
        XCTAssertEqual(scaled.m11, 2, accuracy: 1e-9)
        let moved = LoomKeyframeMirroring.pose(x: 4, y: 0, scale: 1, scaleX: 1, scaleY: 1, rotation: 0, ySign: 1, size: CGSize(width: 10, height: 10), anchor: CGPoint(x: 0.5, y: 0.5), model: LoomTransform3D.identity.translatedBy(x: 3, y: 0, z: 0))
        XCTAssertEqual(moved.m41, 7, accuracy: 1e-9)
        XCTAssertEqual(LoomKeyframeMirroring.ySign(flippedParent: true), 1)
        XCTAssertEqual(LoomKeyframeMirroring.ySign(flippedParent: false), -1)
    }

    func testPosesBuildOneTransformPerSample() {
        let k = frames(values: ["x": [0, 6], "rotation": [0, 90]])
        let poses = LoomKeyframeMirroring.poses(k, flippedParent: true, size: CGSize(width: 8, height: 8), anchor: CGPoint(x: 0.5, y: 0.5), model: .identity)
        XCTAssertEqual(poses?.count, 2)
        XCTAssertEqual(poses?[1].m41 ?? 0, 6, accuracy: 1e-6)
        XCTAssertNil(LoomKeyframeMirroring.poses(frames(values: ["opacity": [1, 0]]), flippedParent: true, size: .zero, anchor: .zero, model: .identity))
    }

    func testMirrorClampsDurationRepeatsOpacityRadiusAndBlur() {
        XCTAssertEqual(LoomKeyframeMirroring.clampedDuration(2, maximum: 0.4), 0.4)
        XCTAssertEqual(LoomKeyframeMirroring.clampedRepeats(8, maximum: 3), 3)
        XCTAssertEqual(LoomKeyframeMirroring.clampedOpacity(1.4, model: 0.5), 0.5)
        XCTAssertEqual(LoomKeyframeMirroring.clampedOpacity(-1, model: 1), 0)
        XCTAssertEqual(LoomKeyframeMirroring.clampedRadius(-2), 0)
        XCTAssertEqual(LoomKeyframeMirroring.clampedBlur(9, maximum: 4), 4)
        XCTAssertEqual(LoomKeyframeMirroring.shouldHoldLastFrame(true, repeatCount: 1).fillForwards, true)
        XCTAssertEqual(LoomKeyframeMirroring.shouldHoldLastFrame(false, repeatCount: .infinity).removedOnCompletion, false)
        XCTAssertEqual(LoomKeyframeMirroring.delayedBegin(delay: 0.2, maximumDuration: 1, since: nil, now: 5), 5.2)
        XCTAssertNil(LoomKeyframeMirroring.delayedBegin(delay: 0, maximumDuration: 1, since: nil, now: 5))
        XCTAssertTrue(LoomKeyframeMirroring.completesImmediately(hasMotion: false))
    }

    func testMirrorStateTracksGoneTargetsAndAppliedFrames() {
        let target = NSObject()
        let mirror = LoomKeyframeMirror(id: "card", target: target, holdsLastFrame: true, completion: nil)
        XCTAssertFalse(mirror.isGone)
        XCTAssertTrue(mirror.holdsLastFrame)
        var removed = false
        mirror.removeTarget = { removed = true }
        mirror.remove()
        XCTAssertTrue(removed)
        let gone = LoomKeyframeMirror(id: "gone", target: nil, holdsLastFrame: false, completion: nil)
        XCTAssertTrue(gone.isGone)
    }

    func testPlayerRoutesCompletionAndSkipsMissingLayers() {
        var applied: [String] = []
        var finished = 0
        let targets = [
            LoomKeyframePlayback.Target.play("a", hasLayer: false),
            LoomKeyframePlayback.Target.hold("b", hasLayer: true, flippedParent: false),
            LoomKeyframePlayback.Target.play("c", hasLayer: true),
        ]
        XCTAssertFalse(LoomKeyframePlayback.play(handled: false, targets: targets, apply: { _ in true }, completion: { finished += 1 }))
        XCTAssertEqual(finished, 1)
        let played = LoomKeyframePlayback.play(handled: true, targets: targets, apply: { target in
            applied.append(target.carrier)
            return target.carrier == "b"
        }, completion: { finished += 1 })
        XCTAssertTrue(played)
        XCTAssertEqual(applied, ["b", "c"])
        XCTAssertEqual(finished, 1)
        XCTAssertTrue(LoomKeyframePlayback.Target.hold("z", hasLayer: true).holdsLastFrame)
        XCTAssertFalse(LoomKeyframePlayback.Target.play("z", hasLayer: true).holdsLastFrame)
        XCTAssertNil(LoomKeyframePlayback.bundledDocument(data: nil))
        XCTAssertNil(LoomKeyframePlayback.bundledDocument(data: Data([0, 1, 2])))
    }
}
