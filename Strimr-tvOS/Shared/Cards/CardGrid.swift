import SwiftUI
import UIKit

/// Grid of media cards that fills its screen. Empty and error states stay with the SwiftUI screen around it.
struct CardGrid<Header: View>: View {
    let items: [MediaDisplayItem]
    var isLoading = false
    var topInset: CGFloat = 48
    let onSelect: (MediaDisplayItem) -> Void
    var onItemAppeared: ((MediaDisplayItem) -> Void)?
    @ViewBuilder var header: Header

    @State private var menu = MediaCardMenuController()

    var body: some View {
        CardGridRepresentable(
            items: items,
            isLoading: isLoading,
            topInset: topInset,
            onSelect: onSelect,
            onItemAppeared: onItemAppeared,
            header: Header.self == EmptyView.self ? nil : AnyView(header),
            menu: menu,
        )
        .mediaCardMenuPresentation(menu)
    }
}

extension CardGrid where Header == EmptyView {
    init(
        items: [MediaDisplayItem],
        isLoading: Bool = false,
        topInset: CGFloat = 48,
        onSelect: @escaping (MediaDisplayItem) -> Void,
        onItemAppeared: ((MediaDisplayItem) -> Void)? = nil,
    ) {
        self.init(
            items: items,
            isLoading: isLoading,
            topInset: topInset,
            onSelect: onSelect,
            onItemAppeared: onItemAppeared,
        ) {
            EmptyView()
        }
    }
}

private struct CardGridRepresentable: UIViewControllerRepresentable {
    let items: [MediaDisplayItem]
    let isLoading: Bool
    let topInset: CGFloat
    let onSelect: (MediaDisplayItem) -> Void
    let onItemAppeared: ((MediaDisplayItem) -> Void)?
    let header: AnyView?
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
        controller.topInset = topInset
        controller.update(
            header: header,
            items: items,
            isLoading: isLoading,
            showsLabels: interface?.showsCardLabels ?? true,
            targetCardWidth: interface?.posterSize.gridCardWidth ?? 200,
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
        case media(String)
        case skeleton(Int)
    }

    private static let margin: CGFloat = 48
    private static let spacing: CGFloat = 32
    private static let skeletonCount = 18
    private static let headerSpacing: CGFloat = 48

    var environment = EnvironmentValues()
    var menu: MediaCardMenuController?
    var topInset: CGFloat = 48
    var onSelect: ((MediaDisplayItem) -> Void)?
    var onItemAppeared: ((MediaDisplayItem) -> Void)?

    private var mediaByID: [String: MediaDisplayItem] = [:]
    private var targetCardWidth: CGFloat = 200
    private var style = MediaCardCell.Style(cardWidth: 200)
    private var prefetches: [String: Task<Void, Never>] = [:]
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var headerHost: UIHostingController<AnyView>?
    private lazy var dataSource = UICollectionViewDiffableDataSource<Section, Item>(
        collectionView: collectionView,
    ) { [weak self] collectionView, indexPath, item in
        if item == .header {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "header", for: indexPath)
            self?.embedHeader(in: cell)
            return cell
        }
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
        header: AnyView?,
        items: [MediaDisplayItem],
        isLoading: Bool,
        showsLabels: Bool,
        targetCardWidth: CGFloat,
    ) {
        loadViewIfNeeded()
        updateHeader(header)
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

        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        if headerHost != nil {
            snapshot.appendSections([.header])
            snapshot.appendItems([.header])
        }
        snapshot.appendSections([.grid])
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
        UICollectionViewCompositionalLayout { [weak self] index, layoutEnvironment in
            guard let self else { return nil }
            if dataSource.sectionIdentifier(for: index) == .header {
                return headerSection()
            }
            return section(width: layoutEnvironment.container.effectiveContentSize.width)
        }
    }

    private func headerSection() -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(200))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: size,
            subitems: [NSCollectionLayoutItem(layoutSize: size)],
        )
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets = NSDirectionalEdgeInsets(
            top: topInset, leading: Self.margin, bottom: 0, trailing: Self.margin,
        )
        return section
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
            top: headerHost == nil ? topInset : Self.headerSpacing,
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

    /// A hosting configuration would not let the header's buttons take focus, a child hosting controller does.
    private func updateHeader(_ header: AnyView?) {
        guard let header else {
            headerHost?.willMove(toParent: nil)
            headerHost?.view.removeFromSuperview()
            headerHost?.removeFromParent()
            headerHost = nil
            return
        }
        let root = AnyView(
            header
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.self, environment),
        )
        if let headerHost {
            headerHost.rootView = root
        } else {
            let host = UIHostingController(rootView: root)
            host.sizingOptions = .intrinsicContentSize
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
            addChild(host)
            host.didMove(toParent: self)
            headerHost = host
        }
    }

    private func embedHeader(in cell: UICollectionViewCell) {
        guard let view = headerHost?.view, view.superview !== cell.contentView else { return }
        view.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
            view.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
            view.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor),
        ])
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
