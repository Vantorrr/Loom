import AppKit
import LoomCore

extension LoomIconSet {
    public func image(named name: String) -> LoomImage? {
        guard table.contains(name) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let hit = images[name] as? LoomImageBox { return hit.image }
        guard let vector = table.vector(named: name), let image = LoomImage(vector: vector, raster: raster) else { return nil }
        images[name] = LoomImageBox(image)
        return image
    }
}

private final class LoomImageBox {
    let image: LoomImage
    init(_ image: LoomImage) { self.image = image }
}
