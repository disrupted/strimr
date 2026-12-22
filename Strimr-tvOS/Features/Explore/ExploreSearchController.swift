import SwiftUI
import UIKit

struct ExploreSearchRoute: Hashable {}

/// Searches the active source with the system search page.
struct ExploreSearchView: View {
    @Environment(ExploreSourceRegistry.self) private var registry
    @State private var viewModel: ExploreSearchViewModel
    let onSelectItem: (ExploreItem) -> Void

    init(viewModel: ExploreSearchViewModel, onSelectItem: @escaping (ExploreItem) -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectItem = onSelectItem
    }

    var body: some View {
        ExploreSearchRepresentable(
            viewModel: viewModel,
            prompt: String(localized: "explore.search.prompt \(registry.activeSource?.displayName ?? "")"),
            onSelectItem: onSelectItem,
        )
        .ignoresSafeArea()
        .background(Color("Background").ignoresSafeArea())
        .task(id: viewModel.trimmedQuery) {
            await viewModel.search()
        }
    }
}

private struct ExploreSearchRepresentable: UIViewControllerRepresentable {
    let viewModel: ExploreSearchViewModel
    let prompt: String
    let onSelectItem: (ExploreItem) -> Void

    func makeUIViewController(context _: Context) -> ExploreSearchController {
        ExploreSearchController(viewModel: viewModel)
    }

    func updateUIViewController(_ controller: ExploreSearchController, context: Context) {
        controller.environment = context.environment
        controller.prompt = prompt
        controller.onSelect = onSelectItem
    }
}

final class ExploreSearchController: UIViewController, UISearchResultsUpdating {
    var environment: EnvironmentValues {
        get { results.environment }
        set { results.environment = newValue }
    }

    var prompt = "" {
        didSet {
            searchController.searchBar.placeholder = prompt
            results.prompt = prompt
        }
    }

    var onSelect: ((ExploreItem) -> Void)? {
        get { results.onSelect }
        set { results.onSelect = newValue }
    }

    private let viewModel: ExploreSearchViewModel
    private let results: ExploreSearchResultsController
    private let searchController: UISearchController

    init(viewModel: ExploreSearchViewModel) {
        self.viewModel = viewModel
        results = ExploreSearchResultsController(viewModel: viewModel)
        searchController = UISearchController(searchResultsController: results)
        super.init(nibName: nil, bundle: nil)
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchControllerObservedScrollView = results.scrollView
        let searchBar = searchController.searchBar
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

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        if text != viewModel.query {
            viewModel.query = text
        }
    }
}

private final class ExploreSearchResultsController: UIViewController {
    var environment = EnvironmentValues() {
        didSet {
            rails.environment = environment
            setNeedsUpdateProperties()
        }
    }

    var onSelect: ((ExploreItem) -> Void)?
    var prompt = "" {
        didSet { setNeedsUpdateProperties() }
    }

    private let viewModel: ExploreSearchViewModel
    private let rails = CardRailsController()

    var scrollView: UIScrollView {
        rails.scrollView
    }

    init(viewModel: ExploreSearchViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
        rails.insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: LayoutMetrics.pageMargin)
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
        let content = viewModel.isActive ? makeRails() : []
        rails.update(
            rails: content,
            isLoading: false,
            showsLabels: interface?.showsCardLabels ?? true,
            posterScale: interface?.posterSize.scale ?? 1,
        )
        rails.view.isHidden = content.isEmpty
        contentUnavailableConfiguration = content.isEmpty ? message : nil
    }

    private func makeRails() -> [CardRail] {
        let onSelect: (ExploreItem) -> Void = { [weak self] item in self?.onSelect?(item) }
        var order: [ExploreItemKind] = []
        var items: [ExploreItemKind: [ExploreItem]] = [:]
        for item in viewModel.results {
            if items[item.kind] == nil {
                order.append(item.kind)
            }
            items[item.kind, default: []].append(item)
        }
        return order.map { kind in
            CardRail(
                id: kind.rawValue,
                title: kind == .movie ? SearchFilter.movies.title : SearchFilter.shows.title,
                systemImage: kind == .movie ? "film" : "tv",
                items: [],
                exploreItems: items[kind] ?? [],
                onSelectExplore: onSelect,
            )
        }
    }

    private var message: UIContentUnavailableConfiguration {
        if viewModel.isActive, viewModel.isSearching {
            var configuration = UIContentUnavailableConfiguration.loading()
            configuration.text = String(localized: "search.loading")
            return configuration
        }
        var configuration = UIContentUnavailableConfiguration.search()
        if let error = viewModel.errorMessage, viewModel.isActive {
            configuration.image = UIImage(systemName: "exclamationmark.triangle.fill")
            configuration.text = error
            configuration.secondaryText = nil
        } else if viewModel.isActive, viewModel.hasSearched {
            configuration.image = UIImage(systemName: "film.stack")
            configuration.text = String(localized: "common.empty.nothingToShow")
            configuration.secondaryText = String(localized: "explore.search.empty \(viewModel.trimmedQuery)")
        } else {
            configuration.image = UIImage(systemName: "magnifyingglass")
            configuration.text = String(localized: "tabs.search")
            let prompt = prompt.trimmingCharacters(in: .whitespaces)
            configuration.secondaryText = prompt == configuration.text ? nil : prompt
        }
        return configuration
    }
}
