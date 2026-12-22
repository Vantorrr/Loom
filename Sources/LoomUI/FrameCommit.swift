import Foundation
import LoomCore
import LoomCoreAnimation

protocol LoomFrameCommitHost: AnyObject {
    func now() -> Double
    func isMainThread() -> Bool
    func runImmediate(refreshingShaders: Bool, _ action: () -> Void)
    func beginShared()
    func commitShared()
    func joinRunLoopCommit()
    func commitTransaction(_ work: () -> Void)
    func scheduleDrain(_ work: @escaping () -> Void)
    func scheduleTimed(after delay: Double, _ work: @escaping () -> Void)
    func releaseRetired()
    func releaseRetiredLater()
}

final class LoomPortableFrameCommitHost: LoomFrameCommitHost {
    func now() -> Double { Double(LoomTraceClock.uptimeNanoseconds()) / 1_000_000_000 }
    func isMainThread() -> Bool { Thread.isMainThread }
    func runImmediate(refreshingShaders: Bool, _ action: () -> Void) { action() }
    func beginShared() {}
    func commitShared() {}
    func joinRunLoopCommit() {}
    func commitTransaction(_ work: () -> Void) { work() }
    func scheduleDrain(_ work: @escaping () -> Void) { work() }
    func scheduleTimed(after delay: Double, _ work: @escaping () -> Void) { work() }
    func releaseRetired() {}
    func releaseRetiredLater() {}
}

enum LoomFrameCommit {
    static var host: LoomFrameCommitHost = LoomPortableFrameCommitHost()

    static func ready() {
        #if os(macOS)
        LoomFrameCommitCA.install()
        #endif
    }
    static var transaction = LoomAnimationTransaction()
    private static var deliveries: [() -> Void] = []
    private static var hostWork: [() -> Void] = []
    private static var refreshesShaders = false
    private static var frameWork: [() -> Void] = []
    private static var timedWork: [(due: Double, work: () -> Void)] = []
    private static var retiredLayers: [AnyObject] = []
    private static var frames = 0
    private static var drainScheduled = false
    private static var steppedSinceTick = false
    private static var depth = 0

    static var defers: Bool { ready(); return frames > 0 }
    static var hasPending: Bool { ready(); return !deliveries.isEmpty || !frameWork.isEmpty || !hostWork.isEmpty }
    static var queuesHostWork: Bool { ready(); return host.isMainThread() && ((frames > 0 && depth == 0) || !hostWork.isEmpty) }

    static func resetForTests() {
        transaction = LoomAnimationTransaction()
        deliveries = []
        hostWork = []
        refreshesShaders = false
        frameWork = []
        timedWork = []
        retiredLayers = []
        frames = 0
        drainScheduled = false
        steppedSinceTick = false
        depth = 0
        host = LoomPortableFrameCommitHost()
    }

    static func beginFrames() {
        ready()
        frames += 1
    }

    static func endFrames() {
        ready()
        frames -= 1
        if frames == 0 {
            host.releaseRetiredLater()
            scheduleTimedWork()
        }
        guard frames == 0, hasPending, !drainScheduled else { return }
        drainScheduled = true
        host.scheduleDrain {
            drainScheduled = false
            guard frames == 0 else { return }
            drainOwnTransaction()
        }
    }

    static func deliver(refreshingShaders: Bool = false, _ action: @escaping () -> Void) {
        ready()
        if frames > 0 || !deliveries.isEmpty {
            deliveries.append(action)
            if refreshingShaders { refreshesShaders = true }
            return
        }
        host.runImmediate(refreshingShaders: refreshingShaders, action)
    }

    static func perform(_ action: @escaping () -> Void) {
        ready()
        guard queuesHostWork else {
            action()
            return
        }
        hostWork.append(action)
    }

    static func retire(_ layer: AnyObject) {
        ready()
        guard frames > 0 else { return }
        if retiredLayers.isEmpty {
            frameWork.append {
                var releasing: [AnyObject] = []
                swap(&releasing, &retiredLayers)
            }
        }
        retiredLayers.append(layer)
    }

    static func deferWork(_ work: @escaping () -> Void) -> Bool {
        ready()
        guard frames > 0 else { return false }
        frameWork.append(work)
        return true
    }

    static func afterAnimations(timings: [(repeatCount: Float, repeatDuration: Double, autoreverses: Bool, speed: Float, beginTime: Double, duration: Double, convertedBegin: Double?)], _ work: @escaping () -> Void) -> Bool {
        ready()
        guard frames > 0 else { return false }
        let now = host.now()
        var due = now
        for animation in timings {
            guard animation.repeatCount == 0, animation.repeatDuration == 0, !animation.autoreverses, animation.speed > 0 else { return false }
            let start = animation.beginTime == 0 ? now : (animation.convertedBegin ?? animation.beginTime)
            due = max(due, start + animation.duration / Double(animation.speed))
        }
        timedWork.append((due, work))
        return true
    }

    static func inNextFrame(_ work: @escaping () -> Void) -> Bool {
        ready()
        guard frames > 0 else { return false }
        let now = host.now()
        var index = timedWork.endIndex
        while index > timedWork.startIndex, timedWork[index - 1].due > now { index -= 1 }
        timedWork.insert((now, work), at: index)
        return true
    }

    static func runDueWork() {
        ready()
        guard !timedWork.isEmpty else { return }
        let now = host.now()
        var due: [() -> Void] = []
        timedWork.removeAll { item in
            guard item.due <= now else { return false }
            due.append(item.work)
            return true
        }
        for work in due { work() }
    }

    private static func scheduleTimedWork() {
        let pending = timedWork
        timedWork = []
        for item in pending {
            host.scheduleTimed(after: max(0, item.due - host.now()), item.work)
        }
    }

    static func frame(bracket: Bool = false, drains: Bool = true, _ step: () -> Void) {
        ready()
        guard depth == 0, drains else {
            depth += 1
            step()
            depth -= 1
            return
        }
        host.releaseRetired()
        steppedSinceTick = true
        depth += 1
        defer { depth -= 1 }
        host.joinRunLoopCommit()
        guard bracket || hasPending else {
            step()
            return
        }
        host.commitTransaction {
            drain()
            step()
        }
    }

    static func tick(active: Bool, _ step: () -> Void) {
        ready()
        defer { steppedSinceTick = false }
        if active || (!steppedSinceTick && hasPending) {
            frame(bracket: true, step)
        } else {
            step()
        }
    }

    private static func drainOwnTransaction() {
        guard hasPending else { return }
        host.commitTransaction(drain)
    }

    static func drain() {
        runDueWork()
        if !frameWork.isEmpty {
            var work: [() -> Void] = []
            swap(&work, &frameWork)
            for w in work { w() }
        }
        if !hostWork.isEmpty {
            var work: [() -> Void] = []
            swap(&work, &hostWork)
            for w in work { w() }
        }
        guard !deliveries.isEmpty else { return }
        var taken: [() -> Void] = []
        swap(&taken, &deliveries)
        let shaders = refreshesShaders
        refreshesShaders = false
        host.runImmediate(refreshingShaders: shaders) {
            for a in taken { a() }
        }
    }

    static func beginSharedIfNeeded(_ shared: Bool) {
        if shared { host.beginShared() }
    }

    static func commitSharedIfNeeded(_ shared: Bool) {
        if shared { host.commitShared() }
    }
}

enum LoomRetiredContents {
    private static var retired: [Any] = []
    private static var hopScheduled = false
    static var releaseHook: (([Any]) -> Void)?
    static var hopHook: ((@escaping () -> Void) -> Void)?

    static func retire(_ contents: Any?) {
        guard LoomFrameCommit.defers, let old = contents else { return }
        retired.append(old)
    }

    static func releaseLater() {
        guard !retired.isEmpty, !hopScheduled else { return }
        hopScheduled = true
        let hop = hopHook ?? { work in work() }
        hop {
            hopScheduled = false
            release()
        }
    }

    static func release() {
        guard !retired.isEmpty else { return }
        var taken: [Any] = []
        swap(&taken, &retired)
        if let releaseHook {
            releaseHook(taken)
        }
    }

    static var pendingCount: Int { retired.count }
}
