import Foundation
import LoomCore
import LoomCoreAnimation

protocol LoomFrameClockHost: AnyObject {
    var playbackActive: Bool { get }
    var platformVisible: Bool { get }
    var screenRate: Float { get }
    var lowPower: Bool { get }
    func now() -> Double
    func startLink(_ clock: LoomFrameClock) -> Bool
    func stopLink()
    func updateLinkRate(_ clock: LoomFrameClock)
    func observeWindow(_ clock: LoomFrameClock?)
    func setAnimationsPaused(_ paused: Bool)
}

final class LoomManualFrameClockHost: LoomFrameClockHost {
    var playbackActive = true
    var platformVisible = true
    var screenRate: Float = 60
    var lowPower = false
    var time: Double = 0
    func now() -> Double { time }
    func startLink(_ clock: LoomFrameClock) -> Bool { false }
    func stopLink() {}
    func updateLinkRate(_ clock: LoomFrameClock) {}
    func observeWindow(_ clock: LoomFrameClock?) {}
    func setAnimationsPaused(_ paused: Bool) {}
}

final class LoomFrameClock {
    final class Subscriber {
        let interval: Double
        let fast: Bool
        let tick: (Double) -> Void
        var last: Double = 0

        init(maxFps: Double, fast: Bool = false, tick: @escaping (Double) -> Void) {
            self.interval = maxFps > 0 ? 1 / maxFps : 0
            self.fast = fast
            self.tick = tick
        }
    }

    weak var host: LoomFrameClockHost?
    private var subscribers: [Int: Subscriber] = [:]
    private var nextId = 0
    private var linkRunning = false
    private var timer: DispatchSourceTimer?
    private var changesWindow = false
    private var animationLayer: AnyObject?
    private var animationsPaused = false
    private var batchesFrames = false
    private(set) var frames = 0
    private(set) var pacer = LoomFramePacer()
    private(set) var paces = false
    private var extraWork: Double = 0
    private(set) var rateDivisor = 1
    private var pacingGeneration = -1
    private var nativeRate: Float = 60
    private var timerRate: Double = 0
    private(set) var frameTarget: Double = 0
    private(set) var framePeriod: Double = 0
    var onManualAdvance: (() -> Void)?
    var manualShaderBox: AnyObject?
    static var traceEnabled: () -> Bool = { false }
    static var trace: ((String) -> Void)?
    static var debugLog: ((String) -> Void)?

    #if DEBUG || LOOM_TEST_CLOCK
    private(set) var manual = false

    func useManualTime(period: TimeInterval) {
        stop()
        manual = true
        framePeriod = period
        frameTarget = 1
        visibilityOverride = true
        for subscriber in subscribers.values { subscriber.last = frameTarget }
    }

    private(set) var driven = false

    func drive(period: TimeInterval, from start: TimeInterval) {
        useManualTime(period: period)
        driven = true
        frameTarget = start
        for subscriber in subscribers.values { subscriber.last = start }
        syncBatching()
    }

    func advanceManual(to timestamp: TimeInterval) {
        deliver(timestamp)
        onManualAdvance?()
    }
    #endif

    init(host: LoomFrameClockHost?) {
        self.host = host
    }

    deinit {
        stop()
    }

    static var benchRate: Int?

    var isRunning: Bool {
        #if DEBUG || LOOM_TEST_CLOCK
        if driven { return !subscribers.isEmpty }
        #endif
        return linkRunning || timer != nil
    }
    var subscriberCount: Int { subscribers.count }

    func add(maxFps: Double, fast: Bool = false, _ tick: @escaping (Double) -> Void) -> () -> Void {
        let id = nextId
        nextId += 1
        subscribers[id] = Subscriber(maxFps: maxFps, fast: fast, tick: tick)
        #if DEBUG || LOOM_TEST_CLOCK
        if manual { subscribers[id]?.last = frameTarget }
        #endif
        refresh()
        return { [weak self] in
            guard let self = self else { return }
            self.subscribers[id] = nil
            self.refresh()
        }
    }

    var visibilityOverride: Bool?
    static var assumeVisible = false

    var isVisible: Bool {
        if host?.playbackActive == false { return false }
        if let v = visibilityOverride { return v }
        return host?.platformVisible ?? false
    }

    func pauseAnimationsWhenHidden(in layer: AnyObject?) {
        guard layer !== animationLayer else { return }
        if animationsPaused { host?.setAnimationsPaused(false) }
        animationsPaused = false
        animationLayer = layer
        refresh()
    }

    func refresh() {
        #if DEBUG || LOOM_TEST_CLOCK
        if manual {
            if driven { syncBatching() }
            return
        }
        #endif
        host?.observeWindow(changesWindow || (subscribers.isEmpty && animationLayer == nil) ? nil : self)
        if subscribers.isEmpty && animationLayer == nil {
            if isRunning { stop() }
            return
        }
        let visible = isVisible
        if animationLayer != nil, animationsPaused == visible {
            host?.setAnimationsPaused(!visible)
            animationsPaused = !visible
        }
        let run = !subscribers.isEmpty && visible
        if run && !isRunning { start() } else if !run && isRunning { stop() }
        if run { updateRate() }
        syncBatching()
    }

    private func syncBatching() {
        let batches = isRunning && wantsFast
        guard batches != batchesFrames else { return }
        batchesFrames = batches
        if batches { LoomFrameCommit.beginFrames() } else { LoomFrameCommit.endFrames() }
    }

    func windowWillChange() {
        changesWindow = true
        host?.observeWindow(nil)
    }

    func reattach() {
        changesWindow = false
        stop()
        refresh()
    }

    var maxRate: Float {
        let intervals = subscribers.values.map { $0.interval }
        guard !intervals.contains(0) else { return 0 }
        return Float(1 / (intervals.min() ?? 1 / 60))
    }

    var wantsFast: Bool { subscribers.values.contains { $0.fast } }

    var screenRate: Float {
        if let rate = LoomFrameClock.benchRate { return Float(rate) }
        return host?.screenRate ?? 60
    }

    var requestedRate: Float {
        if wantsFast { return screenRate }
        let rate = maxRate
        return rate > 0 ? rate : screenRate
    }

    var topRate: Float { min(LoomFramePacing.topRate, screenRate) }

    var divisor: Int {
        guard screenRate >= LoomFramePacing.pacedScreenRate else { return 1 }
        if let fixed = LoomFramePacing.mode.divisor(top: Double(topRate)) { return fixed }
        return max(LoomFramePacing.systemCapped ? 2 : 1, pacer.divisor)
    }

    var pacedRate: Float? {
        let k = divisor
        guard k > 1 else { return nil }
        let rate = topRate / Float(k)
        return requestedRate > rate ? rate : nil
    }

    static func steadyRate(_ rate: Float) -> (minimum: Float, maximum: Float, preferred: Float) {
        (rate, rate, rate)
    }

    static func fastRate(screenRate: Float, lowPower: Bool) -> (minimum: Float, maximum: Float, preferred: Float)? {
        guard !lowPower, screenRate >= 80 else { return nil }
        let top = min(120, screenRate)
        return (80, top, top)
    }

    var frameRateChoice: (minimum: Float, maximum: Float, preferred: Float)? {
        let paced = pacedRate
        if wantsFast {
            if let paced { return LoomFrameClock.steadyRate(paced) }
            return LoomFrameClock.fastRate(screenRate: screenRate, lowPower: host?.lowPower ?? false)
        }
        let rate = paced ?? maxRate
        return rate > 0 ? (min(rate, 10), rate, rate) : nil
    }

    var desiredTimerRate: Double {
        let rate = wantsFast ? Double(max(60, screenRate)) : maxRate > 0 ? Double(maxRate) : 60
        return pacedRate.map { min(rate, Double($0)) } ?? rate
    }

    func updateRate() {
        pacingGeneration = LoomFramePacing.generation
        nativeRate = topRate
        let paced = pacedRate
        rateDivisor = paced == nil ? 1 : divisor
        paces = LoomFramePacing.mode == .auto && screenRate >= LoomFramePacing.pacedScreenRate && requestedRate > topRate / Float(LoomFramePacer.lowest)
        if linkRunning {
            host?.updateLinkRate(self)
        } else if let timer {
            let rate = desiredTimerRate
            if rate != timerRate {
                timerRate = rate
                timer.schedule(deadline: .now() + 1 / rate, repeating: 1 / rate, leeway: .milliseconds(2))
            }
        }
    }

    private func start() {
        for s in subscribers.values { s.last = 0 }
        LoomFramePacing.observeSystem()
        pacer.resume(at: host?.now() ?? 0)
        extraWork = 0
        if LoomFrameClock.benchRate == nil, host?.startLink(self) == true {
            linkRunning = true
        } else {
            let rate = desiredTimerRate
            timerRate = rate
            let t = DispatchSource.makeTimerSource(queue: .main)
            t.schedule(deadline: .now() + 1 / rate, repeating: 1 / rate, leeway: .milliseconds(2))
            t.setEventHandler { [weak self] in self?.timerStep() }
            t.resume()
            timer = t
        }
    }

    func stop() {
        host?.stopLink()
        linkRunning = false
        timer?.cancel()
        timer = nil
        timerRate = 0
        syncBatching()
    }

    func linkStep(timestamp: Double, targetTimestamp: Double) {
        if pacingGeneration != LoomFramePacing.generation { updateRate() }
        framePeriod = min(max(targetTimestamp - timestamp, 1.0 / 480), 0.1)
        guard paces || LoomFramePacing.probe != nil else {
            deliver(targetTimestamp)
            return
        }
        let start = host?.now() ?? 0
        deliver(targetTimestamp)
        paced(timestamp: timestamp, target: targetTimestamp, start: start)
    }

    func timerStep() {
        if pacingGeneration != LoomFramePacing.generation { updateRate() }
        let start = host?.now() ?? 0
        framePeriod = timerRate > 0 ? 1 / timerRate : 0
        deliver(start)
        guard paces || LoomFramePacing.probe != nil, timerRate > 0 else { return }
        paced(timestamp: start, target: start + 1 / timerRate, start: start)
    }

    func paced(timestamp: Double, target: Double, start: Double) {
        let end = host?.now() ?? 0
        let native = Double(max(1, nativeRate))
        if let probe = LoomFramePacing.probe {
            var sample = LoomFrameSample(timestamp: timestamp, target: target, start: start, end: end, nativeRate: native, divisor: rateDivisor)
            sample.reason = "\(pacer.reason)"
            sample.missedFrames = pacer.missedFrames
            sample.overrunFrames = pacer.overrunFrames
            sample.overdueFrames = pacer.overdueFrames
            sample.hotFrames = pacer.hotFrames
            sample.paced = paces
            sample.capped = LoomFramePacing.systemCapped
            probe(sample)
        }
        let work = end - start + extraWork
        extraWork = 0
        guard paces, linkRunning || timer != nil else { return }
        let period = min(max(target - timestamp, 1.0 / 480), 0.1)
        let from = rateDivisor
        guard pacer.frame(timestamp: timestamp, period: period, end: end, work: work, nativePeriod: 1 / native) else { return }
        updateRate()
        if LoomFrameClock.traceEnabled() {
            LoomFrameClock.trace?("frames divisor=\(from)->\(rateDivisor) reason=\(pacer.reason) work=\(String(format: "%.2f", pacer.level * 1000))ms trend=\(String(format: "%+.3f", pacer.trend * 1000)) peak=\(String(format: "%.2f", pacer.peak * 1000))ms")
        }
        #if DEBUG
        if rateDivisor > from {
            LoomFrameClock.debugLog?("loom.frames \(native / Double(from)) -> \(native / Double(rateDivisor)) Hz (\(pacer.reason)): work \(pacer.level * 1000) ms, trend \(pacer.trend * 1000) ms/frame, peak \(pacer.peak * 1000) ms")
        } else if rateDivisor < from {
            LoomFrameClock.debugLog?("loom.frames \(native / Double(rateDivisor)) Hz after \(pacer.recoveryDelay) s of headroom")
        }
        #endif
    }

    func noteWork(_ seconds: Double) {
        if paces { extraWork += seconds }
    }

    static func shouldDeliver(now: Double, last: Double, interval: Double) -> Bool {
        !(last > 0 && interval > 0 && now - last < interval * 0.9)
    }

    func deliver(_ now: Double) {
        frames += 1
        frameTarget = now
        let previous = LoomFrameCommit.transaction
        if previous.targetTime == nil { LoomFrameCommit.transaction = LoomAnimationTransaction(targetTime: now) }
        defer { LoomFrameCommit.transaction = previous }
        if batchesFrames { LoomRetiredContents.release() }
        let snapshot = subscribers
        let shared = snapshot.count > 1
        let traced = LoomFrameClock.traceEnabled()
        let began = traced ? (host?.now() ?? 0) : 0
        var spent: [String] = []
        LoomFrameCommit.beginSharedIfNeeded(shared)
        #if DEBUG || LOOM_TEST_CLOCK
        let deliveryOrder = manual ? snapshot.keys.sorted() : nil
        #endif
        func notify(_ id: Int, _ s: Subscriber) {
            if !LoomFrameClock.shouldDeliver(now: now, last: s.last, interval: s.interval) { return }
            let dt = s.last > 0 ? now - s.last : 0
            s.last = now
            let start = traced ? (host?.now() ?? 0) : 0
            s.tick(dt)
            if traced { spent.append("\(id)\(s.fast ? "f" : ""):\(String(format: "%.2f", ((host?.now() ?? 0) - start) * 1000))") }
        }
        #if DEBUG || LOOM_TEST_CLOCK
        if let deliveryOrder {
            for id in deliveryOrder { if let s = snapshot[id] { notify(id, s) } }
        } else {
            for (id, s) in snapshot { notify(id, s) }
        }
        #else
        for (id, s) in snapshot { notify(id, s) }
        #endif
        LoomFrameCommit.runDueWork()
        LoomFrameCommit.commitSharedIfNeeded(shared)
        if traced, (host?.now() ?? 0) - began > 0.005 {
            LoomFrameClock.trace?("frame.work total=\(String(format: "%.2f", ((host?.now() ?? 0) - began) * 1000))ms subscribers=\(spent.joined(separator: ","))")
        }
    }

    static func clampedFps(_ maxFps: Double, untrusted: Bool, untrustedCap: Double) -> Double {
        var fps = maxFps.isFinite ? max(0, maxFps) : 0
        if untrusted { fps = fps > 0 ? min(fps, untrustedCap) : untrustedCap }
        return fps
    }
}
