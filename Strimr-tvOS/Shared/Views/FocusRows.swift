import UIKit

/// A line of controls that up and down never skip.
struct FocusRow {
    let view: UIView
    /// Where the row is entered, such as the selected season. Without one, tvOS picks the nearest control.
    var entry: UIView?
    /// Entered at its first control from above and below, such as Play, even when that reverses a move from another
    /// one.
    var alwaysStartsAtFirst = false
}

/// A header above rows of cards that tells its own rows apart, from top to bottom.
protocol FocusRowsProviding: UIViewController {
    var focusRows: [FocusRow] { get }
}

/// tvOS looks for focus straight above or below, past any row that has nothing there: up from a card on the right skips
/// the season buttons on the left. This picks the neighboring row instead.
@MainActor
final class FocusRowMemory {
    private let lastFocused = NSMapTable<UIView, UIView>.weakToWeakObjects()

    func remember(_ focused: UIView?, in rows: [FocusRow]) {
        guard let focused, let row = rows.first(where: { focused.isDescendant(of: $0.view) }) else { return }
        lastFocused.setObject(focused, forKey: row.view)
    }

    func target(in row: FocusRow) -> UIView? {
        let remembered = lastFocused.object(forKey: row.view)
        return [row.entry, remembered].compactMap(\.self).first {
            $0.isDescendant(of: row.view) && FocusBacktrack.isAvailable($0)
        } ?? Self.firstFocusable(in: row.view)
    }

    static func firstFocusable(in view: UIView) -> UIView? {
        if !(view is UIScrollView), FocusBacktrack.isAvailable(view) {
            return view
        }
        return view.subviews.lazy.compactMap(firstFocusable).first
    }
}
