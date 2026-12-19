import SwiftUI
import UIKit

final class LiveTVSearchController: UIViewController, UISearchResultsUpdating {
    enum Result {
        case channel(LiveTVChannel)
        case program(LiveTVProgram)
    }

    private let results: LiveTVSearchResultsController
    private let searchController: UISearchController

    init(store: LiveTVStore, onSelect: @escaping (Result) -> Void) {
        results = LiveTVSearchResultsController(store: store)
        searchController = UISearchController(searchResultsController: results)
        super.init(nibName: nil, bundle: nil)
        results.onSelect = { [weak self] result in
            self?.dismiss(animated: true) { onSelect(result) }
        }
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchControllerObservedScrollView = results.collectionView
        let searchBar = searchController.searchBar
        searchBar.placeholder = String(localized: "livetv.search.prompt")
        searchBar.autocapitalizationType = .none
        searchBar.autocorrectionType = .no
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(named: "Background")
        let container = UISearchContainerViewController(searchController: searchController)
        addChild(container)
        container.view.frame = view.bounds
        container.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(container.view)
        container.didMove(toParent: self)
    }

    func updateSearchResults(for searchController: UISearchController) {
        results.query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private final class LiveTVSearchResultsController: UIViewController, UICollectionViewDelegate {
    private nonisolated enum Section: Hashable {
        case channels
        case programs
    }

    private nonisolated enum Item: Hashable {
        case channel(LiveTVChannelIdentity)
        case program(LiveTVProgramIdentity)
    }

    var onSelect: ((LiveTVSearchController.Result) -> Void)?
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            reload()
        }
    }

    let collectionView: UICollectionView
    private let store: LiveTVStore
    private lazy var dataSource = makeDataSource()
    private var loadedPrograms: [LiveTVProgram]?
    private var isLoadingPrograms = true
    private var channels: [LiveTVChannelIdentity: LiveTVChannel] = [:]
    private var programs: [LiveTVProgramIdentity: LiveTVProgram] = [:]

    init(store: LiveTVStore) {
        self.store = store
        var configuration = UICollectionLayoutListConfiguration(appearance: .grouped)
        configuration.backgroundColor = .clear
        configuration.headerMode = .supplementary
        collectionView = UICollectionView(
            frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration),
        )
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
        Task { [weak self] in await self?.loadPrograms() }
        reload()
    }

    private func loadPrograms() async {
        let now = Date()
        do {
            loadedPrograms = try await store.service.programs(
                from: now, to: now.addingTimeInterval(LiveTVProgramSearch.window),
            )
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            LiveTVErrorReporting.capture(error)
        }
        isLoadingPrograms = false
        reload()
    }

    private func reload() {
        guard isViewLoaded else { return }
        let matchingChannels = LiveTVProgramSearch.matchingChannels(store.channels, query: query)
        let matchingPrograms = LiveTVProgramSearch.matchingPrograms(
            loadedPrograms ?? store.programs, query: query, now: Date(),
        )
        channels = Dictionary(matchingChannels.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        programs = Dictionary(matchingPrograms.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<Item>()
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        if !matchingChannels.isEmpty {
            snapshot.appendSections([.channels])
            snapshot.appendItems(
                matchingChannels.map { Item.channel($0.identity) }.filter { seen.insert($0).inserted },
                toSection: .channels,
            )
        }
        if !matchingPrograms.isEmpty {
            snapshot.appendSections([.programs])
            snapshot.appendItems(
                matchingPrograms.map { Item.program($0.identity) }.filter { seen.insert($0).inserted },
                toSection: .programs,
            )
        }
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter(dataSource.snapshot().itemIdentifiers.contains))
        dataSource.apply(snapshot, animatingDifferences: false)
        contentUnavailableConfiguration = message(isEmpty: snapshot.numberOfItems == 0)
    }

    private func message(isEmpty: Bool) -> UIContentUnavailableConfiguration? {
        guard isEmpty, !query.isEmpty else { return nil }
        if isLoadingPrograms {
            return .loading()
        }
        var configuration = UIContentUnavailableConfiguration.search()
        configuration.text = String(localized: "livetv.search.empty")
        return configuration
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            guard let self else { return }
            var configuration = UIListContentConfiguration.subtitleCell()
            switch item {
            case let .channel(id):
                guard let channel = channels[id] else { return }
                configuration.image = UIImage(systemName: "tv")
                configuration.text = channel.displayTitle
            case let .program(id):
                guard let program = programs[id] else { return }
                configuration.text = program.showTitle
                configuration.secondaryText = subtitle(program)
                configuration.secondaryTextProperties.color = .systemGray
            }
            cell.contentConfiguration = configuration
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader,
        ) { [weak self] header, _, indexPath in
            var content = UIListContentConfiguration.groupedHeader()
            let section = self?.dataSource.sectionIdentifier(for: indexPath.section)
            content.text = String(localized: section == .channels ? "livetv.search.channels" : "livetv.search.programs")
            header.contentConfiguration = content
        }
        let dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) {
            collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: item)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func subtitle(_ program: LiveTVProgram) -> String {
        let time = program.startDate.formatted(.dateTime.weekday().hour().minute())
        let channel = store.channel(for: program.channelIdentity)?.displayTitle
        return [program.episodeLabel, time, channel].compactMap(\.self).joined(separator: " · ")
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        switch dataSource.itemIdentifier(for: indexPath) {
        case let .channel(id): channels[id].map { onSelect?(.channel($0)) }
        case let .program(id): programs[id].map { onSelect?(.program($0)) }
        case nil: break
        }
    }
}
