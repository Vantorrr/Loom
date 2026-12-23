import AppKit
import LoomCoreAnimation

enum LoomFramePacingCA {
    private static var observers: [NSObjectProtocol] = []
    private static let installed: Bool = {
        LoomFramePacing.observeSystemHook = { observeSystem() }
        LoomFramePacing.readSystemHook = { readSystem() }
        return true
    }()

    static func install() {
        _ = installed
    }

    static func observeSystem() {
        install()
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { _ in readSystem() })
        if #available(macOS 12.0, *) {
            observers.append(center.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in readSystem() })
        }
        readSystem()
    }

    static func readSystem() {
        let info = ProcessInfo.processInfo
        let hot = info.thermalState == .serious || info.thermalState == .critical
        LoomFramePacing.systemCapped = LoomFramePacing.capped(thermalSeriousOrCritical: hot, lowPower: info.loomLowPowerMode)
    }
}
