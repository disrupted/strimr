import SwiftUI
import UIKit

/// Scrolls a `CardGrid` from outside, for controls that stay in SwiftUI next to it.
@MainActor
final class CardGridScroller {
    fileprivate weak var controller: CardGridController?

    func scrollTo(index: Int) {
        controller?.scrollTo(index: index)
    }
}

/// Grid of media cards that fills its screen, under an optional SwiftUI header that scrolls with it. Empty and error
/// states stay with the SwiftUI screen around it.
struct CardGrid<Header: View>: View {
    private let entries: [LibraryBrowseItem?]
    private let shape: MediaCardCell.Shape
    private let isLoading: Bool
    private let topInset: CGFloat
    private let headerSpacing: CGFloat
    private let resetID: Int
    private let scroller: CardGridScroller?
    private let onSelect: (MediaDisplayItem) -> Void
    private let onSelectFolder: ((LibraryBrowseFolderItem) -> Void)?
    private let onItemAppeared: ((MediaDisplayItem) -> Void)?
    private let onIndexAppeared: ((Int) -> Void)?
    private let header: Header

    @State private var menu = MediaCardMenuController()
    @State private var scroll = CardScroll()
    @State private var headerHeight: CGFloat = 0

    private var hasHeader: Bool {
        Header.self != EmptyView.self
    }

    init(
        items: [MediaDisplayItem],
        shape: MediaCardCell.Shape = .portrait,
        isLoading: Bool = false,
        topInset: CGFloat = 48,
        headerSpacing: CGFloat = 48,
        onSelect: @escaping (MediaDisplayItem) -> Void,
        onItemAppeared: ((MediaDisplayItem) -> Void)? = nil,
        @ViewBuilder header: () -> Header = { EmptyView() },
    ) {
        entries = items.map(LibraryBrowseItem.media)
        self.shape = shape
        self.isLoading = isLoading
        self.topInset = topInset
        self.headerSpacing = headerSpacing
        resetID = 0
        scroller = nil
        self.onSelect = onSelect
        onSelectFolder = nil
        self.onItemAppeared = onItemAppeared
        onIndexAppeared = nil
        self.header = header()
    }

    /// For a list loaded in pages out of order: positions without an entry show a placeholder card.
    init(
        entriesByIndex: [Int: LibraryBrowseItem],
        count: Int,
        isLoading: Bool = false,
        topInset: CGFloat = 48,
        headerSpacing: CGFloat = 48,
        resetID: Int = 0,
        scroller: CardGridScroller? = nil,
        onSelect: @escaping (MediaDisplayItem) -> Void,
        onSelectFolder: ((LibraryBrowseFolderItem) -> Void)? = nil,
        onIndexAppeared: ((Int) -> Void)? = nil,
        @ViewBuilder header: () -> Header = { EmptyView() },
    ) {
        entries = (0 ..< count).map { entriesByIndex[$0] }
        shape = .portrait
        self.isLoading = isLoading
        self.topInset = topInset
        self.headerSpacing = headerSpacing
        self.resetID = resetID
        self.scroller = scroller
        self.onSelect = onSelect
        self.onSelectFolder = onSelectFolder
        onItemAppeared = nil
        self.onIndexAppeared = onIndexAppeared
        self.header = header()
    }

    var body: some View {
        ZStack(alignment: .top) {
            CardGridRepresentable(grid: self, menu: menu, scroll: scroll)
            if hasHeader {
                header
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, CardGridController.margin)
                    .padding(.top, topInset)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { headerHeight = $0 }
                    .followsScroll(of: scroll)
            }
        }
        .mediaCardMenuPresentation(menu)
    }

    fileprivate func update(_ controller: CardGridController, showsLabels: Bool, posterSize: PosterSize) {
        let targetCardWidth = switch shape {
        case .portrait, .round: posterSize.gridCardWidth
        case .landscape,
             .episode: LayoutMetrics.cardSize(for: .landscape, sizeClass: nil, posterScale: posterSize.scale).width
        }
        scroller?.controller = controller
        controller.topInset = topInset
        controller.headerSpacing = headerSpacing
        controller.onSelect = onSelect
        controller.onSelectFolder = onSelectFolder
        controller.onItemAppeared = onItemAppeared
        controller.onIndexAppeared = onIndexAppeared
        controller.update(
            headerHeight: hasHeader ? headerHeight : 0,
            entries: entries,
            shape: shape,
            isLoading: isLoading,
            resetID: resetID,
            showsLabels: showsLabels,
            targetCardWidth: targetCardWidth,
        )
    }
}

private struct CardGridRepresentable<Header: View>: UIViewControllerRepresentable {
    let grid: CardGrid<Header>
    let menu: MediaCardMenuController
    let scroll: CardScroll

    func makeUIViewController(context _: Context) -> CardGridController {
        CardGridController()
    }

    func updateUIViewController(_ controller: CardGridController, context: Context) {
        let interface = context.environment[SettingsManager.self]?.interface
        controller.environment = context.environment
        controller.menu = menu
        controller.scroll = scroll
        grid.update(
            controller,
            showsLabels: interface?.showsCardLabels ?? true,
            posterSize: interface?.posterSize ?? .medium,
        )
    }
}

final class CardGridController: UIViewController, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching {
    private nonisolated enum Section: Hashable {
        case header
        case grid
    }

    private nonisolated enum Item: Hashable {
        case header
        case entry(String)
        case placeholder(Int)
    }

    static let margin: CGFloat = 48
    private static let spacing: CGFloat = 32
    private static let skeletonCount = 18

    var environment = EnvironmentValues()
    var menu: MediaCardMenuController?
    var topInset: CGFloat = 48
    var headerSpacing: CGFloat = 48
    var onSelect: ((MediaDisplayItem) -> Void)?
    var onSelectFolder: ((LibraryBrowseFolderItem) -> Void)?
    var onItemAppeared: ((MediaDisplayItem) -> Void)?
    var onIndexAppeared: ((Int) -> Void)?
    var scroll: CardScroll?

    private var entriesByID: [String: LibraryBrowseItem] = [:]
    private var resetID = 0
    private var targetCardWidth: CGFloat = 200
    private var style = MediaCardCell.Style(cardWidth: 200)
    private var prefetches: [String: Task<Void, Never>] = [:]
    private lazy var collectionView: UICollectionView = CardCollectionView(
        frame: .zero, collectionViewLayout: makeLayout(),
    )
    private var headerHeight: CGFloat = 0
    private lazy var dataSource = UICollectionViewDiffableDataSource<Section, Item>(
        collectionView: collectionView,
    ) { [weak self] collectionView, indexPath, item in
        if item == .header {
            return collectionView.dequeueReusableCell(withReuseIdentifier: "header", for: indexPath)
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "card", for: indexPath)
        if let self, let cell = cell as? MediaCardCell {
            configure(cell, with: item)
        }
        return cell
    }

    private lazy var focusCoordinator = FocusCoordinator(self)

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        focusCoordinator.target.map { [$0] } ?? super.preferredFocusEnvironments
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        focusCoordinator.allows(context) && super.shouldUpdateFocus(in: context)
    }

    override func loadView() {
        view = focusCoordinator.makePageView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.prefetchDataSource = self
        collectionView.clipsToBounds = false
        collectionView.register(MediaCardCell.self, forCellWithReuseIdentifier: "card")
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "header")
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
    }

    /// The tab bar follows the scroll view of its content, which UIKit cannot find inside a hosted controller.
    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        var controller: UIViewController? = self
        while let current = controller, !(current is UITabBarController) {
            current.setContentScrollView(collectionView)
            controller = current.parent
        }
    }

    func update(
        headerHeight: CGFloat,
        entries: [LibraryBrowseItem?],
        shape: MediaCardCell.Shape,
        isLoading: Bool,
        resetID: Int,
        showsLabels: Bool,
        targetCardWidth: CGFloat,
    ) {
        loadViewIfNeeded()
        if headerHeight.rounded(.up) != self.headerHeight {
            self.headerHeight = headerHeight.rounded(.up)
            collectionView.collectionViewLayout.invalidateLayout()
        }

        var newEntriesByID: [String: LibraryBrowseItem] = [:]
        var items: [Item] = []
        var changed: [Item] = []
        items.reserveCapacity(entries.count)
        for (index, entry) in entries.enumerated() {
            guard let entry, newEntriesByID.updateValue(entry, forKey: entry.id) == nil else {
                items.append(.placeholder(index))
                continue
            }
            items.append(.entry(entry.id))
            if let previous = entriesByID[entry.id], previous != entry {
                changed.append(.entry(entry.id))
            }
        }
        entriesByID = newEntriesByID

        var newStyle = style
        newStyle.showsLabels = showsLabels
        newStyle.shape = shape
        let restyled = newStyle != style || targetCardWidth != self.targetCardWidth
        style = newStyle
        self.targetCardWidth = targetCardWidth

        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        if self.headerHeight > 0 {
            snapshot.appendSections([.header])
            snapshot.appendItems([.header])
        }
        snapshot.appendSections([.grid])
        if items.isEmpty, isLoading {
            snapshot.appendItems((0 ..< Self.skeletonCount).map(Item.placeholder))
        } else {
            snapshot.appendItems(items)
            snapshot.reconfigureItems(changed)
        }
        dataSource.apply(snapshot, animatingDifferences: false)
        if restyled {
            collectionView.collectionViewLayout.invalidateLayout()
            reconfigureVisibleItems()
        }
        if resetID != self.resetID {
            self.resetID = resetID
            collectionView.setContentOffset(
                CGPoint(x: 0, y: -collectionView.adjustedContentInset.top),
                animated: false,
            )
        }
    }

    func scrollTo(index: Int) {
        guard let section = dataSource.snapshot().indexOfSection(.grid),
              index < collectionView.numberOfItems(inSection: section)
        else { return }
        collectionView.scrollToItem(at: IndexPath(item: index, section: section), at: .top, animated: true)
    }

    // MARK: Layout

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, layoutEnvironment in
            guard let self else { return nil }
            if dataSource.sectionIdentifier(for: index) == .header {
                return headerSection()
            }
            return section(width: layoutEnvironment.container.effectiveContentSize.width)
        }
    }

    private func headerSection() -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1),
            heightDimension: .absolute(max(1, headerHeight)),
        )
        return NSCollectionLayoutSection(group: .horizontal(
            layoutSize: size,
            subitems: [NSCollectionLayoutItem(layoutSize: size)],
        ))
    }

    private func section(width: CGFloat) -> NSCollectionLayoutSection {
        let grid = PosterGridLayout(
            availableWidth: width - Self.margin * 2,
            targetWidth: targetCardWidth,
            spacing: Self.spacing,
        )
        if grid.cardWidth != style.cardWidth {
            style.cardWidth = grid.cardWidth
            // Cells configured during an earlier layout pass still have the previous width.
            DispatchQueue.main.async { [weak self] in
                self?.reconfigureVisibleItems()
            }
        }
        let height = style.cellHeight
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .absolute(grid.cardWidth),
            heightDimension: .absolute(height),
        ))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(height)),
            repeatingSubitem: item,
            count: grid.columnCount,
        )
        group.interItemSpacing = .fixed(Self.spacing)
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = Self.spacing
        section.contentInsets = NSDirectionalEdgeInsets(
            top: headerHeight > 0 ? headerSpacing : topInset,
            leading: Self.margin,
            bottom: Self.margin,
            trailing: Self.margin,
        )
        return section
    }

    private func reconfigureVisibleItems() {
        var snapshot = dataSource.snapshot()
        let visible = collectionView.indexPathsForVisibleItems.compactMap(dataSource.itemIdentifier)
        guard !visible.isEmpty else { return }
        snapshot.reconfigureItems(visible)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    // MARK: Header

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === collectionView else { return }
        scroll?.update(from: scrollView)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        shouldUpdateFocusIn context: UICollectionViewFocusUpdateContext,
    ) -> Bool {
        !(headerHeight > 0 && context.previouslyFocusedIndexPath == nil
            && CardScroll.isSidewaysMoveFromHeader(context, into: collectionView))
    }

    func collectionView(
        _ collectionView: UICollectionView,
        didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
        with _: UIFocusAnimationCoordinator,
    ) {
        guard headerHeight > 0, context.nextFocusedIndexPath == nil, context.previouslyFocusedIndexPath != nil,
              context.focusHeading.contains(.up)
        else { return }
        CardScroll.revealTop(of: collectionView)
    }

    // MARK: Cells

    private func configure(_ cell: MediaCardCell, with item: Item) {
        switch entry(for: item) {
        case let .media(media):
            cell.configure(media: media, context: context(for: media))
            cell.menu = { [weak self] in
                guard let self else { return nil }
                return menu?.menu(
                    for: media,
                    services: services(for: media),
                    in: MediaCardMenuEnvironment(environment),
                )
            }
        case let .folder(folder):
            cell.configure(
                tile: MediaCardCell.Tile(symbol: "folder.fill", title: folder.title),
                context: context(for: nil),
            )
        case nil:
            cell.configure(media: nil, context: context(for: nil))
        }
    }

    private func entry(for item: Item?) -> LibraryBrowseItem? {
        guard case let .entry(id) = item else { return nil }
        return entriesByID[id]
    }

    private func entry(at indexPath: IndexPath) -> LibraryBrowseItem? {
        entry(for: dataSource.itemIdentifier(for: indexPath))
    }

    private func media(at indexPath: IndexPath) -> MediaDisplayItem? {
        guard case let .media(media) = entry(at: indexPath) else { return nil }
        return media
    }

    private func select(_ entry: LibraryBrowseItem) {
        switch entry {
        case let .media(media): onSelect?(media)
        case let .folder(folder): onSelectFolder?(folder)
        }
    }

    private func context(for media: MediaDisplayItem?) -> MediaCardCell.Context {
        MediaCardCell.Context(
            style: style,
            services: media.flatMap(services(for:)),
            settings: environment[SettingsManager.self],
            scale: traitCollection.displayScale,
        )
    }

    private func services(for media: MediaDisplayItem) -> MediaServices? {
        environment[ServerRegistry.self]?.services(for: media, scoped: environment[MediaServices.self])
    }

    // MARK: Prefetching

    func collectionView(_: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        for media in indexPaths.compactMap(media(at:)) where prefetches[media.id] == nil {
            let context = context(for: media)
            prefetches[media.id] = Task { [weak self] in
                _ = await MediaCardCell.image(for: media, context: context)
                self?.prefetches[media.id] = nil
            }
        }
    }

    func collectionView(_: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        for media in indexPaths.compactMap(media(at:)) {
            prefetches.removeValue(forKey: media.id)?.cancel()
        }
    }

    // MARK: Delegate

    func collectionView(_: UICollectionView, willDisplay _: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard dataSource.sectionIdentifier(for: indexPath.section) == .grid else { return }
        onIndexAppeared?(indexPath.item)
        if let media = media(at: indexPath) {
            onItemAppeared?(media)
        }
    }

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        entry(at: indexPath) != nil
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let entry = entry(at: indexPath) else { return }
        select(entry)
    }

    /// Play/Pause opens a card like Select does.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .playPause }),
              let cell = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? MediaCardCell,
              let indexPath = collectionView.indexPath(for: cell),
              let entry = entry(at: indexPath)
        else {
            super.pressesBegan(presses, with: event)
            return
        }
        select(entry)
    }
}
