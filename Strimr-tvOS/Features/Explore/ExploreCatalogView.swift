import SwiftUI
import UIKit

/// A catalog title that Seerr doesn't show: the backdrop behind its hero, watchlist, library copies and related titles.
struct ExploreCatalogView: View {
    let viewModel: ExploreDetailViewModel
    let onSelectItem: (ExploreItem) -> Void
    let onSelectCopy: (MediaItem) -> Void

    @State private var expandedSummary: ExpandedSummary?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ExploreHeroBackgroundView(item: viewModel.item)

            CardRails(
                rails: rails,
                header: CardRailsHeader(
                    make: { [viewModel] in ExploreCatalogHeaderController(viewModel: viewModel) },
                    update: { controller, _ in
                        guard let controller = controller as? ExploreCatalogHeaderController else { return }
                        controller.onSelectCopy = onSelectCopy
                        controller.onExpandSummary = { expandedSummary = ExpandedSummary(content: $0) }
                    },
                ),
                onSelect: { _ in },
            )
        }
        .toolbar(.hidden, for: .tabBar)
        .uiKitPresentation(item: $expandedSummary) { [item = viewModel.item] state, environment in
            DetailSummaryController(
                catalog: state.content, backdrop: ExploreHeroBackgroundView(item: item), environment: environment,
            )
        }
    }

    private var rails: [CardRail] {
        guard !viewModel.related.isEmpty else { return [] }
        var rail = CardRail(id: "related", title: String(localized: "explore.detail.related"), items: [])
        rail.exploreItems = viewModel.related
        rail.onSelectExplore = onSelectItem
        return [rail]
    }
}

private struct ExpandedSummary: Identifiable {
    let id = UUID()
    let content: CatalogHeroTextContent
}

final class ExploreCatalogHeaderController: UIViewController, FocusRowsProviding {
    private static let heroWidth: CGFloat = 0.6

    var onSelectCopy: ((MediaItem) -> Void)?
    var onExpandSummary: ((CatalogHeroTextContent) -> Void)?

    private let viewModel: ExploreDetailViewModel
    private let hero = MediaHeroTextView()
    private let watchlistButton: ExploreWatchlistControl
    private let libraryView: ExploreLibraryCopiesView

    var focusRows: [FocusRow] {
        [FocusRow(hero), FocusRow(watchlistButton)] + libraryView.focusRows
    }

    private var heroContent: CatalogHeroTextContent?

    init(viewModel: ExploreDetailViewModel) {
        self.viewModel = viewModel
        watchlistButton = ExploreWatchlistControl(viewModel: viewModel)
        libraryView = ExploreLibraryCopiesView(viewModel: viewModel)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        watchlistButton.isHidden ? [libraryView] : [watchlistButton]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let stack = UIStackView(arrangedSubviews: [hero, watchlistButton, libraryView])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = DetailHeaderLayout.spacing
        stack.setCustomSpacing(DetailHeaderLayout.actionsSpacing, after: hero)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -DetailHeaderLayout.bottomSpacing),
            hero.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: Self.heroWidth),
            libraryView.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        hero.onExpandCatalogSummary = { [weak self] in
            guard let self, let heroContent else { return }
            onExpandSummary?(heroContent)
        }
        libraryView.onSelectCopy = { [weak self] media in self?.onSelectCopy?(media) }
    }

    override func updateProperties() {
        super.updateProperties()
        let item = viewModel.item
        let content = CatalogHeroTextContent(
            title: item.title,
            facts: MediaFacts(tokens: [item.year.map(String.init), item.source.displayName].compactMap(\.self)),
            ratings: [],
            status: item.seerrStatus.flatMap {
                StatusBadge(seerr: $0, isDownloading: item.seerrMedia?.mediaInfo?.isDownloading ?? false)
            },
            summary: item.overview,
        )
        guard content != heroContent else { return }
        heroContent = content
        hero.show(catalog: content)
    }
}
