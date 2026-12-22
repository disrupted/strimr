import UIKit

/// A line of controls on a screen, as `FocusCoordinator` sees it.
@MainActor
struct FocusRow {
    enum Entry {
        /// The control tvOS picks, or the last used one when tvOS would skip the row.
        case nearest
        /// The main action, such as Play.
        case first
        /// The selected item, such as a season.
        case selected(UIView?)
    }

    enum Target {
        case view(UIView)
        /// Nothing here takes focus, so moves go on to the next row.
        case empty
        /// tvOS decides, such as when the cells are not loaded yet.
        case system
    }

    enum Content {
        case views([UIView])
        case cells(contains: (UIView) -> Bool, target: () -> Target)
    }

    let content: Content
    let entry: Entry
    /// Whether a move stays inside, for a row that has several lines of cells.
    let keeps: (UIView, UIFocusHeading) -> Bool
    /// Moves down go on to the next row, for controls that belong to the content below them.
    var isPassedGoingDown = false

    init(_ views: UIView..., entry: Entry = .nearest) {
        content = .views(views)
        self.entry = entry
        keeps = { _, _ in false }
    }

    init(
        contains: @escaping (UIView) -> Bool,
        keeps: @escaping (UIView, UIFocusHeading) -> Bool = { _, _ in false },
        entry: Entry = .nearest,
        target: @escaping () -> Target,
    ) {
        content = .cells(contains: contains, target: target)
        self.entry = entry
        self.keeps = keeps
    }

    func contains(_ view: UIView) -> Bool {
        switch content {
        case let .views(views): views.contains(where: view.isDescendant(of:))
        case let .cells(contains, _): contains(view)
        }
    }
}

extension FocusRow {
    /// A section of cells: a line of cards, a list or a grid. Moves inside it stay with tvOS.
    static func section(
        _ section: Int,
        of collectionView: UICollectionView,
        lastFocused: @escaping () -> IndexPath? = { nil },
    ) -> FocusRow {
        let indexPath = { [weak collectionView] (view: UIView) -> IndexPath? in
            sequence(first: view, next: \.superview).lazy.compactMap { $0 as? UICollectionViewCell }
                .compactMap { collectionView?.indexPath(for: $0) }.first { $0.section == section }
        }
        return FocusRow(
            contains: { indexPath($0) != nil },
            keeps: { [weak collectionView] view, heading in
                guard let collectionView, let current = indexPath(view) else { return false }
                let edge = heading == .up ? 0 : collectionView.numberOfItems(inSection: section) - 1
                guard let frame = collectionView.layoutAttributesForItem(at: current)?.frame,
                      let edgeFrame = collectionView
                          .layoutAttributesForItem(at: IndexPath(item: edge, section: section))?.frame
                else { return false }
                return heading == .up ? frame.minY > edgeFrame.minY + 1 : frame.minY < edgeFrame.minY - 1
            },
            target: { [weak collectionView] in
                guard let collectionView else { return .system }
                let visible = collectionView.indexPathsForVisibleItems.filter { $0.section == section }.sorted()
                let candidates = [lastFocused()].compactMap(\.self).filter(visible.contains) + visible
                return candidates.lazy.compactMap(collectionView.cellForItem).first.map(Target.view) ?? .system
            },
        )
    }
}

/// A controller that shows its rows inside another one, which coordinates the focus.
protocol FocusRowsProviding: UIViewController {
    var focusRows: [FocusRow] { get }
}

extension UISegmentedControl {
    /// The segment UIKit itself would focus.
    var selectedSegmentView: UIView? {
        preferredFocusEnvironments.first as? UIView
    }
}
