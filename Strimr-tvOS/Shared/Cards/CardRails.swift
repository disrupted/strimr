import SwiftUI
import UIKit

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
    var showsDivider = false
    var placeholders = 0
    var message: CardRailMessage?
    /// The rail scrolls to this card once, and takes focus on it when entered.
    var revealedItemID: String?
    var onFocus: ((MediaDisplayItem) -> Void)?
    var hidesGoToSeries = false
    var menuElements: ((MediaDisplayItem) -> [UIMenuElement])?

    fileprivate var hasCards: Bool {
        !items.isEmpty || !people.isEmpty
    }

    fileprivate var showsMessage: Bool {
        !hasCards && message != nil
    }

    fileprivate var isShown: Bool {
        hasCards || message != nil || placeholders > 0
    }

    fileprivate var hasTitle: Bool {
        !title.isEmpty || showsDivider
    }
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
    var rowSpacing: CGFloat = 32
    var insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
    /// Room above the rows for a header drawn over them, which follows the scrolling through `scroll`.
    var headerHeight: CGFloat = 0
    var scroll: CardScroll?
    let onSelect: (MediaDisplayItem) -> Void

    @State private var menu = MediaCardMenuController()

    var body: some View {
        CardRailsRepresentable(rails: self, menu: menu)
            .ignoresSafeArea(edges: [.horizontal, .bottom])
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
        controller.rowSpacing = rails.rowSpacing
        controller.insets = rails.insets
        controller.scroll = rails.scroll
        controller.update(
            headerHeight: rails.headerHeight,
            rails: rails.rails,
            isLoading: rails.isLoading,
            showsLabels: interface?.showsCardLabels ?? true,
            posterScale: interface?.posterSize.scale ?? 1,
        )
    }
}

final class CardRailsController: UIViewController, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching {
    private nonisolated enum Section: Hashable {
        case header
        case rail(String)
        case placeholder(Int)
    }

    private nonisolated enum Item: Hashable {
        case header
        case media(rail: String, id: String)
        case person(rail: String, id: String)
        case viewAll(rail: String)
        case message(rail: String)
        case railPlaceholder(rail: String, Int)
        case placeholder(Int, Int)
    }

    private static let titleKind = UICollectionView.elementKindSectionHeader
    private static let titleSpacing: CGFloat = 12
    private static let placeholderRails = 2
    private static let placeholderCards = 8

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

    var rowSpacing: CGFloat = 32
    var insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
    var scroll: CardScroll?

    private var railsByID: [String: CardRail] = [:]
    private var mediaByRail: [String: [String: MediaDisplayItem]] = [:]
    private var peopleByRail: [String: [String: CastMember]] = [:]
    private var revealed: [String: String] = [:]
    private var headerHeight: CGFloat = 0
    private var showsLabels = true
    private var posterScale: CGFloat = 1
    private var lastFocused: [Section: Item] = [:]
    private var redirect: IndexPath?
    private var focusedSection: Int?
    private var prefetches: [Item: Task<Void, Never>] = [:]
    private lazy var collectionView: UICollectionView = CardCollectionView(
        frame: .zero, collectionViewLayout: makeLayout(),
    )
    private lazy var dataSource = makeDataSource()

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let redirect, let cell = collectionView.cellForItem(at: redirect) {
            return [cell]
        }
        return [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.prefetchDataSource = self
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.register(MediaCardCell.self, forCellWithReuseIdentifier: "card")
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "header")
        collectionView.register(CardRailMessageCell.self, forCellWithReuseIdentifier: "message")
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
        // Room below the last row, so it can scroll up to the top too.
        collectionView.contentInset.bottom = snapsToRows ? view.bounds.height : 0
        updateTopFade()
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

    func update(headerHeight: CGFloat, rails: [CardRail], isLoading: Bool, showsLabels: Bool, posterScale: CGFloat) {
        loadViewIfNeeded()
        updateHeader(height: headerHeight)
        let restyled = showsLabels != self.showsLabels || posterScale != self.posterScale
        self.showsLabels = showsLabels
        self.posterScale = posterScale

        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        if self.headerHeight > 0 {
            snapshot.appendSections([.header])
            snapshot.appendItems([.header])
        }
        var newRailsByID: [String: CardRail] = [:]
        var newMediaByRail: [String: [String: MediaDisplayItem]] = [:]
        var newPeopleByRail: [String: [String: CastMember]] = [:]
        var changed: [Item] = []
        var relaidOut: [Section] = []
        var reveals: [Item] = []
        for rail in rails where rail.isShown && newRailsByID[rail.id] == nil {
            newRailsByID[rail.id] = rail
            let section = Section.rail(rail.id)
            let old = railsByID[rail.id]
            snapshot.appendSections([section])
            var media: [String: MediaDisplayItem] = [:]
            let previous = mediaByRail[rail.id]
            for item in rail.items where media.updateValue(item, forKey: item.id) == nil {
                let identifier = Item.media(rail: rail.id, id: item.id)
                snapshot.appendItems([identifier], toSection: section)
                if let oldItem = previous?[item.id],
                   oldItem != item || old?.episodeDetails[item.id] != rail.episodeDetails[item.id]
                {
                    changed.append(identifier)
                }
            }
            var people: [String: CastMember] = [:]
            let previousPeople = peopleByRail[rail.id]
            for person in rail.people where people.updateValue(person, forKey: person.id) == nil {
                let identifier = Item.person(rail: rail.id, id: person.id)
                snapshot.appendItems([identifier], toSection: section)
                if let oldPerson = previousPeople?[person.id], oldPerson != person {
                    changed.append(identifier)
                }
            }
            if rail.hasCards {
                if rail.onViewAll != nil {
                    snapshot.appendItems([.viewAll(rail: rail.id)], toSection: section)
                }
            } else if rail.message != nil {
                snapshot.appendItems([.message(rail: rail.id)], toSection: section)
                if old?.showsMessage == true, old?.message != rail.message {
                    changed.append(.message(rail: rail.id))
                }
            } else {
                snapshot.appendItems(
                    (0 ..< rail.placeholders).map { .railPlaceholder(rail: rail.id, $0) },
                    toSection: section,
                )
            }
            newMediaByRail[rail.id] = media
            newPeopleByRail[rail.id] = people
            if let old,
               old.title != rail.title || old.subtitle != rail.subtitle || old.systemImage != rail.systemImage
               || old.shape != rail.shape || old.showsDivider != rail.showsDivider
               || old.showsMessage != rail.showsMessage
            {
                relaidOut.append(section)
            }
            if let id = rail.revealedItemID, revealed[rail.id] != id, media[id] != nil {
                reveals.append(.media(rail: rail.id, id: id))
            }
            revealed[rail.id] = rail.revealedItemID
        }
        if newRailsByID.isEmpty, isLoading {
            for rail in 0 ..< Self.placeholderRails {
                snapshot.appendSections([.placeholder(rail)])
                snapshot.appendItems((0 ..< Self.placeholderCards).map { .placeholder(rail, $0) })
            }
        }
        railsByID = newRailsByID
        mediaByRail = newMediaByRail
        peopleByRail = newPeopleByRail
        snapshot.reconfigureItems(changed)
        snapshot.reloadSections(relaidOut)
        dataSource.apply(snapshot, animatingDifferences: false)
        if restyled {
            collectionView.collectionViewLayout.invalidateLayout()
            var snapshot = dataSource.snapshot()
            snapshot.reconfigureItems(collectionView.indexPathsForVisibleItems.compactMap(dataSource.itemIdentifier))
            dataSource.apply(snapshot, animatingDifferences: false)
        }
        for item in reveals {
            scroll(to: item)
        }
    }

    private func scroll(to item: Item) {
        guard let indexPath = dataSource.indexPath(for: item),
              let section = dataSource.sectionIdentifier(for: indexPath.section)
        else { return }
        lastFocused[section] = item
        collectionView.layoutIfNeeded()
        let offset = collectionView.contentOffset
        collectionView.scrollToItem(at: indexPath, at: .left, animated: false)
        collectionView.contentOffset = offset
    }

    // MARK: Header

    private func updateHeader(height: CGFloat) {
        let height = height.rounded(.up)
        guard height != headerHeight else { return }
        headerHeight = height
        collectionView.collectionViewLayout.invalidateLayout()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === collectionView else { return }
        scroll?.update(from: scrollView)
    }

    // MARK: Layout

    private func shape(inSection index: Int) -> MediaCardCell.Shape {
        guard case let .rail(id) = dataSource.sectionIdentifier(for: index) else { return .portrait }
        return railsByID[id]?.shape ?? .portrait
    }

    private static let episodeWidth: CGFloat = 460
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

    private func spacing(for shape: MediaCardCell.Shape) -> CGFloat {
        switch shape {
        case .portrait, .round: LayoutMetrics.railSpacing(for: .portrait)
        case .landscape: LayoutMetrics.railSpacing(for: .landscape)
        case .episode: Self.episodeSpacing
        }
    }

    private func makeLayout() -> UICollectionViewLayout {
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        return UICollectionViewCompositionalLayout(sectionProvider: { [weak self] index, _ in
            guard let self else { return nil }
            if dataSource.sectionIdentifier(for: index) == .header {
                let size = NSCollectionLayoutSize(
                    widthDimension: .fractionalWidth(1),
                    heightDimension: .absolute(max(1, headerHeight)),
                )
                return NSCollectionLayoutSection(group: .horizontal(
                    layoutSize: size,
                    subitems: [NSCollectionLayoutItem(layoutSize: size)],
                ))
            }
            return railSection(at: index)
        }, configuration: configuration)
    }

    private func fullWidthSection(estimatedHeight: CGFloat) -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1),
            heightDimension: .estimated(estimatedHeight),
        )
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: size,
            subitems: [NSCollectionLayoutItem(layoutSize: size)],
        )
        return NSCollectionLayoutSection(group: group)
    }

    private func railSection(at index: Int) -> NSCollectionLayoutSection {
        let rail = rail(inSection: index)
        let section: NSCollectionLayoutSection
        if rail?.showsMessage == true {
            section = fullWidthSection(estimatedHeight: 40)
        } else {
            let shape = shape(inSection: index)
            let style = style(for: shape)
            let size = NSCollectionLayoutSize(
                widthDimension: .absolute(style.cardWidth),
                heightDimension: .absolute(style.cellHeight),
            )
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: size,
                subitems: [NSCollectionLayoutItem(layoutSize: size)],
            )
            section = NSCollectionLayoutSection(group: group)
            section.orthogonalScrollingBehavior = .continuous
            section.interGroupSpacing = spacing(for: shape)
        }
        let hasTitle = rail?.hasTitle ?? true
        let cardInset = rail?.showsMessage == true ? 0 : LayoutMetrics.railVerticalInset
        section.contentInsets = NSDirectionalEdgeInsets(
            top: (hasTitle ? Self.titleSpacing : 0) + cardInset,
            leading: insets.leading,
            bottom: cardInset + rowSpacing,
            trailing: insets.trailing,
        )
        guard hasTitle else { return section }
        let isFirst = index == 0
        let titleHeight = CardRailTitleView.height(
            hasTitle: rail?.title.isEmpty != true,
            hasSubtitle: rail?.subtitle != nil,
            hasDivider: rail?.showsDivider == true,
        )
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

    // MARK: Cells

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let dataSource = UICollectionViewDiffableDataSource<Section, Item>(
            collectionView: collectionView,
        ) { [weak self] collectionView, indexPath, item in
            switch item {
            case .header:
                return collectionView.dequeueReusableCell(withReuseIdentifier: "header", for: indexPath)
            case let .message(rail):
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "message", for: indexPath)
                if let message = self?.railsByID[rail]?.message {
                    (cell as? CardRailMessageCell)?.configure(message)
                }
                return cell
            default:
                break
            }
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "card", for: indexPath)
            if let self, let cell = cell as? MediaCardCell {
                configure(cell, with: item, at: indexPath)
            }
            return cell
        }
        dataSource.supplementaryViewProvider = { [weak self] collectionView, kind, indexPath in
            let view = collectionView.dequeueReusableSupplementaryView(
                ofKind: kind,
                withReuseIdentifier: "title",
                for: indexPath,
            )
            if let self, let view = view as? CardRailTitleView {
                let rail = rail(inSection: indexPath.section)
                view.configure(
                    title: rail?.title,
                    subtitle: rail?.subtitle,
                    systemImage: rail?.systemImage,
                    showsDivider: rail?.showsDivider == true,
                )
            }
            return view
        }
        return dataSource
    }

    private func rail(inSection index: Int) -> CardRail? {
        guard case let .rail(id) = dataSource.sectionIdentifier(for: index) else { return nil }
        return railsByID[id]
    }

    private func configure(_ cell: MediaCardCell, with item: Item, at indexPath: IndexPath) {
        let shape = shape(inSection: indexPath.section)
        switch item {
        case let .media(railID, _):
            guard let media = media(for: item) else { return }
            let context = context(for: media, shape: shape)
            if shape == .episode {
                let details = railsByID[railID]?.episodeDetails[media.id]
                cell.configure(
                    episode: media,
                    details: details ?? MediaCardCell.EpisodeDetails(eyebrow: ""),
                    context: context,
                )
            } else {
                cell.configure(media: media, context: context)
            }
            cell.menu = { [weak self] in
                guard let self else { return nil }
                var menuEnvironment = MediaCardMenuEnvironment(environment)
                let rail = railsByID[railID]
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
        case .header, .message:
            break
        case .viewAll:
            cell.configure(
                tile: MediaCardCell.Tile(
                    symbol: "rectangle.stack.badge.plus",
                    title: String(localized: "hub.viewAll"),
                    showsTitleInside: true,
                ),
                context: context(for: nil, shape: shape),
            )
        case .placeholder, .railPlaceholder:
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

    private func person(for item: Item?) -> Person? {
        guard case let .person(rail, id) = item, railsByID[rail]?.onSelectPerson != nil else { return nil }
        return peopleByRail[rail]?[id]?.person
    }

    private func media(for item: Item?) -> MediaDisplayItem? {
        guard case let .media(rail, id) = item else { return nil }
        return mediaByRail[rail]?[id]
    }

    private func media(at indexPath: IndexPath) -> MediaDisplayItem? {
        media(for: dataSource.itemIdentifier(for: indexPath))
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

    private func select(_ item: Item) {
        switch item {
        case let .media(rail, _):
            guard let media = media(for: item) else { return }
            (railsByID[rail]?.onSelect ?? onSelect)?(media)
        case let .person(rail, _):
            guard let person = person(for: item) else { return }
            railsByID[rail]?.onSelectPerson?(person)
        case let .viewAll(rail):
            railsByID[rail]?.onViewAll?()
        case .header, .message, .placeholder, .railPlaceholder:
            break
        }
    }

    // MARK: Prefetching

    func collectionView(_: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        for indexPath in indexPaths {
            guard let item = dataSource.itemIdentifier(for: indexPath), prefetches[item] == nil,
                  let media = media(for: item)
            else { continue }
            let shape = shape(inSection: indexPath.section)
            let context = context(for: media, shape: shape)
            let episodePath = shape == .episode
                ? rail(inSection: indexPath.section)?.episodeDetails[media.id]?.artworkPath
                : nil
            prefetches[item] = Task { [weak self] in
                if shape == .episode {
                    _ = await MediaCardCell.image(path: episodePath, context: context)
                } else {
                    _ = await MediaCardCell.image(for: media, context: context)
                }
                self?.prefetches[item] = nil
            }
        }
    }

    func collectionView(_: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        for item in indexPaths.compactMap(dataSource.itemIdentifier) {
            prefetches.removeValue(forKey: item)?.cancel()
        }
    }

    // MARK: Focus

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        let item = dataSource.itemIdentifier(for: indexPath)
        return switch item {
        case .media, .viewAll: true
        case .person: person(for: item) != nil
        case .header, .message, .placeholder, .railPlaceholder, nil: false
        }
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        select(item)
    }

    /// Play/Pause opens a card like Select does.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .playPause }),
              let cell = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? MediaCardCell,
              let indexPath = collectionView.indexPath(for: cell),
              let item = dataSource.itemIdentifier(for: indexPath)
        else {
            super.pressesBegan(presses, with: event)
            return
        }
        select(item)
    }

    /// A row entered from another one takes focus on the card it had last, or on its first card. The focus engine
    /// only offers the nearest card, so the move is refused and focus is requested again for the wanted card.
    func collectionView(
        _ collectionView: UICollectionView,
        shouldUpdateFocusIn context: UICollectionViewFocusUpdateContext,
    ) -> Bool {
        if let redirect {
            return context.nextFocusedIndexPath == redirect
        }
        if headerHeight > 0, context.previouslyFocusedIndexPath == nil,
           CardScroll.isSidewaysMoveFromHeader(context, into: collectionView)
        {
            return false
        }
        // A move from outside the cards passes: a focus request is ignored while focus is elsewhere.
        guard let next = context.nextFocusedIndexPath,
              let previous = context.previouslyFocusedIndexPath,
              let section = dataSource.sectionIdentifier(for: next.section),
              previous.section != next.section,
              let target = entryIndexPath(for: section, at: next.section), target != next,
              collectionView.cellForItem(at: target) != nil
        else { return true }
        redirect = target
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            reveal(section: target.section)
            let system = UIFocusSystem.focusSystem(for: self.collectionView)
            system?.requestFocusUpdate(to: self)
            system?.updateFocusIfNeeded()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.redirect = nil
        }
        return false
    }

    private func entryIndexPath(for section: Section, at index: Int) -> IndexPath? {
        if let item = lastFocused[section], let indexPath = dataSource.indexPath(for: item) {
            return indexPath
        }
        return collectionView.numberOfItems(inSection: index) > 0 ? IndexPath(item: 0, section: index) : nil
    }

    func collectionView(
        _: UICollectionView,
        didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
        with _: UIFocusAnimationCoordinator,
    ) {
        redirect = nil
        if hidesTabBar, let tabBarController {
            let isInRows = context.nextFocusedIndexPath != nil
            if tabBarController.isTabBarHidden != isInRows {
                tabBarController.setTabBarHidden(isInRows, animated: true)
            }
        }
        guard let next = context.nextFocusedIndexPath,
              let section = dataSource.sectionIdentifier(for: next.section),
              let item = dataSource.itemIdentifier(for: next)
        else {
            focusedSection = nil
            if context.previouslyFocusedIndexPath != nil, context.focusHeading.contains(.up), headerHeight > 0 {
                CardScroll.revealTop(of: collectionView)
            }
            return
        }
        lastFocused[section] = item
        focusedSection = next.section
        guard item != .header else { return }
        if case let .media(rail, _) = item, let media = media(for: item), let onFocus = railsByID[rail]?.onFocus {
            onFocus(media)
        } else if let playable = media(for: item)?.playableItem {
            environment[MediaFocusModel.self]?.focus(playable)
        } else {
            environment[MediaFocusModel.self]?.cardTookFocus()
        }
    }

    // MARK: Row snapping

    /// Focus scrolling asks for its target here on tvOS: every move lands on the top of the focused row, title
    /// included.
    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity _: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>,
    ) {
        guard snapsToRows, scrollView === collectionView else { return }
        targetContentOffset.pointee.y = focusedSection.flatMap(offset(forSection:))
            ?? -scrollView.adjustedContentInset.top
    }

    private func offset(forSection section: Int) -> CGFloat? {
        let first = IndexPath(item: 0, section: section)
        let rowTop: CGFloat
        if rail(inSection: section)?.hasTitle == false {
            guard let item = collectionView.layoutAttributesForItem(at: first) else { return nil }
            rowTop = item.frame.minY - LayoutMetrics.railVerticalInset
        } else {
            guard let title = collectionView.layoutAttributesForSupplementaryElement(ofKind: Self.titleKind, at: first)
            else { return nil }
            rowTop = title.frame.minY
        }
        let top = -collectionView.adjustedContentInset.top
        return max(top, rowTop + top)
    }

    private func isVisible(section: Int) -> Bool {
        guard let item = collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: section)) else {
            return false
        }
        let visible = collectionView.bounds.inset(by: collectionView.adjustedContentInset)
        return item.frame.minY >= visible.minY && item.frame.maxY <= visible.maxY
    }

    /// The focus engine does not give focus to a card outside the visible area, so its row scrolls in first.
    private func reveal(section: Int) {
        guard let target = offset(forSection: section) else { return }
        let inset = collectionView.adjustedContentInset
        let lowest = collectionView.contentSize.height + inset.bottom - collectionView.bounds.height
        let offset = max(-inset.top, min(target, lowest))
        guard offset != collectionView.contentOffset.y, snapsToRows || !isVisible(section: section) else { return }
        UIView.animate(withDuration: 0.3) { [collectionView] in
            collectionView.contentOffset.y = offset
            collectionView.layoutIfNeeded()
        }
    }
}

/// A scroll view can take focus itself on tvOS, which leaves no card highlighted and no way to move on.
final class CardCollectionView: UICollectionView {
    override var canBecomeFocused: Bool {
        false
    }
}

private final class CardRailTitleView: UICollectionReusableView {
    private static let font = UIFont.systemFont(ofSize: 36, weight: .semibold)
    private static let subtitleFont = UIFont.systemFont(ofSize: 20, weight: .regular)
    private static let subtitleSpacing: CGFloat = 2

    private static let dividerRoom: CGFloat = 13

    static func height(hasTitle: Bool = true, hasSubtitle: Bool, hasDivider: Bool = false) -> CGFloat {
        let title = font.lineHeight.rounded(.up)
        let text = !hasTitle ? 0 : hasSubtitle ? title + subtitleSpacing + subtitleFont.lineHeight.rounded(.up) : title
        return hasDivider ? text + dividerRoom : text
    }

    private let divider = UIView()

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
        divider.backgroundColor = UIColor(white: 1, alpha: 0.15)
        divider.isHidden = true
        addSubview(divider)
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

    override func layoutSubviews() {
        super.layoutSubviews()
        divider.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1)
    }

    func configure(title: String?, subtitle: String?, systemImage: String?, showsDivider: Bool) {
        divider.isHidden = !showsDivider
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
