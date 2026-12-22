import SwiftUI

/// Where a half-folded iPhone Duo's crease runs through a view. Fully open, the crease is flat and content may
/// cross it, so only an active division counts (Apple's ReservedRegion, iOS 27.1). Every other device, and every
/// earlier iOS, reads `.none`.
enum Fold: Equatable {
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

    /// Stood on a table: the height above the crease.
    var above: CGFloat? {
        if case .horizontal(let crease) = self { return crease.minY }
        return nil
    }

    /// Stood on a table: the height the crease itself takes.
    var gap: CGFloat {
        if case .horizontal(let crease) = self { return crease.height }
        return 0
    }

    /// Half open as a book: the crease's frame.
    var crease: CGRect? {
        if case .vertical(let crease) = self { return crease }
        return nil
    }

    var isActive: Bool {
        if case .none = self { return false }
        return true
    }
}

extension EnvironmentValues {
    /// The system stands its bars on the side of the screen here: a closed iPhone Duo, or an open one held sideways.
    /// Set by `readsSideBars()`; false on every other device.
    @Entry var barsOnSide = false
}

extension View {
    /// Gives the views inside `barsOnSide`.
    @ViewBuilder func readsSideBars() -> some View {
        if #available(iOS 27.1, *) {
            modifier(SideBars())
        } else {
            self
        }
    }
}

@available(iOS 27.1, *)
private struct SideBars: ViewModifier {
    @Environment(\.toolbarVerticalEdge) private var edge

    func body(content: Content) -> some View {
        content.environment(\.barsOnSide, edge != nil)
    }
}
