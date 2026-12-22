import Foundation
import LoomCoreAnimation

public enum LoomFrameRateMode: Equatable {
    case auto
    case native
    case fixed(Double)

    init?(setting: String?) {
        guard let setting = setting?.lowercased() else { return nil }
        switch setting {
        case "auto": self = .auto
        case "native", "max": self = .native
        default:
            guard let rate = Double(setting), rate > 0 else { return nil }
            self = rate >= 120 ? .native : .fixed(rate)
        }
    }

    func divisor(top: Double) -> Int? {
        switch self {
        case .auto: return nil
        case .native: return 1
        case .fixed(let rate): return min(LoomFramePacer.lowest, max(1, Int((top / rate).rounded())))
        }
    }
}

public struct LoomFrameSample {
    public let timestamp: Double
    public let target: Double
    public let start: Double
    public let end: Double
    public let nativeRate: Double
    public let divisor: Int
    public var reason = "none"
    public var missedFrames = 0
    public var overrunFrames = 0
    public var overdueFrames = 0
    public var hotFrames = 0
    public var paced = false
    public var capped = false
}

enum LoomFramePacing {
    static let topRate: Float = 120
    static let pacedScreenRate: Float = 80

    static var mode: LoomFrameRateMode = LoomFrameRateMode(setting: ProcessInfo.processInfo.environment["LOOM_FRAME_RATE"]) ?? .auto {
        didSet { if mode != oldValue { generation &+= 1 } }
    }

    static var systemCapped = false {
        didSet { if systemCapped != oldValue { generation &+= 1 } }
    }

    private(set) static var generation = 0
    static var probe: ((LoomFrameSample) -> Void)?
    static var observeSystemHook: (() -> Void)?
    static var readSystemHook: (() -> Void)?

    static func observeSystem() {
        observeSystemHook?()
    }

    static func readSystem() {
        readSystemHook?()
    }

    static func capped(thermalSeriousOrCritical: Bool, lowPower: Bool) -> Bool {
        thermalSeriousOrCritical || lowPower
    }

    static func bumpGeneration() {
        generation &+= 1
    }
}
