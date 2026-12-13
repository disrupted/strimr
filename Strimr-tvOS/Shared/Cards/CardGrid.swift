import SwiftUI
import UIKit

/// Grid of media cards that fills its screen. Empty and error states stay with the SwiftUI screen around it.
struct CardGrid: View {
    let items: [MediaDisplayItem]
    var isLoading = false
    let onSelect: (MediaDisplayItem) -> Void
    var onItemAppeared: ((MediaDisplayItem) -> Void)?

    @State private var menu = MediaCardMenuController()

    var body: some View {
        CardGridRepresentable(
            items: items,
            isLoading: isLoading,
            onSelect: onSelect,
            onItemAppeared: onItemAppeared,
            menu: menu,
        )
        .mediaCardMenuPresentation(menu)
    }
}

private struct CardGridRepresentable: UIViewControllerRepresentable {
    let items: [MediaDisplayItem]
    let isLoading: Bool
    let onSelect: (MediaDisplayItem) -> Void
    let onItemAppeared: ((MediaDisplayItem) -> Void)?
    let menu: MediaCardMenuController

    func makeUIViewController(context _: Context) -> CardGridController {
        CardGridController()
    }

    func updateUIViewController(_ controller: CardGridController, context: Context) {
        let interface = context.environment[SettingsManager.self]?.interface
        controller.environment = context.environment
        controller.menu = menu
        controller.onSelect = onSelect
        controller.onItemAppeared = onItemAppeared
        controller.update(
            items: items,
            isLoading: isLoading,
            showsLabels: interface?.showsCardLabels ?? true,
            targetCardWidth: interface?.posterSize.gridCardWidth ?? 200,
        )
    }
}

final class CardGridController: UIViewController, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching {
    private nonisolated enum Item: Hashable {
        case media(String)
        case skeleton(Int)
    }

    private static let margin: CGFloat = 48
    private static let spacing: CGFloat = 32
    private static let skeletonCount = 18

    var environment = EnvironmentValues()
    var menu: MediaCardMenuController?
    var onSelect: ((MediaDisplayItem) -> Void)?
    var onItemAppeared: ((MediaDisplayItem) -> Void)?

    private var mediaByID: [String: MediaDisplayItem] = [:]
    private var targetCardWidth: CGFloat = 200
    private var style = MediaCardCell.Style(cardWidth: 200)
    private var prefetches: [String: Task<Void, Never>] = [:]
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private lazy var dataSource = UICollectionViewDiffableDataSource<Int, Item>(
        collectionView: collectionView,
    ) { [weak self] collectionView, indexPath, item in
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "card", for: indexPath)
        if let self, let cell = cell as? MediaCardCell {
            configure(cell, with: item)
        }
        return cell
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.prefetchDataSource = self
        collectionView.clipsToBounds = false
        collectionView.register(MediaCardCell.self, forCellWithReuseIdentifier: "card")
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

    func update(items: [MediaDisplayItem], isLoading: Bool, showsLabels: Bool, targetCardWidth: CGFloat) {
        loadViewIfNeeded()
        var seen = Set<String>()
        let items = items.filter { seen.insert($0.id).inserted }
        let changed = items.filter { item in
            mediaByID[item.id].map { $0 != item } ?? false
        }
        mediaByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })

        var newStyle = style
        newStyle.showsLabels = showsLabels
        let restyled = newStyle != style || targetCardWidth != self.targetCardWidth
        style = newStyle
        self.targetCardWidth = targetCardWidth

        var snapshot = NSDiffableDataSourceSnapshot<Int, Item>()
        snapshot.appendSections([0])
        if items.isEmpty, isLoading {
            snapshot.appendItems((0 ..< Self.skeletonCount).map(Item.skeleton))
        } else {
            snapshot.appendItems(items.map { .media($0.id) })
            snapshot.reconfigureItems(changed.map { .media($0.id) })
        }
        dataSource.apply(snapshot, animatingDifferences: false)
        if restyled {
            collectionView.collectionViewLayout.invalidateLayout()
            reconfigureVisibleItems()
        }
    }

    // MARK: Layout

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] _, layoutEnvironment in
            self?.section(width: layoutEnvironment.container.effectiveContentSize.width)
        }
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
            top: Self.margin, leading: Self.margin, bottom: Self.margin, trailing: Self.margin,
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

    // MARK: Cells

    private func configure(_ cell: MediaCardCell, with item: Item) {
        guard let media = media(for: item) else {
            cell.configure(media: nil, context: context(for: nil))
            return
        }
        cell.configure(media: media, context: context(for: media))
        cell.onSelect = { [weak self] in
            self?.onSelect?(media)
        }
        cell.menu = { [weak self] in
            guard let self else { return nil }
            return menu?.menu(
                for: media,
                services: services(for: media),
                in: MediaCardMenuEnvironment(environment),
            )
        }
    }

    private func media(for item: Item?) -> MediaDisplayItem? {
        guard case let .media(id) = item else { return nil }
        return mediaByID[id]
    }

    private func media(at indexPath: IndexPath) -> MediaDisplayItem? {
        media(for: dataSource.itemIdentifier(for: indexPath))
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
        guard let media = media(at: indexPath) else { return }
        onItemAppeared?(media)
    }

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        media(at: indexPath) != nil
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let media = media(at: indexPath) else { return }
        onSelect?(media)
    }
}
