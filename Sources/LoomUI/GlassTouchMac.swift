import AppKit
import LoomCore
import LoomGeometry

extension LoomSpring {
    static let liftOn = LoomSpring(mass: LoomGlassTouching.liftOnMass, stiffness: LoomGlassTouching.liftOnStiffness, damping: LoomGlassTouching.liftOnDamping)
    static let liftOff = LoomSpring(mass: LoomGlassTouching.liftOffMass, stiffness: LoomGlassTouching.liftOffStiffness, damping: LoomGlassTouching.liftOffDamping)

    static let pressScale: LoomSpring = {
        let spring = CASpringAnimation(keyPath: "transform")
        spring.mass = 5
        spring.stiffness = 900
        spring.damping = 88
        let rate = spring.settlingDuration / 0.3
        return LoomSpring(mass: 5, stiffness: 900 * rate * rate, damping: 88 * rate)
    }()
}

final class LoomGlassTouch {
    weak var element: Element?
    weak var view: LoomView?
    let start: CGPoint
    let external: ((Element, CATransform3D?, LoomGlassPressMotion) -> Bool)?
    static let key = LoomGlassTouching.key

    init(element: Element, start: CGPoint, external: ((Element, CATransform3D?, LoomGlassPressMotion) -> Bool)? = nil) {
        self.element = element
        self.start = start
        self.external = external
    }

    static func isInteractive(_ e: Element) -> Bool {
        LoomGlassTouching.isInteractive(e)
    }

    static func target(_ e: Element) -> Element? {
        LoomGlassTouching.target(e)
    }

    static func ancestorPressed(_ e: Element) -> Element? {
        LoomGlassTouching.ancestorPressed(e)
    }

    static func transform(size: CGSize, tracking: Bool, stretch: CGPoint) -> CATransform3D {
        LoomGlassTouching.pressTransform(size: size, tracking: tracking, stretch: stretch).quartz
    }

    static func apply(_ l: LoomLayer, _ press: CATransform3D?, spring: LoomSpring?) {
        l.pressTransform = press
        let style = l.owner.flatMap { Renderer.localTransform($0, $0.style, pose: true) } ?? CATransform3DIdentity
        let target = press.map { CATransform3DConcat(style, $0) } ?? style
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let from = l.presentation()?.transform ?? l.transform
        l.removeAnimation(forKey: key)
        l.transform = target
        if let spring, !CATransform3DEqualToTransform(from, target) {
            let curve = LoomCurve(kind: .spring(mass: Double(spring.mass), stiffness: Double(spring.stiffness), damping: Double(spring.damping)), duration: 0, delay: 0)
            let a = curve.animation(keyPath: "transform", from: NSValue(caTransform3D: from), to: NSValue(caTransform3D: target))
            a.fillMode = .both
            l.add(a, forKey: key)
        }
        CATransaction.commit()
        if let tier = l.surface?.hostedGlass?.group {
            Renderer.pressGlassMembers(of: l, in: tier, transform: press ?? CATransform3DIdentity, spring: spring)
        }
    }

    @discardableResult
    func update(_ p: CGPoint, tracking: Bool, animated: Bool) -> Bool {
        guard let e = element else { return false }
        if let external {
            let stretch = LoomGlassTouching.stretch(from: start, to: p, tracking: tracking)
            let press = tracking ? Self.transform(size: e.frame.size, tracking: true, stretch: stretch) : nil
            let motion: LoomGlassPressMotion = animated ? (tracking ? .liftOn : .liftOff) : .immediate
            return external(e, press, motion)
        }
        guard let l = e.renderObject as? LoomLayer else {
            if !tracking { view?.followGlassPress(e, press: nil, spring: nil) }
            return true
        }
        if LoomMetalGlass.usable, Self.isInteractive(e), let view, l.surface?.metalGlass != nil {
            view.renderer.metalPress(l, local: l.convert(p, from: view.content), tracking: tracking)
            return true
        }
        let stretch = LoomGlassTouching.stretch(from: start, to: p, tracking: tracking)
        let press = tracking && Self.isInteractive(e) ? Self.transform(size: l.bounds.size, tracking: true, stretch: stretch) : nil
        let spring: LoomSpring? = animated ? (tracking ? .liftOn : .liftOff) : nil
        LoomGlassTouch.apply(l, press, spring: spring)
        view?.followGlassPress(e, press: press, spring: spring)
        return true
    }
}

extension LoomView {
    @discardableResult
    public func pressGlass(id: String, transform: CATransform3D, spring: LoomSpring?) -> Bool {
        guard let element = glassElement(id: id), let layer = element.renderObject as? LoomLayer, let glass = layer.surface?.hostedGlass else { return false }
        if let tier = glass.group {
            Renderer.pressGlassMembers(of: layer, in: tier, transform: transform, spring: spring)
        } else {
            LoomGlassTouch.apply(layer, CATransform3DIsIdentity(transform) ? nil : transform, spring: spring)
        }
        followGlassPress(element, press: CATransform3DIsIdentity(transform) ? nil : transform, spring: spring)
        return true
    }
}
