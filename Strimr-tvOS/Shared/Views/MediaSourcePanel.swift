import UIKit

enum MediaSourcePanel {
    static func make(
        title: String,
        sources: [SearchResultSource],
        registry: ServerRegistry?,
        libraryStore: LibraryStore?,
        onSelect: @escaping (SearchResultSource) -> Void,
    ) -> PanelController {
        PanelController(
            content: MediaSourceListController(
                title: title,
                sources: sources,
                registry: registry,
                libraryStore: libraryStore,
                onSelect: onSelect,
            ),
            placement: .side,
        )
    }
}

/// Lists the copies of a title, best quality first, with their server, library and quality.
private final class MediaSourceListController: UIViewController, UICollectionViewDelegate {
    private let sources: [SearchResultSource]
    private let registry: ServerRegistry?
    private let libraryStore: LibraryStore?
    private let onSelect: (SearchResultSource) -> Void
    private let collectionView = PanelList.makeCollectionView()
    private lazy var dataSource = makeDataSource()
    private var details: [String: MediaCopyDetails] = [:]
    private var loading: Task<Void, Never>?

    init(
        title: String,
        sources: [SearchResultSource],
        registry: ServerRegistry?,
        libraryStore: LibraryStore?,
        onSelect: @escaping (SearchResultSource) -> Void,
    ) {
        self.sources = sources
        self.registry = registry
        self.libraryStore = libraryStore
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        loading?.cancel()
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.delegate = self
        PanelList.install(collectionView, in: self)
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(sources.map(\.id))
        dataSource.apply(snapshot, animatingDifferences: false)
        loading = Task { [weak self] in await self?.loadDetails() }
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Int, String> {
        let sourcesByID = Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            guard let self, let source = sourcesByID[id] else { return }
            let item = source.media.playableItem
            let details = details[id] ?? MediaCopyDetails()
            var configuration = UIListContentConfiguration.subtitleCell()
            configuration.image = UIImage(systemName: "server.rack")
            configuration.text = source.serverName
            configuration.secondaryText = item.flatMap { self.libraryLine(for: $0, details: details) }
            cell.contentConfiguration = configuration
            if let quality = details.qualityLabel ?? item?.playbackResolutionLabel {
                cell.accessories = [.label(text: quality)]
            } else {
                cell.accessories = []
            }
        }
        let header = PanelList.header { [weak self] _ in self?.title }
        let dataSource = UICollectionViewDiffableDataSource<Int, String>(collectionView: collectionView) {
            collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func libraryLine(for item: MediaItem, details: MediaCopyDetails) -> String? {
        let library = libraryStore.flatMap { details.libraryTitle(for: item, libraryStore: $0) }
        let parts = [library, details.bitrateText].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func loadDetails() async {
        await withTaskGroup(of: (String, MediaCopyDetails).self) { group in
            for source in sources {
                guard let item = source.media.playableItem,
                      let detail = registry?.services(for: source.server)?.detail
                else { continue }
                group.addTask { await (source.id, MediaCopyDetails.load(for: item, detail: detail)) }
            }
            for await (id, value) in group {
                details[id] = value
                var snapshot = dataSource.snapshot()
                snapshot.reconfigureItems([id])
                await dataSource.apply(snapshot, animatingDifferences: false)
            }
        }
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: indexPath),
              let source = sources.first(where: { $0.id == id })
        else { return }
        let onSelect = onSelect
        presentingViewController?.dismiss(animated: true) {
            onSelect(source)
        }
    }
}
