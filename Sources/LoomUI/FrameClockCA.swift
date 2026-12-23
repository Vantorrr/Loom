import AppKit
import LoomCore
import LoomCoreAnimation

final class LoomMacFrameClockHost: NSObject, LoomFrameClockHost {
    weak var view: NSView?
    private var link: AnyObject?
    private var observers: [NSObjectProtocol] = []
    private weak var observedWindow: NSWindow?
    private weak var animationLayer: CALayer?
    weak var clock: LoomFrameClock?

    init(view: NSView) {
        self.view = view
    }

    var playbackActive: Bool {
        (view as? LoomView)?.playbackActive ?? true
    }

    var platformVisible: Bool {
        guard let view = view, let window = view.window else { return false }
        return (LoomFrameClock.assumeVisible || window.occlusionState.contains(.visible))
            && !window.isMiniaturized && !view.isHiddenOrHasHiddenAncestor && !view.bounds.isEmpty
    }

    var screenRate: Float {
        Float(view?.window?.screen?.loomMaximumFramesPerSecond ?? 60)
    }

    var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    func now() -> Double { CACurrentMediaTime() }

    func startLink(_ clock: LoomFrameClock) -> Bool {
        self.clock = clock
        guard #available(macOS 14.0, *), let view = view else { return false }
        let link = view.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        updateLinkRate(clock)
        return true
    }

    func stopLink() {
        if #available(macOS 14.0, *), let link = link as? CADisplayLink { link.invalidate() }
        link = nil
    }

    func updateLinkRate(_ clock: LoomFrameClock) {
        if #available(macOS 14.0, *), let link = link as? CADisplayLink {
            let range = clock.frameRateRange
            if link.preferredFrameRateRange != range { link.preferredFrameRateRange = range }
        }
    }

    func observeWindow(_ clock: LoomFrameClock?) {
        self.clock = clock
        let window = clock == nil ? nil : view?.window
        guard window !== observedWindow else { return }
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        observedWindow = window
        guard let window = window else { return }
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification, NSWindow.didChangeScreenNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in self?.clock?.refresh() })
        }
    }

    func setAnimationsPaused(_ paused: Bool) {
        guard let layer = animationLayer else { return }
        if paused { LoomView.pause(layer) } else { LoomView.resume(layer) }
    }

    func bindAnimationLayer(_ layer: CALayer?) {
        animationLayer = layer
    }

    @available(macOS 14.0, *)
    @objc private func step(_ link: CADisplayLink) {
        clock?.linkStep(timestamp: link.timestamp, targetTimestamp: link.targetTimestamp)
    }
}

extension LoomFrameClock {
    convenience init(view: NSView) {
        LoomFrameCommitCA.install()
        LoomFrameClock.traceEnabled = { LoomGlideTrace.enabled }
        LoomFrameClock.trace = { LoomGlideTrace.log($0) }
        #if DEBUG
        LoomFrameClock.debugLog = { NSLog("%@", $0) }
        #endif
        let host = LoomMacFrameClockHost(view: view)
        self.init(host: host)
        host.clock = self
    }

    func pauseAnimationsWhenHidden(in layer: CALayer?) {
        (host as? LoomMacFrameClockHost)?.bindAnimationLayer(layer)
        pauseAnimationsWhenHidden(in: layer as AnyObject?)
    }

    #if DEBUG || LOOM_TEST_CLOCK
    var manualShaders: LoomShaderSet? {
        get { manualShaderBox as? LoomShaderSet }
        set { manualShaderBox = newValue }
    }
    #endif

    @available(macOS 12.0, *)
    static func steadyRange(_ rate: Float) -> CAFrameRateRange {
        let choice = steadyRate(rate)
        return CAFrameRateRange(minimum: choice.minimum, maximum: choice.maximum, preferred: choice.preferred)
    }

    @available(macOS 12.0, *)
    static func fastRange(screenRate: Float, lowPower: Bool) -> CAFrameRateRange? {
        guard let choice = fastRate(screenRate: screenRate, lowPower: lowPower) else { return nil }
        return CAFrameRateRange(minimum: choice.minimum, maximum: choice.maximum, preferred: choice.preferred)
    }

    @available(macOS 12.0, *)
    var frameRateRange: CAFrameRateRange {
        if let choice = frameRateChoice {
            return CAFrameRateRange(minimum: choice.minimum, maximum: choice.maximum, preferred: choice.preferred)
        }
        return .default
    }
}

extension LoomView: LoomFrameDriver {
    static let untrustedFrameRate: Double = 30

    public func loomFrames(maxFps: Double, _ tick: @escaping (Double) -> Void) -> () -> Void {
        let clock = frameClock ?? LoomFrameClock(view: self)
        frameClock = clock
        let fps = LoomFrameClock.clampedFps(maxFps, untrusted: trust == .untrusted, untrustedCap: LoomView.untrustedFrameRate)
        return clock.add(maxFps: fps, tick)
    }

    public func loomPauseAnimationsWhenHidden(in layer: CALayer?) {
        if frameClock == nil, layer != nil { frameClock = LoomFrameClock(view: self) }
        frameClock?.pauseAnimationsWhenHidden(in: layer)
    }

    func loomScrollFrames(_ tick: @escaping (Double) -> Void) -> () -> Void {
        let clock = frameClock ?? LoomFrameClock(view: self)
        frameClock = clock
        return clock.add(maxFps: 0, fast: true, tick)
    }

    var canDeferToFrames: Bool {
        guard #available(macOS 14.0, *) else { return false }
        return loomIsVisible
    }

    public var frameClockRunning: Bool { frameClock?.isRunning ?? false }

    public var frameClockDivisor: Int { frameClock?.rateDivisor ?? 1 }

    public var frameClockPacingTransitions: Int { frameClock?.pacer.transitions ?? 0 }

    public func noteSkippedFrame() {
        guard let clock = frameClock, clock.framePeriod > 0 else { return }
        clock.noteWork(clock.framePeriod)
    }

    public static var frameRateMode: LoomFrameRateMode {
        get { LoomFramePacing.mode }
        set { LoomFramePacing.mode = newValue }
    }

    @_spi(LoomBench) public static var benchFrameRate: Int? {
        get { LoomFrameClock.benchRate }
        set { LoomFrameClock.benchRate = newValue.map { min(max($0, 1), 240) } }
    }

    public static var frameClockProbe: ((LoomFrameSample) -> Void)? {
        get { LoomFramePacing.probe }
        set { LoomFramePacing.probe = newValue }
    }

    public var loomIsVisible: Bool {
        guard playbackActive else { return false }
        if let clock = frameClock { return clock.isVisible }
        guard let window else { return false }
        return (LoomFrameClock.assumeVisible || window.occlusionState.contains(.visible)) && !window.isMiniaturized && !isHiddenOrHasHiddenAncestor && !bounds.isEmpty
    }

    public static var framesIgnoreOcclusion: Bool {
        get { LoomFrameClock.assumeVisible }
        set { LoomFrameClock.assumeVisible = newValue }
    }
}
