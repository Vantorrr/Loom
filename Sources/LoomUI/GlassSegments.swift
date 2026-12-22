import Foundation
import LoomCore
import LoomGeometry

public struct LoomCompactSegmentStyle: Equatable {
    let height: CGFloat
    let fontSize: CGFloat
    let minimumSlotWidth: CGFloat
    let titleInset: CGFloat
    let selectionInset: CGFloat
    let springDuration: TimeInterval
    let track: ColorRef
    let selection: ColorRef
    let inactiveText: ColorRef
    let rightToLeft: Bool

    public init(height: CGFloat, fontSize: CGFloat, minimumSlotWidth: CGFloat, titleInset: CGFloat,
                selectionInset: CGFloat, springDuration: TimeInterval, track: ColorRef, selection: ColorRef, inactiveText: ColorRef,
                rightToLeft: Bool = false) {
        self.height = height
        self.fontSize = fontSize
        self.minimumSlotWidth = minimumSlotWidth
        self.titleInset = titleInset
        self.selectionInset = selectionInset
        self.springDuration = springDuration
        self.track = track
        self.selection = selection
        self.inactiveText = inactiveText
        self.rightToLeft = rightToLeft
    }

    func slotWidths(_ labelSizes: [CGSize]) -> [CGFloat] {
        labelSizes.map { max(minimumSlotWidth, ceil($0.width) + titleInset * 2) }
    }
}

enum LoomSegmentsGeometry {
    static let height: CGFloat = 40
    static let compactHeight: CGFloat = 30
    static let lensInset: CGFloat = 3
    static let itemInset: CGFloat = 16
    static let overlappingItemInset: CGFloat = 12
    static let itemOverlap: CGFloat = 8
    static let iconSize: CGFloat = 18
    static let iconTitleSpacing: CGFloat = 2
    static let iconSpacing: CGFloat = 1

    static func iconsExtent(_ count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        return iconTitleSpacing + CGFloat(count) * iconSize + CGFloat(count - 1) * iconSpacing
    }

    static func iconX(textWidth: CGFloat, index: Int) -> CGFloat {
        textWidth + iconTitleSpacing + CGFloat(index) * (iconSize + iconSpacing)
    }

    static func itemSize(text: CGSize, iconCount: Int) -> CGSize {
        guard iconCount > 0 else { return text }
        return CGSize(width: text.width + iconsExtent(iconCount), height: max(text.height, iconSize))
    }

    static func overlappingFrames(labelWidths: [CGFloat], height: CGFloat) -> [CGRect] {
        var x: CGFloat = 0
        return labelWidths.map { labelWidth in
            let frame = CGRect(x: x, y: 0, width: labelWidth + overlappingItemInset * 2, height: height)
            x = frame.maxX - itemOverlap
            return frame
        }
    }

    static func nearestSlot(to x: CGFloat, frames: [CGRect]) -> Int? {
        frames.indices.min { abs(frames[$0].midX - x) < abs(frames[$1].midX - x) }
    }

    static func slotWidths(itemWidths: [CGFloat], availableWidth: CGFloat, paddingAllowance: CGFloat) -> [CGFloat]? {
        if itemWidths.isEmpty { return [] }
        let totalWidth = itemWidths.reduce(0, +)
        if totalWidth > availableWidth + paddingAllowance { return nil }
        let exactWidths: [CGFloat]
        if totalWidth > availableWidth {
            let paddingReduction = (totalWidth - availableWidth) / CGFloat(itemWidths.count)
            exactWidths = itemWidths.map { $0 - paddingReduction }
        } else {
            var remainingWidth = availableWidth
            var remainingCount = itemWidths.count
            var commonWidth = availableWidth
            for itemWidth in itemWidths.sorted(by: >) {
                commonWidth = remainingWidth / CGFloat(remainingCount)
                if itemWidth <= commonWidth { break }
                remainingWidth -= itemWidth
                remainingCount -= 1
            }
            exactWidths = itemWidths.map { max($0, commonWidth) }
        }
        var slotWidths: [CGFloat] = []
        var exactEdge: CGFloat = 0
        var edge: CGFloat = 0
        for (index, exactWidth) in exactWidths.enumerated() {
            exactEdge += exactWidth
            let nextEdge = index == exactWidths.count - 1 ? availableWidth : exactEdge.rounded()
            slotWidths.append(nextEdge - edge)
            edge = nextEdge
        }
        return slotWidths
    }

    static func isTinted(_ backdrop: Value) -> Bool {
        guard let tint = LoomGlassStyle.field(backdrop, "tint") else { return false }
        return tint != .null
    }

    static func glass(_ v: Value) -> Value {
        var fields: [String: Value] = [:]
        if case let .record(r) = v { fields = r.dictionary }
        fields["material"] = .string("glass")
        if fields["radius"] == nil && fields["cornerRadius"] == nil { fields["radius"] = .int(999) }
        return .record(fields)
    }

    static func selectionFrame(at position: CGFloat, slots: [CGRect]) -> CGRect {
        let clamped = min(max(position, 0), CGFloat(slots.count - 1))
        let lower = Int(clamped.rounded(.down))
        let upper = min(lower + 1, slots.count - 1)
        let progress = clamped - CGFloat(lower)
        let minX = slots[lower].minX + (slots[upper].minX - slots[lower].minX) * progress
        let width = slots[lower].width + (slots[upper].width - slots[lower].width) * progress
        return CGRect(x: minX, y: slots[lower].minY, width: width, height: slots[lower].height)
    }

    static func position(forCenterX x: CGFloat, slots: [CGRect]) -> CGFloat {
        let direction: CGFloat = (slots.first?.midX ?? 0) > (slots.last?.midX ?? 0) ? -1 : 1
        let centers = slots.map { $0.midX * direction }
        let position = x * direction
        for index in 0 ..< max(centers.count - 1, 0) where position < centers[index + 1] {
            return CGFloat(index) + max(0, position - centers[index]) / (centers[index + 1] - centers[index])
        }
        return CGFloat(max(centers.count - 1, 0))
    }

    static func mirroredFrames(_ frames: [CGRect], width: CGFloat, rightToLeft: Bool) -> [CGRect] {
        rightToLeft ? frames.map { CGRect(x: width - $0.maxX, y: $0.minY, width: $0.width, height: $0.height) } : frames
    }

    static func slotFrames(widths: [CGFloat], bounds: CGRect, slotInset: CGFloat, scrollOffset: CGFloat, controlHeight: CGFloat, rightToLeft: Bool) -> [CGRect] {
        var x = slotInset - scrollOffset
        return widths.map { width in
            let leading = rightToLeft ? bounds.width - x - width : x
            let slot = CGRect(x: leading, y: slotInset, width: width, height: controlHeight - slotInset * 2)
            x += width
            return slot
        }
    }

    static func controlHeight(compact: Bool, compactStyle: LoomCompactSegmentStyle?, boundsHeight: CGFloat) -> CGFloat {
        let natural = compactStyle?.height ?? (compact ? compactHeight : height)
        return boundsHeight > 0 ? min(natural, boundsHeight) : natural
    }

    static func maximumScrollOffset(overlapping: Bool, slotWidths: [CGFloat], availableWidth: CGFloat) -> CGFloat {
        overlapping ? 0 : max(0, slotWidths.reduce(0, +) - availableWidth)
    }

    static func revealedOffset(scrollOffset: CGFloat, slot: CGRect, boundsWidth: CGFloat, slotInset: CGFloat, availableWidth: CGFloat, rightToLeft: Bool) -> CGFloat {
        let leading = rightToLeft ? boundsWidth - slot.maxX : slot.minX
        var next = scrollOffset
        if leading < slotInset || slot.width > availableWidth {
            next += leading - slotInset
        } else if leading + slot.width > boundsWidth - slotInset {
            next += leading + slot.width - boundsWidth + slotInset
        }
        return next
    }

    static func clampedScroll(_ offset: CGFloat, maximum: CGFloat) -> CGFloat {
        min(max(0, offset), maximum)
    }

    static func wheelDelta(deltaX: CGFloat, deltaY: CGFloat, shift: Bool) -> CGFloat {
        shift && deltaX == 0 ? deltaY : deltaX
    }

    static func acceptsWheel(maximumScrollOffset: CGFloat, delta: CGFloat, deltaY: CGFloat) -> Bool {
        maximumScrollOffset > 0 && delta != 0 && abs(delta) >= abs(deltaY)
    }

    static func pressedIndex(at p: CGPoint, slots: [CGRect], compact: Bool, overlapping: Bool, rightToLeft: Bool) -> Int? {
        guard !slots.isEmpty else { return nil }
        if compact {
            return slots.firstIndex(where: { p.x >= $0.minX && p.x < $0.maxX })
        }
        if overlapping, let nearest = nearestSlot(to: p.x, frames: slots) {
            return nearest
        }
        return slots.firstIndex(where: { rightToLeft ? p.x >= $0.minX : p.x < $0.maxX }) ?? slots.count - 1
    }

    static func dragMoved(from start: CGPoint, to p: CGPoint, alreadyMoved: Bool, compact: Bool, bounds: CGRect) -> Bool {
        let outside = compact && !bounds.insetBy(dx: -24, dy: -24).contains(p)
        return alreadyMoved || abs(p.x - start.x) > 2 || abs(p.y - start.y) > 2 || outside
    }

    static func dragScrollOffset(startOffset: CGFloat, startX: CGFloat, currentX: CGFloat, rightToLeft: Bool) -> CGFloat {
        startOffset + (startX - currentX) * (rightToLeft ? -1 : 1)
    }

    static func dragPosition(pressedMidX: CGFloat, startX: CGFloat, currentX: CGFloat, slots: [CGRect]) -> CGFloat {
        position(forCenterX: pressedMidX + currentX - startX, slots: slots)
    }

    static func acceptsRelease(compact: Bool, overlapping: Bool, moved: Bool, bounds: CGRect, point: CGPoint) -> Bool {
        compact ? bounds.insetBy(dx: -24, dy: -24).contains(point) : overlapping || moved || bounds.contains(point)
    }

    static func selectedIndex(value: Double, count: Int, overlapping: Bool) -> Int? {
        guard count > 0 else { return nil }
        if overlapping {
            return Int(exactly: value.rounded(.towardZero)).flatMap { (0..<count).contains($0) ? $0 : nil }
        }
        if value.isNaN { return nil }
        let last = count - 1
        return value >= Double(last) ? last : Int(max(0, value))
    }

    static func clampedPosition(_ position: Double, count: Int) -> CGFloat {
        min(max(CGFloat(position), 0), CGFloat(max(0, count - 1)))
    }
}

enum LoomSegmentsTransition: Equatable {
    case immediate
    case easeOut(TimeInterval)
    case spring(TimeInterval)
}

enum LoomSegmentsLensTiming {
    static let growDuration: TimeInterval = 0.3
    static let travelDelay: TimeInterval = 0.1
    static let travelDuration: TimeInterval = 0.4
    static let minimumLift: TimeInterval = 0.35
    static let dropDuration: TimeInterval = 0.45
    static let restingBlurRadius: CGFloat = 16
    static let metalSpringDuration: TimeInterval = 0.34
    static let liftedInset = CGSize(width: -10, height: -8)

    static func shouldTravel(resting: CGRect?, target: CGRect?) -> Bool {
        guard let resting, let target else { return false }
        return abs(resting.midX - target.midX) > 1
    }

    static func remainingLift(started: Double, now: Double) -> Double {
        minimumLift - (now - started)
    }

    static func liftedFrame(_ frame: CGRect) -> CGRect {
        frame.insetBy(dx: liftedInset.width, dy: liftedInset.height)
    }
}

enum LoomSegmentsWheelAxis {
    case horizontal
    case vertical

    static let decision: CGFloat = 4

    static func resolve(travel: CGPoint) -> LoomSegmentsWheelAxis? {
        if abs(travel.x) >= decision || abs(travel.y) >= decision {
            return abs(travel.x) >= abs(travel.y) ? .horizontal : .vertical
        }
        return nil
    }
}
