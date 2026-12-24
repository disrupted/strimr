import SwiftUI
import UIKit

struct CardRailArtwork: Hashable, Identifiable {
    let id: String
    var title: String
    var subtitle: String?
    var imageURL: URL?
}

struct CardRailMessage: Equatable {
    var text: String
    var isError = false
    var isLoading = false
}

/// One titled row of cards that scrolls sideways.
struct CardRail: Identifiable {
    let id: String
    var title: String
    var subtitle: String?
    var systemImage: String?
    var shape = MediaCardCell.Shape.portrait
    var items: [MediaDisplayItem]
    /// The card menu offers the detail page, for rails whose cards play on select.
    var offersDetails = false
    var isInContinueWatching = false
    /// Adds a "View all" card after the items.
    var onViewAll: (() -> Void)?
    /// Replaces the screen's own handler for the cards of this rail.
    var onSelect: ((MediaDisplayItem) -> Void)?
    var episodeDetails: [String: MediaCardCell.EpisodeDetails] = [:]
    var people: [CastMember] = []
    var onSelectPerson: ((Person) -> Void)?
    var exploreItems: [ExploreItem] = []
    var onSelectExplore: ((ExploreItem) -> Void)?
    var onFocusExplore: ((ExploreItem) -> Void)?
    /// Cards that take focus to be browsed but have no action.
    var artworks: [CardRailArtwork] = []
    var placeholders = 0
    var message: CardRailMessage?
    /// The rail scrolls to this card once, and takes focus on it when entered.
    var revealedItemID: String?
    var onFocus: ((MediaDisplayItem) -> Void)?
    var hidesGoToSeries = false
    var menuElements: ((MediaDisplayItem) -> [UIMenuElement])?

    fileprivate var hasCards: Bool {
        !items.isEmpty || !people.isEmpty || !exploreItems.isEmpty || !artworks.isEmpty
    }

    fileprivate var showsMessage: Bool {
        !hasCards && message != nil
    }

    fileprivate var isShown: Bool {
        hasCards || message != nil || placeholders > 0
    }

    fileprivate var hasTitle: Bool {
        !title.isEmpty
    }
}

struct CardRailsHeaderContext {
    let environment: EnvironmentValues
    let menu: MediaCardMenuController
}

struct CardRailsHeader {
    let make: () -> UIViewController
    let update: (UIViewController, CardRailsHeaderContext) -> Void
}

struct CardRailsGrid {
    var entries: [LibraryBrowseItem?]
    var isLoading = false
    var targetCardWidth: CGFloat
    var resetID = 0
    var sectionIndex: LibrarySectionIndex?
    var onSelectFolder: ((LibraryBrowseFolderItem) -> Void)?
    var onIndexAppeared: ((Int) -> Void)?
}

enum CardRailsFocusRegion {
    case header
    case rails
    case gridHeader
    case grid
    case outside
}

/// Rows of media cards that fill their screen and scroll as one. Empty and error states stay with the SwiftUI screen
/// around it.
struct CardRails: View {
    let rails: [CardRail]
    var isLoading = false
    /// Scrolls so the focused row always sits at the top, for screens with a hero above the rows.
    var snapsToRows = false
    /// Hides the tab bar while a card has focus. It would otherwise only go once the rows scroll, as a second motion
    /// on top of the move from the first row to the next.
    var hidesTabBar = false
    /// Height of a strip above the first row over which rows scrolling up fade out.
    var topFade: CGFloat = 0
    var insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
    var header: CardRailsHeader?
    var grid: CardRailsGrid?
    var onHeaderScroll: ((_ progress: CGFloat, _ duration: TimeInterval) -> Void)?
    let onSelect: (MediaDisplayItem) -> Void

    @State private var menu = MediaCardMenuController()

    var body: some View {
        CardRailsRepresentable(rails: self, menu: menu)
            .ignoresSafeArea(edges: header == nil ? [.horizontal, .bottom] : .all)
            .mediaCardMenuPresentation(menu)
    }
}

private struct CardRailsRepresentable: UIViewControllerRepresentable {
    let rails: CardRails
    let menu: MediaCardMenuController

    func makeUIViewController(context _: Context) -> CardRailsController {
        CardRailsController()
    }

    func updateUIViewController(_ controller: CardRailsController, context: Context) {
        let interface = context.environment[SettingsManager.self]?.interface
        controller.environment = context.environment
        controller.menu = menu
        controller.onSelect = rails.onSelect
        controller.snapsToRows = rails.snapsToRows
        controller.hidesTabBar = rails.hidesTabBar
        controller.topFade = rails.topFade
        controller.insets = rails.insets
        controller.onHeaderScroll = rails.onHeaderScroll
        controller.setHeader(rails.header)
        controller.update(
            rails: rails.rails,
            isLoading: rails.isLoading,
            showsLabels: interface?.showsCardLabels ?? true,
            posterScale: interface?.posterSize.scale ?? 1,
            grid: rails.grid,
        )
    }
}

private nonisolated enum CardRailSection: Hashable {
    case header
    case rail(String)
    case placeholder(Int)
    case gridDivider
    case gridHeader
    case grid
}

private nonisolated enum CardRailRow: Hashable {
    case header
    case cards(CardRailSection)
    case message(rail: String)
    case gridDivider
    case gridHeader
    /// By position, so a card still loading can hold focus and turns into the loaded card in place.
    case gridItem(Int)
}

private nonisolated enum CardRailItem: Hashable {
    case media(rail: String, id: String)
    case person(rail: String, id: String)
    case explore(rail: String, id: String)
    case artwork(rail: String, id: String)
    case viewAll(rail: String)
    case placeholder(Int)
}

private struct CardRailContent: Equatable {
    var items: [CardRailItem]
    var style: MediaCardCell.Style
    var spacing: CGFloat
    var leading: CGFloat
    var trailing: CGFloat
    var revision: Int
}

private protocol CardRailRowDelegate: AnyObject {
    func configure(_ cell: MediaCardCell, with item: CardRailItem, in section: CardRailSection)
    func canFocus(_ item: CardRailItem) -> Bool
    func select(_ item: CardRailItem)
    func preferredItem(in section: CardRailSection) -> CardRailItem?
    func row(_ section: CardRailSection, didFocus item: CardRailItem)
    func row(_ section: CardRailSection, didScrollTo offset: CGFloat)
    func prefetch(_ items: [CardRailItem])
    func cancelPrefetching(_ items: [CardRailItem])
}

final class CardRailsController: UIViewController, UICollectionViewDelegate,
    CardRailRowDelegate
{
    fileprivate typealias Section = CardRailSection
    fileprivate typealias Row = CardRailRow
    fileprivate typealias Item = CardRailItem

    private static let titleKind = UICollectionView.elementKindSectionHeader
    private static let titleSpacing: CGFloat = 12
    private static let placeholderRails = 2
    private static let placeholderCards = 8
    private static let gridSkeletonCount = 18
    private static let gridSpacing: CGFloat = 32

    var environment = EnvironmentValues()
    var menu: MediaCardMenuController?
    var onSelect: ((MediaDisplayItem) -> Void)?
    var snapsToRows = false
    var hidesTabBar = false
    var topFade: CGFloat = 0 {
        didSet {
            if topFade != oldValue {
                view.setNeedsLayout()
            }
        }
    }

    /// Every screen of rows keeps its sections this far apart, so they read alike.
    private static let rowSpacing: CGFloat = 40
    var insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
    var onFocusRegionChange: ((CardRailsFocusRegion) -> Void)?
    /// Called before the region changes. Focus can already have started to scroll by then.
    var onFocusUpdate: (() -> Void)?
    /// Keeps focus from scrolling while the screen around the rows moves them.
    var heldScrollPosition: CGFloat? {
        didSet {
            // Outside the screen the safe area would grow, and scroll the rows by as much.
            collectionView.contentInsetAdjustmentBehavior = heldScrollPosition == nil ? .automatic : .never
        }
    }

    var onHeaderScroll: ((_ progress: CGFloat, _ duration: TimeInterval) -> Void)?
    /// Height the rows have while they are browsed; the grid header starts below it, leaving only the divider in view.
    var browsingHeight: CGFloat? {
        didSet {
            if browsingHeight != oldValue {
                view.setNeedsLayout()
            }
        }
    }

    private var railsByID: [String: CardRail] = [:]
    private var mediaByRail: [String: [String: MediaDisplayItem]] = [:]
    private var peopleByRail: [String: [String: CastMember]] = [:]
    private var captionHeights: [String: CGFloat] = [:]
    private var exploreByRail: [String: [String: ExploreItem]] = [:]
    private var artworksByRail: [String: [String: CardRailArtwork]] = [:]
    private var revealed: [String: String] = [:]
    private var items: [Section: [Item]] = [:]
    private var revisions: [Section: Int] = [:]
    private var showsLabels = true
    private var posterScale: CGFloat = 1
    private var lastFocused: [Section: Item] = [:]
    private var offsets: [Section: CGFloat] = [:]
    private var reveals: [Section: Item] = [:]
    private var focusedSection: Section?
    private var headerController: UIViewController?
    private var isFocusInHeader = false
    private let preloader = CardArtworkPreloader()
    private var grid: CardRailsGrid?
    private var gridEntries: [LibraryBrowseItem?] = []
    private var gridRowCount = 0
    private var gridStyle = MediaCardCell.Style(cardWidth: 200)
    private var gridColumnCount = 1
    private var gridHeaderController: UIViewController?
    private var gridHeaderGap: CGFloat = 24
    private var focusRegion = CardRailsFocusRegion.outside
    private var focusedGridIndex: Int?
    private var isFocusInIndex = false
    private lazy var focusCoordinator = FocusCoordinator(self) { [weak self] in self?.focusRows ?? [] }
    private lazy var collectionView: UICollectionView = CardCollectionView(
        frame: .zero, collectionViewLayout: makeLayout(),
    )
    private lazy var dataSource = makeDataSource()

    var scrollView: UIScrollView {
        collectionView
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let target = focusCoordinator.target {
            return [target]
        }
        return headerController.map { [$0, collectionView] } ?? [collectionView]
    }

    func setHeader(_ header: CardRailsHeader?) {
        headerController = embed(header, in: headerController)
    }

    func setGridHeader(_ header: CardRailsHeader?) {
        gridHeaderController = embed(header, in: gridHeaderController)
    }

    private func embed(_ header: CardRailsHeader?, in existing: UIViewController?) -> UIViewController? {
        guard let header else { return existing }
        let controller = existing ?? header.make()
        if existing == nil {
            addChild(controller)
            controller.didMove(toParent: self)
        }
        if let menu {
            header.update(controller, CardRailsHeaderContext(environment: environment, menu: menu))
        }
        return controller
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
        collectionView.selfSizingInvalidation = .enabledIncludingConstraints
        collectionView.register(CardRailRowCell.self, forCellWithReuseIdentifier: "row")
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "header")
        collectionView.register(CardRailMessageCell.self, forCellWithReuseIdentifier: "message")
        collectionView.register(MediaCardCell.self, forCellWithReuseIdentifier: "card")
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "divider")
        collectionView.register(
            CardRailTitleView.self,
            forSupplementaryViewOfKind: Self.titleKind,
            withReuseIdentifier: "title",
        )
        collectionView.frame = view.bounds
        view.addSubview(collectionView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateTopFade()
        updateGridHeaderGap()
        updateBottomInset()
    }

    /// Room below the last row, or below a short grid, so either can still scroll up to the top.
    private func updateBottomInset() {
        var bottom: CGFloat = 0
        if grid == nil {
            bottom = snapsToRows ? view.bounds.height : 0
        } else if gridHeaderController != nil, let top = gridHeaderOffset() {
            let content = collectionView.collectionViewLayout.collectionViewContentSize.height
            let extra = collectionView.adjustedContentInset.bottom - collectionView.contentInset.bottom
            bottom = max(0, top + collectionView.bounds.height - content - extra)
        }
        if abs(collectionView.contentInset.bottom - bottom) > 0.5 {
            collectionView.contentInset.bottom = bottom
        }
    }

    private func updateGridHeaderGap() {
        let minimum: CGFloat = 24
        var gap = minimum
        let sections = dataSource.snapshot().sectionIdentifiers
        if let browsingHeight,
           let dividerIndex = sections.firstIndex(of: .gridDivider),
           dividerIndex > 0, case .rail = sections[dividerIndex - 1],
           let divider = collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: dividerIndex)),
           let railTop = offset(for: sections[dividerIndex - 1])
        {
            let dividerBottom = divider.frame.maxY - (railTop + collectionView.adjustedContentInset.top)
            gap = max(minimum, browsingHeight - dividerBottom)
        }
        guard abs(gap - gridHeaderGap) > 0.5 else { return }
        gridHeaderGap = gap
        collectionView.collectionViewLayout.invalidateLayout()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        guard heldScrollPosition == nil else { return }
        collectionView.collectionViewLayout.invalidateLayout()
        reconfigureRows()
    }

    /// Rows fade out over a strip above the view instead of being cut off where it ends. The strip is outside the
    /// view, so the SwiftUI focus section around it does not grow over the controls above.
    private func updateTopFade() {
        let frame = view.bounds.inset(by: UIEdgeInsets(top: -topFade, left: 0, bottom: 0, right: 0))
        if collectionView.frame != frame {
            let wasAtTop = collectionView.contentOffset.y <= -collectionView.adjustedContentInset.top
            collectionView.frame = frame
            collectionView.contentInset.top = topFade
            if wasAtTop {
                collectionView.contentOffset.y = -collectionView.adjustedContentInset.top
            }
        }
        guard topFade > 0, frame.height > topFade else {
            view.layer.mask = nil
            return
        }
        let mask = view.layer.mask as? CAGradientLayer ?? CAGradientLayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = frame
        mask.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        mask.locations = [0, NSNumber(value: Double(topFade / frame.height))]
        CATransaction.commit()
        view.layer.mask = mask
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

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if hidesTabBar, tabBarController?.isTabBarHidden == true {
            tabBarController?.setTabBarHidden(false, animated: animated)
        }
    }

    func update(
        rails: [CardRail],
        isLoading: Bool,
        showsLabels: Bool,
        posterScale: CGFloat,
        grid: CardRailsGrid? = nil,
    ) {
        loadViewIfNeeded()
        let previousOffset = collectionView.contentOffset
        let restyled = showsLabels != self.showsLabels || posterScale != self.posterScale
        self.showsLabels = showsLabels
        self.posterScale = posterScale

        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        if headerController != nil {
            snapshot.appendSections([.header])
            snapshot.appendItems([.header])
        }
        var newRailsByID: [String: CardRail] = [:]
        var newMediaByRail: [String: [String: MediaDisplayItem]] = [:]
        var newPeopleByRail: [String: [String: CastMember]] = [:]
        var newExploreByRail: [String: [String: ExploreItem]] = [:]
        var newArtworksByRail: [String: [String: CardRailArtwork]] = [:]
        var newCaptionHeights: [String: CGFloat] = [:]
        var newItems: [Section: [Item]] = [:]
        var changed: [Row] = []
        var relaidOut: [Section] = []
        var moved: [Section: Item] = [:]
        for rail in rails where rail.isShown && newRailsByID[rail.id] == nil {
            newRailsByID[rail.id] = rail
            let section = Section.rail(rail.id)
            let old = railsByID[rail.id]
            snapshot.appendSections([section])
            var cards: [Item] = []
            var media: [String: MediaDisplayItem] = [:]
            for item in rail.items where media.updateValue(item, forKey: item.id) == nil {
                cards.append(.media(rail: rail.id, id: item.id))
            }
            var people: [String: CastMember] = [:]
            for person in rail.people where people.updateValue(person, forKey: person.id) == nil {
                cards.append(.person(rail: rail.id, id: person.id))
            }
            var explore: [String: ExploreItem] = [:]
            for item in rail.exploreItems where explore.updateValue(item, forKey: item.id) == nil {
                cards.append(.explore(rail: rail.id, id: item.id))
            }
            var artworks: [String: CardRailArtwork] = [:]
            for artwork in rail.artworks where artworks.updateValue(artwork, forKey: artwork.id) == nil {
                cards.append(.artwork(rail: rail.id, id: artwork.id))
            }
            if rail.hasCards {
                if rail.onViewAll != nil {
                    cards.append(.viewAll(rail: rail.id))
                }
            } else if rail.message == nil {
                cards = (0 ..< rail.placeholders).map(Item.placeholder)
            }
            if rail.showsMessage {
                snapshot.appendItems([.message(rail: rail.id)], toSection: section)
                if old?.showsMessage == true, old?.message != rail.message {
                    changed.append(.message(rail: rail.id))
                }
            } else {
                snapshot.appendItems([.cards(section)], toSection: section)
            }
            newItems[section] = cards
            if let previous = lastFocused[section],
               let item = Self.successor(of: previous, in: items[section] ?? [], among: cards)
            {
                lastFocused[section] = item
                if items[section]?.firstIndex(of: previous) != cards.firstIndex(of: item) {
                    moved[section] = item
                }
            }
            newMediaByRail[rail.id] = media
            newPeopleByRail[rail.id] = people
            newExploreByRail[rail.id] = explore
            newArtworksByRail[rail.id] = artworks
            if !rail.items.isEmpty, rail.shape == .portrait || rail.shape == .landscape {
                newCaptionHeights[rail.id] = MediaCardCaptionView.mediaHeight(
                    for: rail.items,
                    spoilerProtection: environment[SettingsManager.self]?.interface.spoilerProtection ?? .off,
                )
            }
            if let old {
                let isRelaidOut = old.title != rail.title || old.subtitle != rail.subtitle
                    || captionHeights[rail.id] != newCaptionHeights[rail.id]
                    || old.systemImage != rail.systemImage || old.shape != rail.shape
                    || old.showsMessage != rail.showsMessage
                let hasNewCards = cards != items[section] || media != mediaByRail[rail.id]
                    || people != peopleByRail[rail.id] || explore != exploreByRail[rail.id]
                    || artworks != artworksByRail[rail.id]
                    || old.episodeDetails != rail.episodeDetails
                if isRelaidOut {
                    relaidOut.append(section)
                } else if hasNewCards, !rail.showsMessage {
                    changed.append(.cards(section))
                }
                if isRelaidOut || hasNewCards {
                    revisions[section, default: 0] += 1
                }
            }
            if let id = rail.revealedItemID, revealed[rail.id] != id, media[id] != nil {
                let item = Item.media(rail: rail.id, id: id)
                reveals[section] = item
                lastFocused[section] = item
            }
            revealed[rail.id] = rail.revealedItemID
        }
        if newRailsByID.isEmpty, isLoading {
            for rail in 0 ..< Self.placeholderRails {
                let section = Section.placeholder(rail)
                snapshot.appendSections([section])
                snapshot.appendItems([.cards(section)])
                newItems[section] = (0 ..< Self.placeholderCards).map(Item.placeholder)
            }
        }
        let resetsGrid = grid.map { $0.resetID != self.grid?.resetID } ?? false
        appendGrid(grid, to: &snapshot, changed: &changed)
        railsByID = newRailsByID
        mediaByRail = newMediaByRail
        peopleByRail = newPeopleByRail
        exploreByRail = newExploreByRail
        artworksByRail = newArtworksByRail
        captionHeights = newCaptionHeights
        items = newItems
        lastFocused = lastFocused.filter { newItems[$0.key] != nil }
        offsets = offsets.filter { newItems[$0.key] != nil }
        reveals = reveals.filter { newItems[$0.key] != nil }
        snapshot.reconfigureItems(changed)
        snapshot.reloadSections(relaidOut)
        dataSource.apply(snapshot, animatingDifferences: false)
        if restyled {
            collectionView.collectionViewLayout.invalidateLayout()
            reconfigureRows()
        }
        for (section, item) in reveals {
            guard let cell = rowCell(for: section) else { continue }
            cell.reveal(item)
            reveals[section] = nil
            moved[section] = nil
        }
        for (section, item) in moved where reveals[section] == nil {
            if let cell = rowCell(for: section) {
                cell.keepVisible(item)
            } else {
                reveals[section] = item
            }
        }
        if grid != nil {
            collectionView.layoutIfNeeded()
            updateBottomInset()
            // A grid that got shorter clamps the offset before the room below it grows.
            if collectionView.contentOffset != previousOffset {
                collectionView.contentOffset = previousOffset
            }
        }
        if resetsGrid, let top = gridHeaderOffset(), collectionView.contentOffset.y > top {
            collectionView.setContentOffset(CGPoint(x: 0, y: top), animated: false)
        }
    }

    /// The item that takes the focus once the last focused one is gone: the next one, or else the one before.
    private static func successor(of item: Item, in old: [Item], among new: [Item]) -> Item? {
        let remaining = Set(new)
        guard !remaining.contains(item) else { return item }
        guard let index = old.firstIndex(of: item) else { return nil }
        return old[index...].first(where: remaining.contains) ?? old[..<index].last(where: remaining.contains)
    }

    private func appendGrid(
        _ grid: CardRailsGrid?,
        to snapshot: inout NSDiffableDataSourceSnapshot<Section, Row>,
        changed: inout [Row],
    ) {
        let wasShown = self.grid != nil
        self.grid = grid
        if wasShown != (grid != nil) {
            view.setNeedsLayout()
        }
        dataSource.sectionIndex = grid?.sectionIndex
        collectionView.indexDisplayMode = grid?.sectionIndex == nil ? .alwaysHidden : .automatic
        guard let grid else {
            gridEntries = []
            gridRowCount = 0
            return
        }
        let previous = gridEntries
        gridEntries = grid.entries
        var rows = grid.entries.indices.map(Row.gridItem)
        if snapshot.sectionIdentifiers.contains(where: { $0 != .header }) {
            snapshot.appendSections([.gridDivider])
            snapshot.appendItems([.gridDivider])
        }
        if gridHeaderController != nil {
            snapshot.appendSections([.gridHeader])
            snapshot.appendItems([.gridHeader])
        }
        snapshot.appendSections([.grid])
        if rows.isEmpty, grid.isLoading {
            rows = (0 ..< Self.gridSkeletonCount).map(Row.gridItem)
        }
        snapshot.appendItems(rows, toSection: .grid)
        // Positions keep their cells across sources and placeholders, so every one showing something else reloads.
        for index in 0 ..< min(rows.count, gridRowCount)
            where Self.entry(in: previous, at: index) != Self.entry(in: gridEntries, at: index)
        {
            changed.append(.gridItem(index))
        }
        gridRowCount = rows.count
    }

    private static func entry(in entries: [LibraryBrowseItem?], at index: Int) -> LibraryBrowseItem? {
        entries.indices.contains(index) ? entries[index] : nil
    }

    private func reconfigureRows() {
        guard isViewLoaded else { return }
        var snapshot = dataSource.snapshot()
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter {
            $0 != .header && $0 != .gridHeader && $0 != .gridDivider
        })
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    // MARK: Layout

    private func rail(in section: Section?) -> CardRail? {
        guard case let .rail(id) = section else { return nil }
        return railsByID[id]
    }

    private func rail(for item: Item) -> CardRail? {
        switch item {
        case let .media(id, _), let .person(id, _), let .explore(id, _), let .artwork(id, _),
             let .viewAll(id): railsByID[id]
        case .placeholder: nil
        }
    }

    static let episodeWidth: CGFloat = 460
    private static let episodeSpacing: CGFloat = 36

    private func style(for shape: MediaCardCell.Shape) -> MediaCardCell.Style {
        let width: CGFloat = switch shape {
        case .portrait: LayoutMetrics.cardSize(for: .portrait, sizeClass: nil, posterScale: posterScale).width
        case .landscape: LayoutMetrics.cardSize(for: .landscape, sizeClass: nil, posterScale: posterScale).width
        case .episode: Self.episodeWidth
        case .round: LayoutMetrics.castCardWidth
        }
        return MediaCardCell.Style(shape: shape, cardWidth: width.rounded(), showsLabels: showsLabels)
    }

    private func style(for rail: CardRail?) -> MediaCardCell.Style {
        var style = style(for: rail?.shape ?? .portrait)
        style.captionHeight = rail.flatMap { captionHeights[$0.id] }
        return style
    }

    private func spacing(for shape: MediaCardCell.Shape) -> CGFloat {
        switch shape {
        case .portrait, .round: LayoutMetrics.railSpacing(for: .portrait)
        case .landscape: LayoutMetrics.railSpacing(for: .landscape)
        case .episode: Self.episodeSpacing
        }
    }

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, layoutEnvironment in
            guard let self else { return nil }
            let section = dataSource.sectionIdentifier(for: index)
            switch section {
            case .header:
                return fullWidthSection(height: .estimated(700))
            case .gridDivider:
                let section = fullWidthSection(height: .absolute(1))
                section.contentInsetsReference = .none
                section.contentInsets = gridInsets(top: 0, bottom: 0)
                return section
            case .gridHeader:
                let section = fullWidthSection(height: .estimated(120))
                section.contentInsetsReference = .none
                section.contentInsets = gridInsets(top: gridHeaderGap, bottom: 0)
                return section
            case .grid:
                return gridSection(width: layoutEnvironment.container.contentSize.width)
            default:
                return railSection(for: section, isFirst: index == 0)
            }
        }
    }

    private func fullWidthSection(height: NSCollectionLayoutDimension) -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: height)
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: size,
            subitems: [NSCollectionLayoutItem(layoutSize: size)],
        )
        return NSCollectionLayoutSection(group: group)
    }

    private func railSection(for identifier: Section?, isFirst: Bool) -> NSCollectionLayoutSection {
        let rail = rail(in: identifier)
        let hasTitle = rail?.hasTitle ?? true
        let section: NSCollectionLayoutSection
        if rail?.showsMessage == true {
            section = fullWidthSection(height: .estimated(40))
            section.contentInsets.leading = insets.leading
            section.contentInsets.trailing = insets.trailing
        } else {
            let style = style(for: rail)
            section = fullWidthSection(height: .absolute(style.cellHeight + LayoutMetrics.railVerticalInset * 2))
            // The cards scroll under the side margins, which the row applies itself.
            section.contentInsetsReference = .none
        }
        section.contentInsets.top = hasTitle ? Self.titleSpacing : 0
        section.contentInsets.bottom = Self.rowSpacing
        guard hasTitle else { return section }
        let titleHeight = CardRailTitleView.height(hasSubtitle: rail?.subtitle != nil)
        let title = NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1),
                heightDimension: .absolute(titleHeight + (isFirst ? insets.top : 0)),
            ),
            elementKind: Self.titleKind,
            alignment: .top,
        )
        title.contentInsets = NSDirectionalEdgeInsets(
            top: isFirst ? insets.top : 0, leading: insets.leading, bottom: 0, trailing: insets.trailing,
        )
        section.boundarySupplementaryItems = [title]
        section.supplementaryContentInsetsReference = .safeArea
        return section
    }

    private func gridInsets(top: CGFloat, bottom: CGFloat) -> NSDirectionalEdgeInsets {
        NSDirectionalEdgeInsets(
            top: top,
            leading: view.safeAreaInsets.left + insets.leading,
            bottom: bottom,
            trailing: view.safeAreaInsets.right,
        )
    }

    private func gridSection(width: CGFloat) -> NSCollectionLayoutSection {
        let insets = gridInsets(top: 28, bottom: 60)
        let layout = PosterGridLayout(
            availableWidth: width - insets.leading - insets.trailing,
            targetWidth: grid?.targetCardWidth ?? 200,
            spacing: Self.gridSpacing,
        )
        gridColumnCount = layout.columnCount
        let style = MediaCardCell.Style(shape: .portrait, cardWidth: layout.cardWidth, showsLabels: showsLabels)
        if style != gridStyle {
            gridStyle = style
            // Cells configured during an earlier layout pass still have the previous width.
            DispatchQueue.main.async { [weak self] in
                self?.reconfigureRows()
            }
        }
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .absolute(layout.cardWidth),
            heightDimension: .absolute(style.cellHeight),
        ))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1),
                heightDimension: .absolute(style.cellHeight),
            ),
            repeatingSubitem: item,
            count: layout.columnCount,
        )
        group.interItemSpacing = .fixed(Self.gridSpacing)
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = Self.gridSpacing
        section.contentInsetsReference = .none
        section.contentInsets = insets
        return section
    }

    // MARK: Cells

    private func makeDataSource() -> CardRailsDataSource {
        let dataSource = CardRailsDataSource(
            collectionView: collectionView,
        ) { [weak self] collectionView, indexPath, row in
            switch row {
            case .header, .gridHeader:
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "header", for: indexPath)
                let controller = row == .header ? self?.headerController : self?.gridHeaderController
                if let header = controller?.view, header.superview !== cell.contentView {
                    header.translatesAutoresizingMaskIntoConstraints = false
                    cell.contentView.addSubview(header)
                    NSLayoutConstraint.activate([
                        header.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor),
                        header.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
                        header.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
                        header.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor),
                    ])
                }
                return cell
            case .gridDivider:
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "divider", for: indexPath)
                cell.contentView.backgroundColor = CardRailTitleView.dividerColor
                return cell
            case .gridItem:
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "card", for: indexPath)
                if let self, let cell = cell as? MediaCardCell {
                    configureGrid(cell, with: row)
                }
                return cell
            case let .message(rail):
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "message", for: indexPath)
                if let message = self?.railsByID[rail]?.message {
                    (cell as? CardRailMessageCell)?.configure(message)
                }
                return cell
            case let .cards(section):
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "row", for: indexPath)
                if let self, let cell = cell as? CardRailRowCell {
                    configure(cell, for: section)
                }
                return cell
            }
        }
        dataSource.supplementaryViewProvider = { [weak self] collectionView, kind, indexPath in
            let view = collectionView.dequeueReusableSupplementaryView(
                ofKind: kind,
                withReuseIdentifier: "title",
                for: indexPath,
            )
            if let self, let view = view as? CardRailTitleView {
                let rail = rail(in: self.dataSource.sectionIdentifier(for: indexPath.section))
                view.configure(
                    title: rail?.title,
                    subtitle: rail?.subtitle,
                    systemImage: rail?.systemImage,
                )
            }
            return view
        }
        return dataSource
    }

    private func configure(_ cell: CardRailRowCell, for section: Section) {
        let shape = rail(in: section)?.shape ?? .portrait
        cell.delegate = self
        cell.configure(
            section: section,
            content: CardRailContent(
                items: items[section] ?? [],
                style: style(for: rail(in: section)),
                spacing: spacing(for: shape),
                leading: view.safeAreaInsets.left + insets.leading,
                trailing: view.safeAreaInsets.right + insets.trailing,
                revision: revisions[section] ?? 0,
            ),
            offset: offsets[section] ?? 0,
        )
        if let item = reveals.removeValue(forKey: section) {
            cell.reveal(item)
        }
    }

    private func rowCell(for section: Section) -> CardRailRowCell? {
        dataSource.indexPath(for: .cards(section)).flatMap(collectionView.cellForItem) as? CardRailRowCell
    }

    private func rowCell(containing view: UIView?) -> CardRailRowCell? {
        var view = view
        while let current = view, current !== collectionView {
            if let cell = current as? CardRailRowCell {
                return cell
            }
            view = current.superview
        }
        return nil
    }

    fileprivate func configure(_ cell: MediaCardCell, with item: Item, in section: Section) {
        let rail = rail(in: section)
        let shape = rail?.shape ?? .portrait
        switch item {
        case .media:
            guard let media = media(for: item) else { return }
            let context = context(for: media, shape: shape)
            if shape == .episode {
                cell.configure(
                    episode: media,
                    details: episodeDetails(for: media, in: rail),
                    context: context,
                )
            } else {
                cell.configure(media: media, context: context)
            }
            cell.menu = { [weak self] in
                guard let self else { return nil }
                var menuEnvironment = MediaCardMenuEnvironment(environment)
                let rail = self.rail(in: section)
                if let rail {
                    menuEnvironment.offersDetails = rail.offersDetails
                    menuEnvironment.isInContinueWatching = rail.isInContinueWatching
                    menuEnvironment.hidesGoToSeries = menuEnvironment.hidesGoToSeries || rail.hidesGoToSeries
                }
                let shared = menu?.menu(for: media, services: services(for: media), in: menuEnvironment)
                let children = (shared?.children ?? []) + (rail?.menuElements?(media) ?? [])
                return children.isEmpty ? nil : UIMenu(children: children)
            }
        case let .person(railID, id):
            guard let person = peopleByRail[railID]?[id] else { return }
            cell.configure(person: person, context: personContext(shape: shape))
        case let .explore(railID, id):
            guard let item = exploreByRail[railID]?[id] else { return }
            cell.configure(explore: item, context: context(for: nil, shape: shape))
        case let .artwork(railID, id):
            guard let artwork = artworksByRail[railID]?[id] else { return }
            cell.configure(artwork: artwork, context: context(for: nil, shape: shape))
        case .viewAll:
            cell.configure(
                tile: MediaCardCell.Tile(
                    symbol: "rectangle.stack.badge.plus",
                    title: String(localized: "hub.viewAll"),
                    showsTitleInside: true,
                ),
                context: context(for: nil, shape: shape),
            )
        case .placeholder:
            cell.configure(media: nil, context: context(for: nil, shape: shape))
        }
    }

    /// People come from the server of the page, which the screen is scoped to.
    private func personContext(shape: MediaCardCell.Shape) -> MediaCardCell.Context {
        MediaCardCell.Context(
            style: style(for: shape),
            services: environment[MediaServices.self],
            settings: environment[SettingsManager.self],
            scale: traitCollection.displayScale,
        )
    }

    private func person(for item: Item) -> Person? {
        guard case let .person(rail, id) = item, railsByID[rail]?.onSelectPerson != nil else { return nil }
        return peopleByRail[rail]?[id]?.person
    }

    private func media(for item: Item) -> MediaDisplayItem? {
        guard case let .media(rail, id) = item else { return nil }
        return mediaByRail[rail]?[id]
    }

    private func context(for media: MediaDisplayItem?, shape: MediaCardCell.Shape) -> MediaCardCell.Context {
        MediaCardCell.Context(
            style: style(for: shape),
            services: media.flatMap(services(for:)),
            settings: environment[SettingsManager.self],
            scale: traitCollection.displayScale,
        )
    }

    private func services(for media: MediaDisplayItem) -> MediaServices? {
        environment[ServerRegistry.self]?.services(for: media, scoped: environment[MediaServices.self])
    }

    fileprivate func select(_ item: Item) {
        switch item {
        case let .media(rail, _):
            guard let media = media(for: item) else { return }
            (railsByID[rail]?.onSelect ?? onSelect)?(media)
        case let .person(rail, _):
            guard let person = person(for: item) else { return }
            railsByID[rail]?.onSelectPerson?(person)
        case let .explore(rail, id):
            guard let item = exploreByRail[rail]?[id] else { return }
            railsByID[rail]?.onSelectExplore?(item)
        case let .viewAll(rail):
            railsByID[rail]?.onViewAll?()
        case .artwork, .placeholder:
            break
        }
    }

    private func configureGrid(_ cell: MediaCardCell, with row: Row) {
        switch gridEntry(for: row) {
        case let .media(media):
            cell.configure(media: media, context: gridContext(for: media))
            cell.menu = { [weak self] in
                guard let self else { return nil }
                return menu?.menu(for: media, services: services(for: media), in: MediaCardMenuEnvironment(environment))
            }
        case let .folder(folder):
            cell.configure(
                tile: MediaCardCell.Tile(symbol: "folder.fill", title: folder.title),
                context: gridContext(for: nil),
            )
            cell.menu = nil
        case nil:
            cell.configure(media: nil, context: gridContext(for: nil))
            cell.menu = nil
        }
    }

    private func gridContext(for media: MediaDisplayItem?) -> MediaCardCell.Context {
        MediaCardCell.Context(
            style: gridStyle,
            services: media.flatMap(services(for:)),
            settings: environment[SettingsManager.self],
            scale: traitCollection.displayScale,
        )
    }

    private func gridEntry(for row: Row?) -> LibraryBrowseItem? {
        guard case let .gridItem(index) = row, gridEntries.indices.contains(index) else { return nil }
        return gridEntries[index]
    }

    private func gridEntry(at indexPath: IndexPath) -> LibraryBrowseItem? {
        gridEntry(for: dataSource.itemIdentifier(for: indexPath))
    }

    private func selectGrid(_ entry: LibraryBrowseItem) {
        switch entry {
        case let .media(media): onSelect?(media)
        case let .folder(folder): grid?.onSelectFolder?(folder)
        }
    }

    // MARK: Prefetching

    func collectionView(_: UICollectionView, willDisplay _: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard dataSource.sectionIdentifier(for: indexPath.section) == .grid else { return }
        grid?.onIndexAppeared?(indexPath.item)
        preloader.readAhead(from: indexPath.item, columns: gridColumnCount, artwork: gridArtwork(at:))
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let entry = gridEntry(at: indexPath) else { return }
        selectGrid(entry)
    }

    fileprivate func prefetch(_ items: [Item]) {
        preloader.preload(items.compactMap(artwork(for:)))
    }

    fileprivate func cancelPrefetching(_ items: [Item]) {
        preloader.cancel(items.compactMap(artwork(for:)))
    }

    private func artwork(for item: Item) -> CardArtwork? {
        let rail = rail(for: item)
        let shape = rail?.shape ?? .portrait
        switch item {
        case .media:
            guard let media = media(for: item) else { return nil }
            let context = context(for: media, shape: shape)
            return shape == .episode
                ? CardArtwork(episode: media, details: episodeDetails(for: media, in: rail), context: context)
                : CardArtwork(media: media, context: context)
        case let .person(railID, id):
            return peopleByRail[railID]?[id].map {
                CardArtwork(path: $0.thumbPath, context: personContext(shape: shape))
            }
        case let .explore(railID, id):
            return exploreByRail[railID]?[id].map { CardArtwork(explore: $0, context: context(for: nil, shape: shape)) }
        case let .artwork(railID, id):
            return artworksByRail[railID]?[id].map {
                CardArtwork(url: $0.imageURL, context: context(for: nil, shape: shape))
            }
        case .viewAll, .placeholder:
            return nil
        }
    }

    private func episodeDetails(for media: MediaDisplayItem, in rail: CardRail?) -> MediaCardCell.EpisodeDetails {
        rail?.episodeDetails[media.id] ?? MediaCardCell.EpisodeDetails(eyebrow: "")
    }

    private func gridArtwork(at index: Int) -> CardArtwork? {
        guard case let .media(media) = gridEntry(for: .gridItem(index)) else { return nil }
        return CardArtwork(media: media, context: gridContext(for: media))
    }

    // MARK: Focus

    private static func focusRows(of controller: UIViewController?) -> [FocusRow] {
        guard let controller else { return [] }
        return (controller as? any FocusRowsProviding)?.focusRows ?? [FocusRow(controller.view)]
    }

    var focusRows: [FocusRow] {
        dataSource.snapshot().sectionIdentifiers.flatMap { section -> [FocusRow] in
            switch section {
            case .header: Self.focusRows(of: headerController)
            case .gridHeader: Self.focusRows(of: gridHeaderController).map { row in
                    var row = row
                    row.isPassedGoingDown = !gridEntries.isEmpty
                    return row
                }
            case .gridDivider: []
            case .grid: [gridFocusRow]
            default: dataSource.indexPath(for: .cards(section)) == nil ? [] : [focusRow(for: section)]
            }
        }
    }

    private func focusRow(for section: Section) -> FocusRow {
        FocusRow(
            contains: { [weak self] in self?.rowCell(containing: $0)?.section == section },
            target: { [weak self] in
                guard let cell = self?.rowCell(for: section) else { return .system }
                return cell.focusTarget.map(FocusRow.Target.view) ?? .empty
            },
        )
    }

    private var gridFocusRow: FocusRow {
        FocusRow(
            contains: { [weak self] in self?.gridIndex(of: $0) != nil },
            keeps: { [weak self] view, heading in
                guard let self else { return false }
                return heading == .down || (gridIndex(of: view) ?? 0) >= gridColumnCount
            },
            entry: focusedSection == nil ? .nearest : .first,
            target: { [weak self] in
                guard let self, focusedSection != nil else { return .system }
                return firstGridCell.map(FocusRow.Target.view) ?? .system
            },
        )
    }

    private var firstGridCell: UICollectionViewCell? {
        dataSource.index(for: .grid).flatMap { collectionView.cellForItem(at: IndexPath(item: 0, section: $0)) }
    }

    private func gridIndex(of view: UIView) -> Int? {
        guard let indexPath = (view as? UICollectionViewCell).flatMap(collectionView.indexPath(for:)),
              dataSource.sectionIdentifier(for: indexPath.section) == .grid else { return nil }
        return indexPath.item
    }

    /// Rows only hold the cards that take focus; the grid's cards are items of this view.
    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        guard case let .gridItem(index) = dataSource.itemIdentifier(for: indexPath) else { return false }
        return gridEntries.indices.contains(index)
    }

    fileprivate func canFocus(_ item: Item) -> Bool {
        switch item {
        case .media, .viewAll, .artwork: true
        case .person: person(for: item) != nil
        case let .explore(rail, _): railsByID[rail]?.onSelectExplore != nil
        case .placeholder: false
        }
    }

    fileprivate func preferredItem(in section: Section) -> Item? {
        lastFocused[section]
    }

    fileprivate func row(_ section: Section, didScrollTo offset: CGFloat) {
        offsets[section] = offset
    }

    fileprivate func row(_ section: Section, didFocus item: Item) {
        lastFocused[section] = item
        if case let .explore(rail, id) = item, let explore = exploreByRail[rail]?[id] {
            railsByID[rail]?.onFocusExplore?(explore)
        } else if let media = media(for: item), let onFocus = rail(in: section)?.onFocus {
            onFocus(media)
        } else if let playable = media(for: item)?.playableItem {
            environment[MediaFocusModel.self]?.focus(playable)
        } else {
            environment[MediaFocusModel.self]?.cardTookFocus()
        }
    }

    /// Play/Pause opens a card like Select does.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .playPause }),
              let cell = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? MediaCardCell
        else {
            super.pressesBegan(presses, with: event)
            return
        }
        if let item = rowCell(containing: cell)?.item(for: cell) {
            select(item)
        } else if let entry = collectionView.indexPath(for: cell).flatMap(gridEntry(at:)) {
            selectGrid(entry)
        } else {
            super.pressesBegan(presses, with: event)
        }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        onFocusUpdate?()
        let next = context.nextFocusedView
        focusedSection = rowCell(containing: next)?.section
        isFocusInHeader = headerController.flatMap { next?.isDescendant(of: $0.view) } ?? false
        focusedGridIndex = (next as? UICollectionViewCell).flatMap(collectionView.indexPath(for:)).flatMap {
            dataSource.sectionIdentifier(for: $0.section) == .grid ? $0.item : nil
        }
        let region: CardRailsFocusRegion = if isFocusInHeader {
            .header
        } else if focusedSection != nil {
            .rails
        } else if focusedGridIndex != nil {
            .grid
        } else if gridHeaderController.flatMap({ next?.isDescendant(of: $0.view) }) == true {
            .gridHeader
        } else {
            .outside
        }
        isFocusInIndex = region == .outside && next?.isDescendant(of: collectionView) == true
        let isInRows = region == .rails || region == .grid || region == .gridHeader
        if hidesTabBar, let tabBarController, tabBarController.isTabBarHidden != isInRows {
            tabBarController.setTabBarHidden(isInRows, animated: true)
        }
        if region != focusRegion {
            focusRegion = region
            onFocusRegionChange?(region)
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if isFocusInIndex, let top = gridHeaderOffset(), scrollView.contentOffset.y < top {
            scrollView.contentOffset.y = top
        }
        guard scrollView === collectionView, headerController != nil, let onHeaderScroll else { return }
        onHeaderScroll(CardScroll.headerScrollProgress(in: collectionView), UIView.inheritedAnimationDuration)
    }

    // MARK: Row snapping

    /// Focus scrolling asks for its target here on tvOS: every move lands on the top of the focused row, title
    /// included.
    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity _: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>,
    ) {
        if let heldScrollPosition {
            targetContentOffset.pointee.y = heldScrollPosition
            return
        }
        // The fast-scroll index has focus: rows have no say, and it never leaves the grid.
        if isFocusInIndex {
            if let top = gridHeaderOffset() {
                targetContentOffset.pointee.y = max(targetContentOffset.pointee.y, top)
            }
            return
        }
        if isFocusInHeader {
            targetContentOffset.pointee.y = -scrollView.adjustedContentInset.top
            return
        }
        if gridHeaderController == nil, headerController != nil, (focusedGridIndex ?? .max) < gridColumnCount {
            targetContentOffset.pointee.y = -scrollView.adjustedContentInset.top
            return
        }
        if gridHeaderController == nil, headerController != nil, focusRegion == .grid {
            targetContentOffset.pointee.y = CardScroll.headerSnappedOffset(
                targetContentOffset.pointee.y,
                in: collectionView,
                focusedFrame: nil,
                headerBottomPadding: MediaSetHeaderController.bottomPadding,
            )
            return
        }
        // The controls stay in view above the first line of cards; further down the grid scrolls on its own.
        if focusRegion == .gridHeader || (focusedGridIndex ?? .max) < gridColumnCount {
            targetContentOffset.pointee.y = gridHeaderOffset() ?? targetContentOffset.pointee.y
            return
        }
        if !snapsToRows, let focusedSection, let position = firstRowPosition(for: focusedSection) {
            targetContentOffset.pointee.y = position
            return
        }
        guard snapsToRows, focusRegion != .grid else { return }
        targetContentOffset.pointee.y = focusedSection.flatMap(offset(for:))
            ?? -scrollView.adjustedContentInset.top
    }

    /// The first row scrolls only as far as it needs, which keeps the title of the header above it in view.
    private func firstRowPosition(for section: Section) -> CGFloat? {
        guard headerController != nil,
              section == dataSource.snapshot().sectionIdentifiers.first(where: { rail(in: $0) != nil }),
              let index = dataSource.index(for: section),
              let row = collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: index))
        else { return nil }
        let top = -collectionView.adjustedContentInset.top
        return max(top, row.frame.maxY + Self.rowSpacing - collectionView.bounds.height)
    }

    var scrollPosition: CGFloat {
        get { collectionView.contentOffset.y }
        set {
            collectionView.contentOffset.y = newValue
            collectionView.layoutIfNeeded()
        }
    }

    var focusedRowPosition: CGFloat? {
        focusedSection.flatMap(offset(for:))
    }

    var gridPosition: CGFloat? {
        gridHeaderOffset()
    }

    private func gridHeaderOffset() -> CGFloat? {
        let section = gridHeaderController == nil ? Section.grid : .gridHeader
        guard let index = dataSource.index(for: section),
              collectionView.numberOfItems(inSection: index) > 0,
              let attributes = collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: index))
        else { return nil }
        let top = -collectionView.adjustedContentInset.top
        return max(top, attributes.frame.minY + top - (section == .grid ? 28 : 0))
    }

    private func offset(for section: Section) -> CGFloat? {
        guard let index = dataSource.index(for: section) else { return nil }
        let first = IndexPath(item: 0, section: index)
        let attributes = rail(in: section)?.hasTitle == false
            ? collectionView.layoutAttributesForItem(at: first)
            : collectionView.layoutAttributesForSupplementaryElement(ofKind: Self.titleKind, at: first)
        guard let attributes else { return nil }
        let top = -collectionView.adjustedContentInset.top
        return max(top, attributes.frame.minY + top)
    }
}

/// A scroll view can take focus itself on tvOS, which leaves no card highlighted and no way to move on.
final class CardCollectionView: UICollectionView {
    /// Without index titles, the fast-scroll index shows empty and jumps between sections.
    override init(frame: CGRect, collectionViewLayout layout: UICollectionViewLayout) {
        super.init(frame: frame, collectionViewLayout: layout)
        indexDisplayMode = .alwaysHidden
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFocused: Bool {
        false
    }
}

/// Feeds the fast-scroll index with the first letters of a grid sorted by title.
private final class CardRailsDataSource: UICollectionViewDiffableDataSource<CardRailSection, CardRailRow> {
    var sectionIndex: LibrarySectionIndex?

    override func indexTitles(for _: UICollectionView) -> [String]? {
        sectionIndex?.sections.map(\.title)
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        indexPathForIndexTitle _: String,
        at index: Int,
    ) -> IndexPath {
        guard let grid = self.index(for: .grid), let sections = sectionIndex?.sections,
              sections.indices.contains(index)
        else { return IndexPath(item: 0, section: 0) }
        let count = collectionView.numberOfItems(inSection: grid)
        return IndexPath(item: min(sections[index].startIndex, max(count - 1, 0)), section: grid)
    }
}

/// Takes focus only to pass it on to a card: UIKit's own remembered position can point at a card that is gone.
private final class CardRailCardsView: UICollectionView {
    var focusTarget: () -> UICollectionViewCell? = { nil }

    override var canBecomeFocused: Bool {
        super.canBecomeFocused && focusTarget() != nil
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        focusTarget().map { [$0] } ?? super.preferredFocusEnvironments
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if context.nextFocusedView === self {
            handOverFocus()
        }
    }

    func handOverFocus() {
        DispatchQueue.main.async { [self] in
            guard let focused = UIFocusSystem.focusSystem(for: self)?.focusedItem as? UIView,
                  focused.isDescendant(of: self), let target = focusTarget(), target !== focused
            else { return }
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        }
    }
}

private final class CardRailRowCell: UICollectionViewCell, UICollectionViewDelegate,
    UICollectionViewDataSourcePrefetching
{
    private enum Restore {
        case offset(CGFloat)
        case item(CardRailItem)
        case visible(CardRailItem)
    }

    weak var delegate: CardRailRowDelegate?
    private(set) var section: CardRailSection?

    private var content: CardRailContent?
    private var restore: Restore?
    private let layout = UICollectionViewFlowLayout()
    private lazy var cards = CardRailCardsView(frame: .zero, collectionViewLayout: layout)
    private lazy var dataSource = UICollectionViewDiffableDataSource<Int, CardRailItem>(
        collectionView: cards,
    ) { [weak self] collectionView, indexPath, item in
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "card", for: indexPath)
        if let self, let section, let cell = cell as? MediaCardCell {
            delegate?.configure(cell, with: item, in: section)
        }
        return cell
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [cards]
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layout.scrollDirection = .horizontal
        cards.backgroundColor = .clear
        cards.clipsToBounds = false
        cards.contentInsetAdjustmentBehavior = .never
        cards.remembersLastFocusedIndexPath = true
        cards.delegate = self
        cards.prefetchDataSource = self
        cards.focusTarget = { [weak self] in self?.focusTarget }
        cards.register(MediaCardCell.self, forCellWithReuseIdentifier: "card")
        contentView.addSubview(cards)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        cards.frame = contentView.bounds
        guard let restore, let content, cards.bounds.width > 0 else { return }
        // Worked out before the first layout, which would build the cards at the start of the row for nothing.
        let step = content.style.cardWidth + content.spacing
        var offset: CGFloat = 0
        switch restore {
        case let .offset(stored):
            offset = stored
        case let .item(item):
            offset = content.items.firstIndex(of: item).map { CGFloat($0) * step } ?? 0
        case let .visible(item):
            offset = cards.contentOffset.x
            if let index = content.items.firstIndex(of: item) {
                let start = CGFloat(index) * step
                let left = content.leading + start
                if left < cards.bounds.minX || left + content.style.cardWidth > cards.bounds.maxX {
                    offset = start
                }
            }
        }
        let width = content.leading + CGFloat(content.items.count) * step - content.spacing + content.trailing
        cards.contentOffset.x = min(max(0, offset), max(0, width - cards.bounds.width))
        cards.layoutIfNeeded()
        self.restore = nil
        if let section {
            delegate?.row(section, didScrollTo: cards.contentOffset.x)
        }
        cards.handOverFocus()
    }

    func configure(section: CardRailSection, content: CardRailContent, offset: CGFloat) {
        let isSameRow = section == self.section
        guard !isSameRow || content != self.content else { return }
        let shown = Set(self.content?.items ?? [])
        let isReplaced = isSameRow && !shown.isEmpty && shown.isDisjoint(with: content.items)
        self.section = section
        self.content = content
        layout.itemSize = CGSize(width: content.style.cardWidth, height: content.style.cellHeight)
        layout.minimumLineSpacing = content.spacing
        layout.sectionInset = UIEdgeInsets(
            top: LayoutMetrics.railVerticalInset,
            left: content.leading,
            bottom: LayoutMetrics.railVerticalInset,
            right: content.trailing,
        )
        var snapshot = NSDiffableDataSourceSnapshot<Int, CardRailItem>()
        snapshot.appendSections([0])
        snapshot.appendItems(content.items)
        if !isSameRow || isReplaced {
            restore = .offset(isReplaced ? 0 : offset)
            dataSource.applySnapshotUsingReloadData(snapshot)
        } else {
            snapshot.reconfigureItems(content.items.filter(shown.contains))
            dataSource.apply(snapshot, animatingDifferences: false)
        }
        setNeedsLayout()
    }

    func reveal(_ item: CardRailItem) {
        restore = .item(item)
        setNeedsLayout()
    }

    func keepVisible(_ item: CardRailItem) {
        restore = restore == nil ? .visible(item) : .item(item)
        setNeedsLayout()
    }

    func item(for cell: UICollectionViewCell) -> CardRailItem? {
        cards.indexPath(for: cell).flatMap(dataSource.itemIdentifier)
    }

    var focusTarget: UICollectionViewCell? {
        if restore != nil {
            layoutIfNeeded()
        }
        return preferredIndexPath.flatMap(cards.cellForItem)
    }

    private var preferredIndexPath: IndexPath? {
        guard let section, let delegate, let items = content?.items else { return nil }
        if let item = delegate.preferredItem(in: section), let indexPath = dataSource.indexPath(for: item),
           cards.cellForItem(at: indexPath) != nil
        {
            return indexPath
        }
        let visible = cards.indexPathsForVisibleItems.sorted().first {
            items.indices.contains($0.item) && delegate.canFocus(items[$0.item])
        }
        return visible ?? items.firstIndex(where: delegate.canFocus).map { IndexPath(item: $0, section: 0) }
    }

    func indexPathForPreferredFocusedView(in _: UICollectionView) -> IndexPath? {
        preferredIndexPath
    }

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath).map { delegate?.canFocus($0) ?? false } ?? false
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        delegate?.select(item)
    }

    func collectionView(
        _: UICollectionView,
        didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
        with _: UIFocusAnimationCoordinator,
    ) {
        guard let section, let item = context.nextFocusedIndexPath.flatMap(dataSource.itemIdentifier) else { return }
        // A closing menu returns the focus to its card's view, which can show another item by now.
        if context.previouslyFocusedIndexPath == nil, context.focusHeading.isEmpty,
           let preferred = delegate?.preferredItem(in: section), preferred != item, focusTarget != nil,
           dataSource.indexPath(for: preferred).flatMap(cards.cellForItem) != nil
        {
            cards.handOverFocus()
            return
        }
        delegate?.row(section, didFocus: item)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard restore == nil, let section else { return }
        delegate?.row(section, didScrollTo: scrollView.contentOffset.x)
    }

    func collectionView(_: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        delegate?.prefetch(indexPaths.compactMap(dataSource.itemIdentifier))
    }

    func collectionView(_: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        delegate?.cancelPrefetching(indexPaths.compactMap(dataSource.itemIdentifier))
    }
}

private final class CardRailTitleView: UICollectionReusableView {
    private static let font = UIFont.systemFont(ofSize: 36, weight: .semibold)
    private static let subtitleFont = UIFont.systemFont(ofSize: 20, weight: .regular)
    private static let subtitleSpacing: CGFloat = 2

    static let dividerColor = UIColor(white: 1, alpha: 0.15)

    static func height(hasSubtitle: Bool) -> CGFloat {
        let title = font.lineHeight.rounded(.up)
        return hasSubtitle ? title + subtitleSpacing + subtitleFont.lineHeight.rounded(.up) : title
    }

    private let icon = UIImageView()
    private let label = UILabel()
    private let subtitle = UILabel()
    private lazy var titleRow = UIStackView(arrangedSubviews: [icon, label])
    private lazy var stack = UIStackView(arrangedSubviews: [titleRow, subtitle])

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = Self.font
        label.textColor = UIColor(Color.textPrimary)
        icon.tintColor = UIColor(Color.textSecondary)
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: Self.font)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        subtitle.font = Self.subtitleFont
        subtitle.textColor = UIColor(Color.textTertiary)
        titleRow.spacing = 8
        titleRow.alignment = .center
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = Self.subtitleSpacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            titleRow.heightAnchor.constraint(equalToConstant: Self.height(hasSubtitle: false)),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String?, subtitle: String?, systemImage: String?) {
        label.text = title
        titleRow.isHidden = title?.isEmpty != false
        self.subtitle.text = subtitle
        self.subtitle.isHidden = subtitle == nil
        icon.isHidden = systemImage == nil
        icon.image = systemImage.flatMap { UIImage(systemName: "\($0).fill") ?? UIImage(systemName: $0) }
    }
}

private final class CardRailMessageCell: UICollectionViewCell {
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let label = UILabel()
    private lazy var stack = UIStackView(arrangedSubviews: [spinner, label])

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 24, weight: .regular)
        label.numberOfLines = 0
        stack.spacing = 12
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ message: CardRailMessage) {
        label.text = message.text
        label.textColor = message.isError ? .systemRed : UIColor(Color.textSecondary)
        spinner.isHidden = !message.isLoading
        if message.isLoading {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
    }
}
