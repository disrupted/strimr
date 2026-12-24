import SwiftUI

@MainActor
struct HomeView: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(SeerrStore.self) private var seerrStore
    @Environment(ServerRegistry.self) private var registry
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @Environment(\.mediaCardActions) private var mediaCardActions
    @Environment(MediaFocusModel.self) private var focusModel
    @EnvironmentObject private var coordinator: MainCoordinator

    @State var viewModel: HomeViewModel
    let onSelectMedia: (MediaDisplayItem) -> Void

    @State private var hero = HomeHeroState()
    @State private var menu = MediaCardMenuController()
    @State private var copyChoice: CopyChoice?
    @State private var isOnScreen = false

    init(
        viewModel: HomeViewModel,
        onSelectMedia: @escaping (MediaDisplayItem) -> Void = { _ in },
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectMedia = onSelectMedia
    }

    var body: some View {
        ZStack {
            Color("Background")
                .ignoresSafeArea()

            // One screen with or without the showcase, so the rows keep their focus when the hero comes or goes.
            if !viewModel.heroSlides.isEmpty || !rowMedia.isEmpty {
                HomeBackdrop(hero: hero, rowMedia: rowMedia)
                HomeScreen(hero: hero, model: screenModel)
                    .ignoresSafeArea()
            } else {
                emptyState
            }
        }
        .mediaCardMenuPresentation(menu)
        .uiKitPresentation(item: $copyChoice) { [mediaCardActions] choice, environment in
            MediaSourcePanel.make(
                title: String(localized: "media.copySelection.title"),
                sources: choice.sources,
                registry: environment[ServerRegistry.self],
                libraryStore: environment[LibraryStore.self],
            ) { source in
                if let item = source.media.playableItem {
                    mediaCardActions?.play(item, false)
                }
            }
        }
        .environment(\.hideFromContinueWatching) { viewModel.hideFromContinueWatching($0) }
        .environment(\.reloadAfterPlaylistChange) { server in
            Task { await viewModel.refresh(server: server) }
        }
        .task {
            await viewModel.load()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await viewModel.refreshPeriodically()
        }
        .task(id: seerrStore.isLoggedIn) {
            viewModel.seerrBaseURL = seerrStore.isLoggedIn ? seerrStore.baseURLString.flatMap(URL.init(string:)) : nil
        }
        .onChange(of: settingsManager.interface.homeHero) {
            viewModel.heroSettingsChanged()
        }
        .onChange(of: settingsManager.interface.homeHeroIncludesTrending) {
            viewModel.heroSettingsChanged()
        }
        .onChange(of: rowMedia.map(\.id)) { _, _ in
            updateInitialFocus()
        }
        .onChange(of: viewModel.heroSlides, initial: true) { _, slides in
            hero.setSlides(slides)
        }
        .onAppear {
            isOnScreen = true
            updateInitialFocus()
            Task { await viewModel.refreshIfNeeded() }
        }
        .onDisappear {
            isOnScreen = false
        }
        .onChange(of: viewModel.contentRevisions) {
            viewModel.refreshAfterContentChanges()
        }
        .onChange(of: viewModel.serverEventRevisions) {
            viewModel.refreshAfterServerEvents()
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task { await viewModel.refreshIfNeeded() }
        }
    }

    private var screenModel: HomeScreenModel {
        HomeScreenModel(
            rails: viewModel.rows.map(rail),
            isLoading: viewModel.isLoading && !viewModel.hasContent,
            message: message,
            autoAdvances: isVisible && scenePhase == .active && !reduceMotion && !isVoiceOverEnabled,
            menu: menu,
            onPlay: { mediaCardActions?.play($0, false) },
            onShowDetails: { onSelectMedia(.playable($0)) },
            onSelect: onSelectMedia,
        )
    }

    /// False under another tab, a pushed page or the player; `onDisappear` is only called for a pushed page.
    private var isVisible: Bool {
        isOnScreen && coordinator.tab == .home && !coordinator.isPresentingPlayer
    }

    private var message: CardRailMessage? {
        if let errorMessage = viewModel.errorMessage {
            CardRailMessage(text: errorMessage, isError: true)
        } else if !viewModel.hasContent, !viewModel.isLoading {
            CardRailMessage(text: String(localized: "common.empty.nothingToShow"))
        } else {
            nil
        }
    }

    // MARK: - Rows

    private var playsContinueWatching: Bool {
        settingsManager.interface.continueWatchingAction == .play
    }

    private func rail(for row: HomeRow) -> CardRail {
        let playsOnSelect = row.kind == .continueWatching && playsContinueWatching
        return CardRail(
            id: row.id,
            title: row.title,
            subtitle: row.serverName,
            systemImage: HubIcon.systemImage(for: row),
            shape: row.style == .landscape ? .landscape : .portrait,
            items: row.items,
            offersDetails: playsOnSelect,
            isInContinueWatching: row.kind == .continueWatching,
            onViewAll: row.hub.canShowViewAll ? { coordinator.showHubDetail(row.hub) } : nil,
            onSelect: playsOnSelect ? { play($0, in: row) } : nil,
        )
    }

    private func play(_ media: MediaDisplayItem, in row: HomeRow) {
        guard let item = media.playableItem, let mediaCardActions else {
            onSelectMedia(media)
            return
        }
        if let copies = row.copies[item.identity], copies.count > 1 {
            copyChoice = CopyChoice(sources: sources(for: copies))
        } else {
            mediaCardActions.play(item, false)
        }
    }

    private func sources(for copies: [MediaItem]) -> [SearchResultSource] {
        MediaCopy.sorted(copies.map { item in
            MediaCopy(
                media: item,
                serverName: registry.serverName(for: item.identity.server) ?? item.identity.server.id,
                isReachable: true,
            )
        })
        .map { SearchResultSource(server: $0.server, serverName: $0.serverName, media: .playable($0.media)) }
    }

    // MARK: - Empty state

    @ViewBuilder
    private var emptyState: some View {
        if viewModel.isLoading {
            GeometryReader { proxy in
                RailsSkeleton(showsLabels: settingsManager.interface.showsCardLabels)
                    .padding(.trailing, LayoutMetrics.pageMargin)
                    .frame(height: proxy.size.height * 0.60, alignment: .top)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        } else if let errorMessage = viewModel.errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        } else {
            Text("common.empty.nothingToShow")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Focused card

    private var rowMedia: [MediaItem] {
        viewModel.rows.flatMap { $0.items.compactMap(\.playableItem) }
    }

    private func updateInitialFocus() {
        let rowMedia = rowMedia
        guard let first = rowMedia.first else {
            focusModel.focusedMedia = nil
            return
        }
        if let focused = focusModel.focusedMedia, rowMedia.contains(where: { $0.id == focused.id }) {
            return
        }
        focusModel.focusedMedia = first
    }
}

private struct CopyChoice: Identifiable {
    let id = UUID()
    let sources: [SearchResultSource]
}

private struct HomeScreen: UIViewControllerRepresentable {
    let hero: HomeHeroState
    let model: HomeScreenModel

    func makeUIViewController(context _: Context) -> HomeController {
        HomeController(hero: hero)
    }

    func updateUIViewController(_ controller: HomeController, context: Context) {
        var model = model
        model.environment = context.environment
        controller.model = model
    }
}

/// Reads the hero state and the focused card apart from `HomeView`, so neither rebuilds the rows.
private struct HomeBackdrop: View {
    @Environment(MediaFocusModel.self) private var focusModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let hero: HomeHeroState
    let rowMedia: [MediaItem]
    @State private var isZoomedIn = false

    var body: some View {
        let showcased = hero.showcasedSlide
        ZStack {
            if let media = showcased?.media
                ?? HomeHeroState.browsingMedia(among: rowMedia, focused: focusModel.focusedMedia)
                ?? hero.currentSlide?.media
            {
                // Drifts slowly in then out from one page to the next, so a new page never snaps the zoom back.
                MediaHeroBackgroundView(media: media, isBehindRows: showcased == nil)
                    .scaleEffect(showcased != nil && isZoomedIn && !reduceMotion ? 1.04 : 1, anchor: .topTrailing)
            }
        }
        .onChange(of: hero.currentSlide?.id, initial: true) {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 8)) {
                isZoomedIn.toggle()
            }
        }
    }
}
