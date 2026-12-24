import Foundation

public enum FolderOrder {
    /// Live reorder: `id` takes `target`'s position (lands after it moving forward, before it moving back).
    public static func moving(_ id: UUID, onto target: UUID, in ids: [UUID]) -> [UUID] {
        guard id != target, let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target) else { return ids }
        var out = ids
        out.remove(at: from)
        out.insert(id, at: to)
        return out
    }

    /// Live reorder by place: `id` takes the place `point` is over. `places` is where each position sat when the drag
    /// began. The cards' own frames won't do: a card sliding out of the way is still under the finger for a while, so
    /// each move would swap the two back again.
    public static func moving(_ id: UUID, over point: CGPoint, places: [CGRect], in ids: [UUID]) -> [UUID] {
        guard let place = places.firstIndex(where: { $0.contains(point) }), ids.indices.contains(place) else { return ids }
        return moving(id, onto: ids[place], in: ids)
    }
}
