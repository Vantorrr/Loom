import Foundation
import LoomCore

enum LoomKeyframePlayback {
    struct Target: Equatable {
        var carrier: String
        var hasLayer: Bool
        var flippedParent: Bool
        var holdsLastFrame: Bool

        static func play(_ carrier: String, hasLayer: Bool, flippedParent: Bool = true) -> Target {
            Target(carrier: carrier, hasLayer: hasLayer, flippedParent: flippedParent, holdsLastFrame: false)
        }

        static func hold(_ carrier: String, hasLayer: Bool, flippedParent: Bool = true) -> Target {
            Target(carrier: carrier, hasLayer: hasLayer, flippedParent: flippedParent, holdsLastFrame: true)
        }
    }

    static func bundledDocument(data: Data?) -> Document? {
        data.flatMap { try? Document(data: $0, limits: .bundled) }
    }

    @discardableResult
    static func play(handled: Bool, targets: [Target], apply: (Target) -> Bool, completion: (() -> Void)?) -> Bool {
        guard handled else {
            completion?()
            return false
        }
        var pending = completion
        var played = false
        for target in targets {
            guard target.hasLayer else { continue }
            if apply(target) {
                played = true
                pending = nil
            }
        }
        pending?()
        return played
    }
}
