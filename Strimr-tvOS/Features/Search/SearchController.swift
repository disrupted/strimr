import SwiftUI
import UIKit

/// The system search page: the tvOS keyboard and search field above rows of results, one row per kind.
final class SearchController: UIViewController, UISearchResultsUpdating, UISearchBarDelegate {
    var environment: EnvironmentValues {
        get { results.environment }
        set { results.environment = newValue }
    }

    var menu: MediaCardMenuController? {
        get { results.menu }
        set { results.menu = newValue }
    }

    var onSelect: ((SearchResultSource) -> Void)? {
        get { results.onSelect }
        set { results.onSelect = newValue }
    }

    private let viewModel: SearchViewModel
    private let results: SearchResultsController
    private let searchController: UISearchController
    private var appliedRequestID: UUID?

    init(viewModel: SearchViewModel) {
        self.viewModel = viewModel
        results = SearchResultsController(viewModel: viewModel)
        searchController = UISearchController(searchResultsController: results)
        super.init(nibName: nil, bundle: nil)
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchControllerObservedScrollView = results.scrollView
        let searchBar = searchController.searchBar
        searchBar.delegate = self
        searchBar.placeholder = String(localized: "search.prompt")
        searchBar.autocapitalizationType = .none
        searchBar.autocorrectionType = .no
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private lazy var focusCoordinator = FocusCoordinator(self)

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        focusCoordinator.target.map { [$0] } ?? super.preferredFocusEnvironments
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        focusCoordinator.allows(context) && super.shouldUpdateFocus(in: context)
    }

    override func loadView() {
        view = focusCoordinator.makePageView(holdsFocusWhenEmpty: false)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let container = UISearchContainerViewController(searchController: searchController)
        addChild(container)
        container.view.frame = view.bounds
        container.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(container.view)
        container.didMove(toParent: self)
    }

    func apply(_ request: SearchRequestToken?) {
        guard let request, request.id != appliedRequestID else { return }
        appliedRequestID = request.id
        searchController.searchBar.text = request.query
        viewModel.query = request.query
        viewModel.submitSearch()
    }

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        guard text != viewModel.query else { return }
        viewModel.query = text
        viewModel.queryDidChange()
    }

    func searchBarSearchButtonClicked(_: UISearchBar) {
        viewModel.submitSearch()
    }
}

struct SearchRequestToken: Equatable {
    let id = UUID()
    let query: String
}

private final class SearchResultsController: UIViewController {
    private enum Group: String {
        case movies
        case shows
        case episodes
        case collections
        case playlists

        init?(_ kind: MediaKind) {
            switch kind {
            case .movie, .clip: self = .movies
            case .series, .season: self = .shows
            case .episode: self = .episodes
            case .collection: self = .collections
            case .playlist: self = .playlists
            case .folder, .unknown: return nil
            }
        }

        var title: String {
            switch self {
            case .movies: SearchFilter.movies.title
            case .shows: SearchFilter.shows.title
            case .episodes: SearchFilter.episodes.title
            case .collections: LibraryDetailTab.collections.title
            case .playlists: LibraryDetailTab.playlists.title
            }
        }

        var systemImage: String {
            switch self {
            case .movies: "film"
            case .shows: "tv"
            case .episodes: "play.rectangle.on.rectangle"
            case .collections: LibraryDetailTab.collections.systemImageName
            case .playlists: LibraryDetailTab.playlists.systemImageName
            }
        }
    }

    var environment = EnvironmentValues() {
        didSet {
            rails.environment = environment
            setNeedsUpdateProperties()
        }
    }

    var menu: MediaCardMenuController? {
        didSet { rails.menu = menu }
    }

    var onSelect: ((SearchResultSource) -> Void)?

    private let viewModel: SearchViewModel
    private let rails = CardRailsController()
    private var results: [MergedSearchResult] = []

    var scrollView: UIScrollView {
        rails.scrollView
    }

    init(viewModel: SearchViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
        rails.insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: LayoutMetrics.pageMargin)
        rails.onSelect = { [weak self] media in
            self?.select(media)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [rails]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(rails)
        rails.view.frame = view.bounds
        rails.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(rails.view)
        rails.didMove(toParent: self)
    }

    override func updateProperties() {
        super.updateProperties()
        let interface = environment[SettingsManager.self]?.interface
        let hasQuery = viewModel.hasQuery
        results = hasQuery ? viewModel.items : []
        var content = makeRails(for: results)
        if !content.isEmpty, !viewModel.unavailableServerNames.isEmpty {
            content.append(CardRail(
                id: "unavailable",
                title: "",
                items: [],
                message: CardRailMessage(text: unavailableNote),
            ))
        }
        rails.update(
            rails: content,
            isLoading: false,
            showsLabels: interface?.showsCardLabels ?? true,
            posterScale: interface?.posterSize.scale ?? 1,
        )
        rails.view.isHidden = content.isEmpty
        contentUnavailableConfiguration = message(hasQuery: hasQuery, isEmpty: content.isEmpty)
    }

    private func makeRails(for results: [MergedSearchResult]) -> [CardRail] {
        var order: [Group] = []
        var items: [Group: [MediaDisplayItem]] = [:]
        for result in results {
            guard let group = Group(result.media.type) else { continue }
            if items[group] == nil {
                order.append(group)
            }
            items[group, default: []].append(result.media)
        }
        return order.map { group in
            CardRail(
                id: group.rawValue,
                title: group.title,
                systemImage: group.systemImage,
                shape: group == .episodes ? .landscape : .portrait,
                items: items[group] ?? [],
            )
        }
    }

    private var unavailableNote: String {
        let names = viewModel.unavailableServerNames.formatted(.list(type: .and))
        return String(localized: "search.serverUnavailable \(names)")
    }

    private func message(hasQuery: Bool, isEmpty: Bool) -> UIContentUnavailableConfiguration? {
        guard isEmpty else { return nil }
        if hasQuery, viewModel.isLoading {
            var configuration = UIContentUnavailableConfiguration.loading()
            configuration.text = String(localized: "search.loading")
            return configuration
        }
        var configuration = UIContentUnavailableConfiguration.search()
        if !hasQuery {
            configuration.image = UIImage(systemName: "magnifyingglass")
            configuration.text = String(localized: "search.empty.title")
            configuration.secondaryText = String(localized: "search.empty.description")
        } else if let error = viewModel.errorMessage {
            configuration.image = UIImage(systemName: "exclamationmark.triangle.fill")
            configuration.text = error
            configuration.secondaryText = nil
        } else {
            configuration.image = UIImage(systemName: "film.stack")
            configuration.text = String(localized: "search.noResults.title")
            configuration.secondaryText = viewModel.unavailableServerNames.isEmpty ? nil : unavailableNote
        }
        return configuration
    }

    private func select(_ media: MediaDisplayItem) {
        guard let result = results.first(where: { $0.media.id == media.id && $0.media.server == media.server })
        else { return }
        guard result.sources.count > 1 else {
            onSelect?(result.primarySource)
            return
        }
        let panel = MediaSourcePanel.make(
            title: String(localized: "search.serverSelection.title"),
            sources: result.sourcesByQuality,
            registry: environment[ServerRegistry.self],
            libraryStore: environment[LibraryStore.self],
            onSelect: { [weak self] source in self?.onSelect?(source) },
        )
        (UIApplication.shared.frontController ?? self).present(panel, animated: true)
    }
}
