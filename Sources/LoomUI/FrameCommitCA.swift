import AppKit
import LoomCoreAnimation
import LoomCoreAnimationCA

final class LoomMacFrameCommitHost: LoomFrameCommitHost {
    func now() -> Double { CACurrentMediaTime() }
    func isMainThread() -> Bool { Thread.isMainThread }

    func runImmediate(refreshingShaders: Bool, _ action: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        action()
        CATransaction.commit()
        if refreshingShaders, LoomShaders.live > 0 { LoomShaders.contentsChanged() }
        if refreshingShaders { LoomPanelContents.contentsChanged() }
    }

    func beginShared() { CATransaction.begin() }
    func commitShared() { CATransaction.commit() }
    func joinRunLoopCommit() { CATransaction.setValue(true, forKey: "loom.frame") }
    func commitTransaction(_ work: () -> Void) { LoomFrameCommit.transaction.commit(work) }

    func scheduleDrain(_ work: @escaping () -> Void) {
        DispatchQueue.main.async(execute: work)
    }

    func scheduleTimed(after delay: Double, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func releaseRetired() { LoomRetiredContents.release() }
    func releaseRetiredLater() { LoomRetiredContents.releaseLater() }
}

enum LoomFrameCommitCA {
    static let installed: Bool = {
        LoomFramePacingCA.install()
        LoomFrameCommit.host = LoomMacFrameCommitHost()
        LoomRetiredContents.hopHook = { work in DispatchQueue.main.async(execute: work) }
        LoomRetiredContents.releaseHook = { taken in
            LoomRetiredContents.queue.async { withExtendedLifetime(taken) {} }
        }
        return true
    }()

    static func install() { _ = installed }
}

extension LoomFrameCommit {
    static func retire(_ layer: CALayer) {
        LoomFrameCommitCA.install()
        retire(layer as AnyObject)
    }

    static func afterAnimations(on layer: CALayer, keys: [String], _ work: @escaping () -> Void) -> Bool {
        LoomFrameCommitCA.install()
        guard defers else { return false }
        let now = CACurrentMediaTime()
        var timings: [(repeatCount: Float, repeatDuration: Double, autoreverses: Bool, speed: Float, beginTime: Double, duration: Double, convertedBegin: Double?)] = []
        for key in keys {
            guard let animation = layer.animation(forKey: key) else { continue }
            let converted = animation.beginTime == 0 ? nil : layer.convertTime(animation.beginTime, to: nil)
            timings.append((animation.repeatCount, animation.repeatDuration, animation.autoreverses, animation.speed, animation.beginTime, animation.duration, converted))
        }
        _ = now
        return afterAnimations(timings: timings, work)
    }
}

extension LoomRetiredContents {
    static let queue = DispatchQueue(label: "loom.retired-contents", qos: .userInteractive)

    static func retire(_ layer: CALayer) {
        retire(layer.contents)
    }
}

extension LoomView {
    private static var appearanceCompletions: [() -> Void]?
    public static var isReplacingAppearance: Bool { appearanceCompletions != nil }

    public static func afterAppearanceChange(_ action: @escaping () -> Void) {
        if isReplacingAppearance { appearanceCompletions?.append(action) } else { action() }
    }

    public static func replaceAppearance(_ changes: () -> Void) {
        precondition(Thread.isMainThread)
        guard !isReplacingAppearance else { return changes() }
        LoomFrameCommitCA.install()
        LoomFrameCommit.frame(bracket: true) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            appearanceCompletions = []
            changes()
            while let completions = appearanceCompletions, !completions.isEmpty {
                appearanceCompletions = []
                completions.forEach { $0() }
            }
            appearanceCompletions = nil
            CATransaction.commit()
        }
    }

    public static func beginFrameBatching() {
        LoomFrameCommitCA.install()
        LoomFrameCommit.beginFrames()
    }

    public static func endFrameBatching() { LoomFrameCommit.endFrames() }

    public static func performOnScrollFrame(_ action: @escaping () -> Void) { LoomFrameCommit.perform(action) }
}
