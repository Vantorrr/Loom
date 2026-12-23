import XCTest
@testable import LoomCoreAnimation
@testable import LoomUI

final class FramePortableTests: XCTestCase {
    override func setUp() {
        super.setUp()
        LoomFrameCommit.resetForTests()
        LoomFramePacing.mode = .auto
        LoomFramePacing.systemCapped = false
        LoomFrameClock.assumeVisible = false
        LoomFrameClock.benchRate = nil
        LoomRetiredContents.release()
    }

    override func tearDown() {
        LoomFrameCommit.resetForTests()
        LoomFramePacing.mode = .auto
        LoomFramePacing.systemCapped = false
        super.tearDown()
    }

    func testFrameRateModeParsesSettingsAndDivisors() {
        XCTAssertEqual(LoomFrameRateMode(setting: "auto"), .auto)
        XCTAssertEqual(LoomFrameRateMode(setting: "NATIVE"), .native)
        XCTAssertEqual(LoomFrameRateMode(setting: "max"), .native)
        XCTAssertEqual(LoomFrameRateMode(setting: "120"), .native)
        XCTAssertEqual(LoomFrameRateMode(setting: "60"), .fixed(60))
        XCTAssertNil(LoomFrameRateMode(setting: "nope"))
        XCTAssertNil(LoomFrameRateMode(setting: "0"))
        XCTAssertNil(LoomFrameRateMode(setting: nil))
        XCTAssertNil(LoomFrameRateMode.auto.divisor(top: 120))
        XCTAssertEqual(LoomFrameRateMode.native.divisor(top: 120), 1)
        XCTAssertEqual(LoomFrameRateMode.fixed(40).divisor(top: 120), 3)
        XCTAssertEqual(LoomFrameRateMode.fixed(10).divisor(top: 120), LoomFramePacer.lowest)
    }

    func testPacingCapsAndGenerationFollowModeAndSystemState() {
        let start = LoomFramePacing.generation
        LoomFramePacing.mode = .native
        XCTAssertGreaterThan(LoomFramePacing.generation, start)
        let afterMode = LoomFramePacing.generation
        LoomFramePacing.mode = .native
        XCTAssertEqual(LoomFramePacing.generation, afterMode)
        LoomFramePacing.systemCapped = true
        XCTAssertGreaterThan(LoomFramePacing.generation, afterMode)
        XCTAssertTrue(LoomFramePacing.capped(thermalSeriousOrCritical: true, lowPower: false))
        XCTAssertTrue(LoomFramePacing.capped(thermalSeriousOrCritical: false, lowPower: true))
        XCTAssertFalse(LoomFramePacing.capped(thermalSeriousOrCritical: false, lowPower: false))
        XCTAssertEqual(LoomFramePacing.topRate, 120)
        XCTAssertEqual(LoomFramePacing.pacedScreenRate, 80)
    }

    func testFrameSampleKeepsTimingAndCounters() {
        var sample = LoomFrameSample(timestamp: 1, target: 2, start: 1.1, end: 1.4, nativeRate: 120, divisor: 2)
        sample.reason = "hot"
        sample.missedFrames = 3
        sample.paced = true
        sample.capped = true
        XCTAssertEqual(sample.timestamp, 1)
        XCTAssertEqual(sample.target, 2)
        XCTAssertEqual(sample.divisor, 2)
        XCTAssertEqual(sample.reason, "hot")
        XCTAssertEqual(sample.missedFrames, 3)
        XCTAssertTrue(sample.paced)
        XCTAssertTrue(sample.capped)
    }

    func testDeliveriesRunImmediatelyWithoutFramesAndQueueWhileBatching() {
        var order: [String] = []
        LoomFrameCommit.deliver { order.append("now") }
        XCTAssertEqual(order, ["now"])
        LoomFrameCommit.beginFrames()
        LoomFrameCommit.deliver { order.append("later") }
        XCTAssertEqual(order, ["now"])
        XCTAssertTrue(LoomFrameCommit.hasPending)
        XCTAssertTrue(LoomFrameCommit.defers)
        LoomFrameCommit.frame { order.append("step") }
        XCTAssertEqual(order, ["now", "later", "step"])
        LoomFrameCommit.endFrames()
        XCTAssertFalse(LoomFrameCommit.hasPending)
        XCTAssertFalse(LoomFrameCommit.defers)
    }

    func testDeferredHostAndTimedWorkDrainInOrder() {
        var order: [String] = []
        LoomFrameCommit.beginFrames()
        XCTAssertTrue(LoomFrameCommit.deferWork { order.append("frame") })
        LoomFrameCommit.perform { order.append("host") }
        XCTAssertTrue(LoomFrameCommit.inNextFrame { order.append("timed") })
        LoomFrameCommit.frame { order.append("step") }
        XCTAssertEqual(order, ["timed", "frame", "host", "step"])
        LoomFrameCommit.endFrames()
        XCTAssertFalse(LoomFrameCommit.deferWork { order.append("skipped") })
        XCTAssertFalse(LoomFrameCommit.inNextFrame { order.append("skipped") })
    }

    func testAfterAnimationsSchedulesTheLatestFiniteEnd() {
        var ran = false
        LoomFrameCommit.beginFrames()
        let ok = LoomFrameCommit.afterAnimations(timings: [
            (0, 0, false, 1, 0, 0.25, nil),
            (0, 0, false, 2, 0, 0.2, nil),
        ]) { ran = true }
        XCTAssertTrue(ok)
        XCTAssertFalse(LoomFrameCommit.afterAnimations(timings: [(1, 0, false, 1, 0, 1, nil)]) {})
        LoomFrameCommit.runDueWork()
        XCTAssertFalse(ran)
        LoomFrameCommit.endFrames()
    }

    func testTickBracketsWhenActiveOrPending() {
        var steps = 0
        LoomFrameCommit.tick(active: false) { steps += 1 }
        XCTAssertEqual(steps, 1)
        LoomFrameCommit.beginFrames()
        LoomFrameCommit.deliver { steps += 10 }
        LoomFrameCommit.tick(active: false) { steps += 1 }
        XCTAssertEqual(steps, 12)
        LoomFrameCommit.tick(active: true) { steps += 1 }
        XCTAssertEqual(steps, 13)
        LoomFrameCommit.endFrames()
    }

    func testNestedFramesDoNotDrainTwice() {
        var order: [String] = []
        LoomFrameCommit.beginFrames()
        LoomFrameCommit.deferWork { order.append("work") }
        LoomFrameCommit.frame {
            LoomFrameCommit.frame(drains: false) { order.append("inner") }
            order.append("outer")
        }
        XCTAssertEqual(order, ["work", "inner", "outer"])
        LoomFrameCommit.endFrames()
    }

    func testRetiredContentsWaitForDeferral() {
        let token = NSObject()
        LoomRetiredContents.retire(token)
        XCTAssertEqual(LoomRetiredContents.pendingCount, 0)
        LoomFrameCommit.beginFrames()
        LoomRetiredContents.retire(token)
        XCTAssertEqual(LoomRetiredContents.pendingCount, 1)
        LoomRetiredContents.release()
        XCTAssertEqual(LoomRetiredContents.pendingCount, 0)
        LoomFrameCommit.retire(token)
        LoomFrameCommit.frame {}
        LoomFrameCommit.endFrames()
    }

    func testClockSubscriberIntervalsSkipEarlyTicks() {
        XCTAssertTrue(LoomFrameClock.shouldDeliver(now: 1, last: 0, interval: 0.1))
        XCTAssertFalse(LoomFrameClock.shouldDeliver(now: 1.05, last: 1, interval: 0.1))
        XCTAssertTrue(LoomFrameClock.shouldDeliver(now: 1.1, last: 1, interval: 0.1))
        XCTAssertTrue(LoomFrameClock.shouldDeliver(now: 1.01, last: 1, interval: 0))
        XCTAssertEqual(LoomFrameClock.clampedFps(.infinity, untrusted: false, untrustedCap: 30), 0)
        XCTAssertEqual(LoomFrameClock.clampedFps(90, untrusted: true, untrustedCap: 30), 30)
        XCTAssertEqual(LoomFrameClock.clampedFps(0, untrusted: true, untrustedCap: 30), 30)
        XCTAssertEqual(LoomFrameClock.clampedFps(-4, untrusted: false, untrustedCap: 30), 0)
    }

    func testClockRatesFollowSubscribersScreenAndPacingMode() {
        let host = LoomManualFrameClockHost()
        host.platformVisible = true
        host.screenRate = 120
        let clock = LoomFrameClock(host: host)
        clock.visibilityOverride = true
        var ticks = 0
        let cancelSlow = clock.add(maxFps: 30) { _ in ticks += 1 }
        XCTAssertEqual(clock.subscriberCount, 1)
        XCTAssertEqual(clock.maxRate, 30)
        XCTAssertFalse(clock.wantsFast)
        XCTAssertEqual(clock.divisor, 1)
        let cancelFast = clock.add(maxFps: 0, fast: true) { _ in ticks += 1 }
        XCTAssertTrue(clock.wantsFast)
        XCTAssertEqual(clock.requestedRate, 120)
        LoomFramePacing.mode = .fixed(40)
        XCTAssertEqual(clock.divisor, 3)
        XCTAssertEqual(clock.pacedRate, 40)
        LoomFramePacing.mode = .auto
        LoomFramePacing.systemCapped = true
        XCTAssertEqual(clock.divisor, 2)
        host.screenRate = 60
        XCTAssertEqual(clock.divisor, 1)
        cancelSlow()
        cancelFast()
        XCTAssertEqual(clock.subscriberCount, 0)
        XCTAssertEqual(ticks, 0)
    }

    func testClockDeliveryHonorsIntervalAndManualOrder() {
        let host = LoomManualFrameClockHost()
        let clock = LoomFrameClock(host: host)
        clock.visibilityOverride = true
        var received: [Double] = []
        _ = clock.add(maxFps: 10) { received.append($0) }
        clock.deliver(1)
        clock.deliver(1.05)
        clock.deliver(1.2)
        XCTAssertEqual(received.count, 2)
        XCTAssertEqual(received[0], 0)
        XCTAssertEqual(received[1], 0.2, accuracy: 1e-9)
        XCTAssertEqual(clock.frames, 3)
        XCTAssertEqual(clock.frameTarget, 1.2)
    }

    func testClockVisibilityAndAnimationPauseDecisions() {
        let host = LoomManualFrameClockHost()
        host.playbackActive = false
        host.platformVisible = true
        let clock = LoomFrameClock(host: host)
        XCTAssertFalse(clock.isVisible)
        host.playbackActive = true
        clock.visibilityOverride = true
        XCTAssertTrue(clock.isVisible)
        clock.visibilityOverride = false
        XCTAssertFalse(clock.isVisible)
        clock.visibilityOverride = nil
        XCTAssertTrue(clock.isVisible)
        let layer = NSObject()
        clock.pauseAnimationsWhenHidden(in: layer)
        clock.windowWillChange()
        clock.reattach()
        clock.noteWork(0.01)
        XCTAssertNil(LoomFrameClock.fastRate(screenRate: 60, lowPower: false))
        XCTAssertNil(LoomFrameClock.fastRate(screenRate: 120, lowPower: true))
        let fast = LoomFrameClock.fastRate(screenRate: 120, lowPower: false)
        XCTAssertEqual(fast?.minimum, 80)
        XCTAssertEqual(fast?.preferred, 120)
        XCTAssertEqual(LoomFrameClock.steadyRate(40).preferred, 40)
    }

    func testClockHidesWhenHostIsMissing() {
        let clock = LoomFrameClock(host: nil)
        XCTAssertFalse(clock.isVisible)
        XCTAssertEqual(clock.screenRate, 60)
        LoomFrameClock.benchRate = 90
        XCTAssertEqual(clock.screenRate, 90)
        LoomFrameClock.benchRate = nil
    }
}
