import SwiftUI

/// Where a half-folded iPhone Duo's crease runs through a view. Fully open, the crease is flat and content may
/// cross it, so only an active division counts (Apple's ReservedRegion, iOS 27.1). Every other device, and every
/// earlier iOS, reads `.none`.
enum Fold {
    case none
    /// Book pose: the crease runs top to bottom, at this frame in the view's own coordinates.
    case vertical(CGRect)
    /// Laptop pose (the phone stood on a table, half open): the crease runs side to side.
    case horizontal(CGRect)

    static func of(_ proxy: GeometryProxy) -> Fold {
        if #available(iOS 27.1, *) {
            guard let crease = proxy.reservedRegions(kind: .division).first(where: \.isActive)?.frame,
                  !crease.isEmpty else { return .none }
            return crease.height >= crease.width ? .vertical(crease) : .horizontal(crease)
        }
        return .none
    }

    var verticalCrease: CGRect? {
        if case .vertical(let crease) = self { return crease }
        return nil
    }

    /// A value that changes when the crease appears, moves or goes, for `.animation(_:value:)`.
    var key: String {
        switch self {
        case .none: return "none"
        case .vertical(let r): return "v\(Int(r.minX))-\(Int(r.width))"
        case .horizontal(let r): return "h\(Int(r.minY))-\(Int(r.height))"
        }
    }
}
