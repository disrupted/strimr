import SwiftUI
import UIKit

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
}

/// Rows of media cards that fill their screen and scroll as one. Empty and error states stay with the SwiftUI screen
/// around it.
struct CardRails: View {
    let rails: [CardRail]
    var isLoading = false
    /// Scrolls so the focused row always sits at the top, for screens with a hero above the rows.
    var snapsToRows = false
    var rowSpacing: CGFloat = 32
    var insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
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
        controller.rowSpacing = rails.rowSpacing
        controller.insets = rails.insets
        controller.update(
            rails: rails.rails,
            isLoading: rails.isLoading,
            showsLabels: interface?.showsCardLabels ?? true,
            posterScale: interface?.posterSize.scale ?? 1,
        )
    }
}

final class CardRailsController: UIViewController, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching {
    private nonisolated enum Section: Hashable {
        case rail(String)
        case placeholder(Int)
    }

    private nonisolated enum Item: Hashable {
        case media(rail: String, id: String)
        case viewAll(rail: String)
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
    var rowSpacing: CGFloat = 32
    var insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)

    private var railsByID: [String: CardRail] = [:]
    private var mediaByRail: [String: [String: MediaDisplayItem]] = [:]
    private var showsLabels = true
    private var posterScale: CGFloat = 1
    private var lastFocused: [Section: Item] = [:]
    private var redirect: IndexPath?
    private var focusedSection: Int?
    private var prefetches: [Item: Task<Void, Never>] = [:]
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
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
        collectionView.register(
            CardRailTitleView.self,
            forSupplementaryViewOfKind: Self.titleKind,
            withReuseIdentifier: "title",
        )
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Room below the last row, so it can scroll up to the top too.
        collectionView.contentInset.bottom = snapsToRows ? view.bounds.height : 0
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

    func update(rails: [CardRail], isLoading: Bool, showsLabels: Bool, posterScale: CGFloat) {
        loadViewIfNeeded()
        let restyled = showsLabels != self.showsLabels || posterScale != self.posterScale
        self.showsLabels = showsLabels
        self.posterScale = posterScale

        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        var newRailsByID: [String: CardRail] = [:]
        var newMediaByRail: [String: [String: MediaDisplayItem]] = [:]
        var changed: [Item] = []
        var retitled: [Section] = []
        for rail in rails where !rail.items.isEmpty && newRailsByID[rail.id] == nil {
            newRailsByID[rail.id] = rail
            let section = Section.rail(rail.id)
            snapshot.appendSections([section])
            var media: [String: MediaDisplayItem] = [:]
            let previous = mediaByRail[rail.id]
            for item in rail.items where media.updateValue(item, forKey: item.id) == nil {
                let identifier = Item.media(rail: rail.id, id: item.id)
                snapshot.appendItems([identifier], toSection: section)
                if let old = previous?[item.id], old != item {
                    changed.append(identifier)
                }
            }
            if rail.onViewAll != nil {
                snapshot.appendItems([.viewAll(rail: rail.id)], toSection: section)
            }
            newMediaByRail[rail.id] = media
            if let old = railsByID[rail.id],
               old.title != rail.title || old.subtitle != rail.subtitle || old.systemImage != rail.systemImage
               || old.shape != rail.shape
            {
                retitled.append(section)
            }
        }
        if newRailsByID.isEmpty, isLoading {
            for rail in 0 ..< Self.placeholderRails {
                snapshot.appendSections([.placeholder(rail)])
                snapshot.appendItems((0 ..< Self.placeholderCards).map { .placeholder(rail, $0) })
            }
        }
        railsByID = newRailsByID
        mediaByRail = newMediaByRail
        snapshot.reconfigureItems(changed)
        snapshot.reloadSections(retitled)
        dataSource.apply(snapshot, animatingDifferences: false)
        if restyled {
            collectionView.collectionViewLayout.invalidateLayout()
            var snapshot = dataSource.snapshot()
            snapshot.reconfigureItems(collectionView.indexPathsForVisibleItems.compactMap(dataSource.itemIdentifier))
            dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    // MARK: Layout

    private func shape(inSection index: Int) -> MediaCardCell.Shape {
        guard case let .rail(id) = dataSource.sectionIdentifier(for: index) else { return .portrait }
        return railsByID[id]?.shape ?? .portrait
    }

    private func style(for shape: MediaCardCell.Shape) -> MediaCardCell.Style {
        let layout: MediaCarousel.Layout = shape == .portrait ? .portrait : .landscape
        let size = LayoutMetrics.cardSize(for: layout, sizeClass: nil, posterScale: posterScale)
        return MediaCardCell.Style(shape: shape, cardWidth: size.width.rounded(), showsLabels: showsLabels)
    }

    private func makeLayout() -> UICollectionViewLayout {
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        return UICollectionViewCompositionalLayout(sectionProvider: { [weak self] index, _ in
            self?.railSection(at: index)
        }, configuration: configuration)
    }

    private func railSection(at index: Int) -> NSCollectionLayoutSection {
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
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuous
        section.interGroupSpacing = LayoutMetrics.railSpacing(for: shape == .portrait ? .portrait : .landscape)
        let isFirst = index == 0
        let titleHeight = CardRailTitleView.height(hasSubtitle: rail(inSection: index)?.subtitle != nil)
        section.contentInsets = NSDirectionalEdgeInsets(
            top: Self.titleSpacing + LayoutMetrics.railVerticalInset,
            leading: insets.leading,
            bottom: LayoutMetrics.railVerticalInset + rowSpacing,
            trailing: insets.trailing,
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
                view.configure(title: rail?.title, subtitle: rail?.subtitle, systemImage: rail?.systemImage)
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
            cell.configure(media: media, context: context(for: media, shape: shape))
            cell.menu = { [weak self] in
                guard let self else { return nil }
                var menuEnvironment = MediaCardMenuEnvironment(environment)
                if let rail = railsByID[railID] {
                    menuEnvironment.offersDetails = rail.offersDetails
                    menuEnvironment.isInContinueWatching = rail.isInContinueWatching
                }
                return menu?.menu(for: media, services: services(for: media), in: menuEnvironment)
            }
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
        case let .viewAll(rail):
            railsByID[rail]?.onViewAll?()
        case .placeholder:
            break
        }
    }

    // MARK: Prefetching

    func collectionView(_: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        for indexPath in indexPaths {
            guard let item = dataSource.itemIdentifier(for: indexPath), prefetches[item] == nil,
                  let media = media(for: item)
            else { continue }
            let context = context(for: media, shape: shape(inSection: indexPath.section))
            prefetches[item] = Task { [weak self] in
                _ = await MediaCardCell.image(for: media, context: context)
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
        switch dataSource.itemIdentifier(for: indexPath) {
        case .media, .viewAll: true
        case .placeholder, nil: false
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
        guard let next = context.nextFocusedIndexPath,
              let section = dataSource.sectionIdentifier(for: next.section),
              context.previouslyFocusedIndexPath?.section != next.section,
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
        guard let next = context.nextFocusedIndexPath,
              let section = dataSource.sectionIdentifier(for: next.section),
              let item = dataSource.itemIdentifier(for: next)
        else {
            focusedSection = nil
            return
        }
        lastFocused[section] = item
        focusedSection = next.section
        if let playable = media(for: item)?.playableItem {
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

    /// The offset that puts the title of a row at the top.
    private func offset(forSection section: Int) -> CGFloat? {
        guard let title = collectionView.layoutAttributesForSupplementaryElement(
            ofKind: Self.titleKind,
            at: IndexPath(item: 0, section: section),
        ) else { return nil }
        let top = -collectionView.adjustedContentInset.top
        return max(top, title.frame.minY + top)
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

private final class CardRailTitleView: UICollectionReusableView {
    private static let font = UIFont.systemFont(ofSize: 36, weight: .semibold)
    private static let subtitleFont = UIFont.systemFont(ofSize: 20, weight: .regular)
    private static let subtitleSpacing: CGFloat = 2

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
        self.subtitle.text = subtitle
        self.subtitle.isHidden = subtitle == nil
        icon.isHidden = systemImage == nil
        icon.image = systemImage.flatMap { UIImage(systemName: "\($0).fill") ?? UIImage(systemName: $0) }
    }
}
