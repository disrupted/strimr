import SwiftUI
import UIKit

/// The Explore tab on tvOS: a hero describing the focused card above the actions and the rails of the active source.
@MainActor
struct ExploreView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(ExploreSourceRegistry.self) private var registry
    @State private var viewModel: ExploreViewModel
    @State private var focusModel = ExploreFocusModel()
    let onSelectItem: (ExploreItem) -> Void
    let onSelectRail: (ExploreRail) -> Void
    let onShowRequests: () -> Void
    let onShowSearch: () -> Void

    init(
        viewModel: ExploreViewModel,
        onSelectItem: @escaping (ExploreItem) -> Void,
        onSelectRail: @escaping (ExploreRail) -> Void,
        onShowRequests: @escaping () -> Void,
        onShowSearch: @escaping () -> Void,
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectItem = onSelectItem
        self.onSelectRail = onSelectRail
        self.onShowRequests = onShowRequests
        self.onShowSearch = onShowSearch
    }

    var body: some View {
        ZStack {
            Color("Background").ignoresSafeArea()

            GeometryReader { proxy in
                ZStack(alignment: .bottom) {
                    ExploreHero(
                        fallback: viewModel.rails.first?.items.first,
                        maxWidth: proxy.size.width * 0.60,
                        maxHeight: rowsTop(in: proxy) - LayoutMetrics.heroRowsGap,
                    )

                    // The rails keep the lower part of the screen, so they never jump when the hero arrives.
                    rails
                        .frame(height: proxy.size.height - rowsTop(in: proxy))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .environment(focusModel)
        .task(id: registry.activeSourceToken) {
            focusModel.focusedItem = nil
            await viewModel.loadIfNeeded()
            updateInitialFocus()
        }
        .onAppear {
            Task { await viewModel.loadIfNeeded() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await viewModel.loadIfNeeded() }
        }
        .onChange(of: viewModel.rails.first?.items.first?.id) { _, _ in
            updateInitialFocus()
        }
    }

    private func rowsTop(in proxy: GeometryProxy) -> CGFloat {
        LayoutMetrics.heroRowsTop(
            screenHeight: proxy.size.height,
            posterScale: settingsManager.interface.posterSize.scale,
            heroSize: settingsManager.interface.heroSize,
        )
    }

    private func updateInitialFocus() {
        guard focusModel.focusedItem == nil else { return }
        focusModel.focusedItem = viewModel.rails.first?.items.first
    }

    private var rails: some View {
        CardRails(
            rails: cardRails,
            isLoading: viewModel.isLoading && !viewModel.hasContent,
            snapsToRows: true,
            insets: NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: LayoutMetrics.pageMargin),
            header: CardRailsHeader(make: { ExploreActionsController() }) { controller, _ in
                (controller as? ExploreActionsController)?.actions = actions
            },
            onSelect: { _ in },
        )
    }

    private var cardRails: [CardRail] {
        let focusModel = focusModel
        var rails = viewModel.rails.map { rail in
            CardRail(
                id: rail.id,
                title: rail.title,
                items: [],
                onViewAll: rail.hasMore ? { onSelectRail(rail) } : nil,
                exploreItems: rail.items,
                onSelectExplore: onSelectItem,
                onFocusExplore: { focusModel.focusedItem = $0 },
            )
        }
        if let message {
            rails.append(CardRail(id: "message", title: "", items: [], message: message))
        }
        return rails
    }

    private var message: CardRailMessage? {
        if let errorMessage = viewModel.errorMessage {
            CardRailMessage(text: errorMessage, isError: true)
        } else if !viewModel.hasContent, !viewModel.isLoading {
            CardRailMessage(text: String(localized: "explore.empty \(registry.activeSource?.displayName ?? "")"))
        } else {
            nil
        }
    }

    private var actions: ExploreActions {
        let count = viewModel.requestsBadgeCount
        return ExploreActions(
            requestsTitle: registry.activeSource?.id != .seerr ? nil : count > 0
                ? String(localized: "seerr.manageRequests.short \(count)")
                : String(localized: "seerr.requests.title"),
            sources: registry.sources.count > 1 ? registry.sources.map(\.id) : [],
            activeSource: registry.activeSource?.id,
            onSearch: onShowSearch,
            onRequests: onShowRequests,
            onSelectSource: { registry.select($0) },
        )
    }
}

/// Reads the focused card apart from `ExploreView`, so a focus move never rebuilds the rails.
private struct ExploreHero: View {
    @Environment(ExploreFocusModel.self) private var focusModel
    let fallback: ExploreItem?
    let maxWidth: CGFloat
    let maxHeight: CGFloat

    var body: some View {
        if let item = focusModel.focusedItem ?? fallback {
            ZStack(alignment: .topLeading) {
                ExploreHeroBackgroundView(item: item)
                Group {
                    if let media = item.seerrMedia {
                        SeerrHeroContentView(media: media, fitsSummaryToHeight: true)
                    } else {
                        ExploreHeroContentView(item: item)
                    }
                }
                .frame(maxWidth: maxWidth, maxHeight: maxHeight, alignment: .topLeading)
            }
        }
    }
}

struct ExploreActions {
    var requestsTitle: String?
    var sources: [ExploreSourceID]
    var activeSource: ExploreSourceID?
    var onSearch: () -> Void
    var onRequests: () -> Void
    var onSelectSource: (ExploreSourceID) -> Void
}

/// Search, the Seerr requests and the source picker, leading the rails so moving up from any rail reaches them.
final class ExploreActionsController: UIViewController {
    var actions: ExploreActions? {
        didSet { update() }
    }

    private let stack = UIStackView()
    private lazy var searchButton = UIButton(
        configuration: Self.configuration(title: String(localized: "tabs.search"), symbol: "magnifyingglass"),
        primaryAction: UIAction { [weak self] _ in self?.actions?.onSearch() },
    )
    private lazy var requestsButton = UIButton(
        configuration: Self.configuration(title: nil, symbol: "tray.full.fill"),
        primaryAction: UIAction { [weak self] _ in self?.actions?.onRequests() },
    )
    private let sourceButton = HeroButtonStyle.picker(symbol: nil, size: .large)

    private static func configuration(title: String?, symbol: String) -> UIButton.Configuration {
        var configuration = HeroButtonStyle.muted(symbol: symbol)
        configuration.title = title
        return configuration
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [searchButton]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        stack.axis = .horizontal
        stack.spacing = 24
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        for button in [searchButton, requestsButton, sourceButton] {
            button.heightAnchor.constraint(equalToConstant: HeroButtonStyle.height).isActive = true
            stack.addArrangedSubview(button)
        }
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
        ])
        update()
    }

    private func update() {
        guard isViewLoaded, let actions else { return }
        requestsButton.isHidden = actions.requestsTitle == nil
        requestsButton.configuration?.title = actions.requestsTitle
        sourceButton.isHidden = actions.sources.isEmpty
        sourceButton.configuration?.title = actions.activeSource?.displayName
        sourceButton.configuration?.image = actions.activeSource.map { UIImage(systemName: $0.systemImage) } ?? nil
        sourceButton.accessibilityLabel = String(localized: "explore.source.pick")
        sourceButton.accessibilityValue = actions.activeSource?.displayName
        sourceButton.menu = UIMenu(options: .singleSelection, children: actions.sources.map { id in
            UIAction(
                title: id.displayName,
                image: UIImage(systemName: id.systemImage),
                state: id == actions.activeSource ? .on : .off,
            ) {
                [weak self] _ in
                self?.actions?.onSelectSource(id)
            }
        })
    }
}

struct ExploreHeroBackgroundView: View {
    let item: ExploreItem

    var body: some View {
        HeroBackdropView(key: item.id, load: loadBackdrop)
    }

    private func loadBackdrop() async -> HeroBackdrop {
        guard let url = item.backdropURL ?? item.posterURL else { return HeroBackdrop() }
        let resource = ArtworkResource.url(url)
        await ArtworkResourceView.preload(resource)
        guard let colors = try? await ImageCornerColorSampler.colors(from: resource), colors.count == 4 else {
            return HeroBackdrop(resource: resource)
        }
        return HeroBackdrop(resource: resource, colors: colors)
    }
}

/// Same layout as the library hero: a title in the room of a logo, then facts and summary.
struct ExploreHeroContentView: View {
    let item: ExploreItem
    private let summaryLineLimit = 3

    var body: some View {
        HeroContentTransitionView(item: item) { item in
            VStack(alignment: .leading, spacing: 12) {
                // Fixed height so a two-line title never moves what follows during hero transitions.
                Text(item.title)
                    .font(.heroTitle)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: LayoutMetrics.heroLogoMaxSize.height,
                        maxHeight: LayoutMetrics.heroLogoMaxSize.height,
                        alignment: .bottomLeading,
                    )
                    .accessibilityAddTraits(.isHeader)

                HStack(spacing: 24) {
                    MediaFactsLine(facts: MediaFacts(tokens: item.year.map { [String($0)] } ?? []))
                    if let status = item.seerrStatus {
                        SeerrAvailabilityBadgeView(status: status, showsLabel: true, isDownloading: false)
                    }
                }

                if let overview = item.overview, !overview.isEmpty {
                    // Drops lines when tall posters raise the rails into the hero's room.
                    HeightFittingLines(lineLimit: summaryLineLimit) { lineLimit in
                        Text(overview)
                            .font(.bodyText)
                            .foregroundStyle(.textSecondary)
                            .lineLimit(lineLimit)
                            .frame(
                                minHeight: UIFont.systemFont(ofSize: 26).lineHeight * CGFloat(lineLimit),
                                alignment: .top,
                            )
                    }
                }
            }
        }
    }
}
