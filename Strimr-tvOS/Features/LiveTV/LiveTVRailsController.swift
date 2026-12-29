import SwiftUI
import UIKit

struct LiveTVRail {
    enum Kind {
        case cards
        case rows
        case message
    }

    let id: String
    var title: String?
    var kind = Kind.cards
    var items: [LiveTVRailItem]
}

struct LiveTVRailItem {
    let id: String
    var content: LiveTVCardCell.Content
    var onSelect: (() -> Void)?
    var onFocus: (() -> Void)?
    var menu: (() -> [UIMenuElement])?
}

final class LiveTVRailsController: UIViewController, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching {
    private nonisolated struct ItemID: Hashable {
        let rail: String
        let id: String
    }

    private static let titleFont = UIFont.systemFont(ofSize: 36, weight: .semibold)
    private static let titleSpacing: CGFloat = 12
    private static let rowsMaxWidth: CGFloat = 1100

    var services: MediaServices?
    var posterScale: CGFloat = 1 {
        didSet {
            guard posterScale != oldValue else { return }
            collectionView.collectionViewLayout.invalidateLayout()
        }
    }

    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private lazy var dataSource = makeDataSource()
    private var rails: [String: LiveTVRail] = [:]
    private var items: [ItemID: LiveTVRailItem] = [:]
    private let preloader = CardArtworkPreloader()
    private var focusedSection: String?
    private var lastFocused: [String: ItemID] = [:]

    var scrollView: UIScrollView {
        collectionView
    }

    var isEmpty: Bool {
        items.isEmpty
    }

    var focusRows: [FocusRow] {
        dataSource.snapshot().sectionIdentifiers.enumerated().compactMap { index, id in
            guard rails[id]?.kind != .message else { return nil }
            return .section(index, of: collectionView) { [weak self] in
                guard let self else { return nil }
                return lastFocused[id].flatMap(dataSource.indexPath(for:))
            }
        }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.prefetchDataSource = self
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateBottomInset()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        collectionView.collectionViewLayout.invalidateLayout()
    }

    func update(_ newRails: [LiveTVRail]) {
        loadViewIfNeeded()
        var snapshot = NSDiffableDataSourceSnapshot<String, ItemID>()
        var newRailsByID: [String: LiveTVRail] = [:]
        var newItems: [ItemID: LiveTVRailItem] = [:]
        var changed: [ItemID] = []
        var relaidOut: [String] = []
        for rail in newRails where !rail.items.isEmpty && newRailsByID[rail.id] == nil {
            newRailsByID[rail.id] = rail
            snapshot.appendSections([rail.id])
            if let old = rails[rail.id], old.title != rail.title || old.kind != rail.kind {
                relaidOut.append(rail.id)
            }
            var ids: [ItemID] = []
            for item in rail.items {
                let id = ItemID(rail: rail.id, id: item.id)
                guard newItems.updateValue(item, forKey: id) == nil else { continue }
                ids.append(id)
                if let old = items[id], old.content != item.content {
                    changed.append(id)
                }
            }
            snapshot.appendItems(ids, toSection: rail.id)
        }
        rails = newRailsByID
        items = newItems
        let current = Set(dataSource.snapshot().sectionIdentifiers)
        snapshot.reloadSections(relaidOut.filter(current.contains))
        let existing = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(changed.filter(existing.contains))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    // MARK: Layout

    private func makeLayout() -> UICollectionViewLayout {
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.interSectionSpacing = 24
        return UICollectionViewCompositionalLayout(sectionProvider: { [weak self] index, environment in
            self?.section(at: index, environment: environment)
        }, configuration: configuration)
    }

    private func section(at index: Int, environment: any NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        let sections = dataSource.snapshot().sectionIdentifiers
        guard sections.indices.contains(index), let rail = rails[sections[index]] else { return nil }
        let section: NSCollectionLayoutSection
        switch rail.kind {
        case .cards:
            let style = LiveTVCardCell.style(posterScale: posterScale)
            let size = NSCollectionLayoutSize(
                widthDimension: .absolute(style.cardWidth), heightDimension: .absolute(style.cellHeight),
            )
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [NSCollectionLayoutItem(
                layoutSize: size,
            )])
            section = NSCollectionLayoutSection(group: group)
            section.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
            section.interGroupSpacing = LayoutMetrics.railSpacing(for: .landscape)
            let inset = LayoutMetrics.railVerticalInset
            section.contentInsets = NSDirectionalEdgeInsets(top: inset, leading: 0, bottom: inset, trailing: 0)
        case .rows, .message:
            var configuration = UICollectionLayoutListConfiguration(appearance: .grouped)
            configuration.backgroundColor = .clear
            configuration.headerMode = .none
            section = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
            let width = environment.container.effectiveContentSize.width
            let trailing = max(0, width - view.safeAreaInsets.left - view.safeAreaInsets.right - Self.rowsMaxWidth)
            section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: trailing)
        }
        section.contentInsetsReference = .safeArea
        if rail.title != nil {
            let header = NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: NSCollectionLayoutSize(
                    widthDimension: .fractionalWidth(1),
                    heightDimension: .absolute(Self.titleFont.lineHeight.rounded(.up) + Self.titleSpacing),
                ),
                elementKind: UICollectionView.elementKindSectionHeader,
                alignment: .top,
            )
            section.boundarySupplementaryItems = [header]
        }
        return section
    }

    /// Room below the last row, so that it can still scroll up to the top.
    private func updateBottomInset() {
        let sections = dataSource.snapshot().sectionIdentifiers
        var bottom: CGFloat = 0
        if let last = sections.indices.last, let top = top(ofSection: last) {
            let content = collectionView.collectionViewLayout.collectionViewContentSize.height
            bottom = max(0, collectionView.bounds.height - (content - top))
        }
        if abs(collectionView.contentInset.bottom - bottom) > 0.5 {
            collectionView.contentInset.bottom = bottom
        }
    }

    private func top(ofSection section: Int) -> CGFloat? {
        let indexPath = IndexPath(item: 0, section: section)
        let layout = collectionView.collectionViewLayout
        return layout.layoutAttributesForSupplementaryView(
            ofKind: UICollectionView.elementKindSectionHeader, at: indexPath,
        )?.frame.minY ?? layout.layoutAttributesForItem(at: indexPath)?.frame.minY
    }

    // MARK: Cells

    private func makeDataSource() -> UICollectionViewDiffableDataSource<String, ItemID> {
        let card = UICollectionView.CellRegistration<LiveTVCardCell, ItemID> { [weak self] cell, _, id in
            guard let self, let item = items[id] else { return }
            cell.configure(item.content, context: cardContext)
        }
        let row = UICollectionView.CellRegistration<UICollectionViewListCell, ItemID> { [weak self] cell, _, id in
            guard let item = self?.items[id] else { return }
            var configuration = UIListContentConfiguration.subtitleCell()
            configuration.text = item.content.title
            configuration.secondaryText = item.content.subtitle
            configuration.secondaryTextProperties.color = .systemGray
            cell.contentConfiguration = configuration
            cell.accessories = item.onSelect == nil ? [] : [.disclosureIndicator()]
            cell.accessibilityLabel = item.content.accessibilityLabel
        }
        let message = UICollectionView.CellRegistration<UICollectionViewListCell, ItemID> { [weak self] cell, _, id in
            guard let item = self?.items[id] else { return }
            var configuration = UIListContentConfiguration.cell()
            configuration.text = item.content.title
            configuration.textProperties.color = .secondaryLabel
            cell.contentConfiguration = configuration
            cell.backgroundConfiguration = .clear()
        }
        let header = UICollectionView.SupplementaryRegistration<LiveTVRailTitleView>(
            elementKind: UICollectionView.elementKindSectionHeader,
        ) { [weak self] view, _, indexPath in
            guard let self else { return }
            let sections = dataSource.snapshot().sectionIdentifiers
            view.label.text = sections.indices.contains(indexPath.section)
                ? rails[sections[indexPath.section]]?.title
                : nil
        }
        let dataSource = UICollectionViewDiffableDataSource<String, ItemID>(collectionView: collectionView) {
            [weak self] collectionView, indexPath, id in
            switch self?.rails[id.rail]?.kind {
            case .rows: collectionView.dequeueConfiguredReusableCell(using: row, for: indexPath, item: id)
            case .message: collectionView.dequeueConfiguredReusableCell(using: message, for: indexPath, item: id)
            case .cards, nil: collectionView.dequeueConfiguredReusableCell(using: card, for: indexPath, item: id)
            }
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func item(at indexPath: IndexPath) -> LiveTVRailItem? {
        dataSource.itemIdentifier(for: indexPath).flatMap { items[$0] }
    }

    private var cardContext: MediaCardCell.Context {
        MediaCardCell.Context(
            style: LiveTVCardCell.style(posterScale: posterScale),
            services: services,
            settings: nil,
            scale: traitCollection.displayScale,
        )
    }

    // MARK: Prefetching

    func collectionView(_: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        preloader.preload(indexPaths.compactMap(artwork(at:)))
    }

    func collectionView(_: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        preloader.cancel(indexPaths.compactMap(artwork(at:)))
    }

    private func artwork(at indexPath: IndexPath) -> CardArtwork? {
        guard let id = dataSource.itemIdentifier(for: indexPath), rails[id.rail]?.kind == .cards,
              let content = items[id]?.content, content.artworkPath != nil
        else { return nil }
        return content.artwork(context: cardContext)
    }

    // MARK: Interaction

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        guard let id = dataSource.itemIdentifier(for: indexPath) else { return false }
        return rails[id.rail]?.kind != .message
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        item(at: indexPath)?.onSelect?()
    }

    func collectionView(
        _: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point _: CGPoint,
    ) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first, let menu = item(at: indexPath)?.menu?(), !menu.isEmpty
        else { return nil }
        return UIContextMenuConfiguration(actionProvider: { _ in UIMenu(children: menu) })
    }

    func collectionView(
        _: UICollectionView,
        didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
        with _: UIFocusAnimationCoordinator,
    ) {
        guard let indexPath = context.nextFocusedIndexPath, let id = dataSource.itemIdentifier(for: indexPath)
        else { return }
        focusedSection = id.rail
        lastFocused[id.rail] = id
        items[id]?.onFocus?()
    }

    /// The focus engine only scrolls far enough to show the card, which would cut the title of its row off.
    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity _: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>,
    ) {
        guard let focusedSection, rails[focusedSection]?.kind == .cards,
              let index = dataSource.snapshot().indexOfSection(focusedSection),
              let top = top(ofSection: index)
        else { return }
        let first = dataSource.snapshot().sectionIdentifiers.first == focusedSection
        targetContentOffset.pointee.y = first ? -scrollView.adjustedContentInset.top : top
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .playPause }),
              let cell = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UICollectionViewCell,
              let indexPath = collectionView.indexPath(for: cell),
              let item = item(at: indexPath), let onSelect = item.onSelect
        else {
            super.pressesBegan(presses, with: event)
            return
        }
        onSelect()
    }
}

private final class LiveTVRailTitleView: UICollectionReusableView {
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 36, weight: .semibold)
        label.textColor = UIColor(Color.textPrimary)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
