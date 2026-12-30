import SwiftUI

struct MainTabView: View {
    @Environment(SessionManager.self) var sessionManager
    @Environment(ServerRegistry.self) var registry
    @Environment(SettingsManager.self) var settingsManager
    @Environment(LibraryStore.self) var libraryStore
    @Environment(SeerrStore.self) var seerrStore
    @Environment(ExploreSourceRegistry.self) var exploreRegistry
    @Environment(SharePlayCoordinator.self) var sharePlayCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @StateObject var coordinator: MainCoordinator
    @State private var homeViewModel: HomeViewModel
    @State private var libraryViewModel: LibraryViewModel
    @State private var settingsNavigationCache = SettingsNavigationCache()

    init(homeViewModel: HomeViewModel, libraryViewModel: LibraryViewModel, settingsManager: SettingsManager) {
        _coordinator = StateObject(wrappedValue: MainCoordinator(settingsManager: settingsManager))
        _homeViewModel = State(initialValue: homeViewModel)
        _libraryViewModel = State(initialValue: libraryViewModel)
    }

    private var isExploreAvailable: Bool {
        settingsManager.interface.displayExploreTab && exploreRegistry.hasConnectedSources
            && !sessionManager.isChildProfileActive
    }

    private var isLiveTVAvailable: Bool {
        !registry.liveTVServices.isEmpty && settingsManager.interface.displayLiveTVTab
    }

    var body: some View {
        TabView(selection: $coordinator.tab) {
            Tab("tabs.home", systemImage: "house.fill", value: MainCoordinator.Tab.home) {
                NavigationStack(path: coordinator.pathBinding(for: .home)) {
                    HomeView(
                        viewModel: homeViewModel,
                        onSelectMedia: coordinator.showMediaDetail,
                    )
                    .clearsSidebarLabel(settingsManager.interface.tabBarPlacement)
                    .navigationDestination(for: MainCoordinator.Route.self) { route in
                        destination(for: route)
                    }
                }
            }

            if isExploreAvailable {
                Tab("tabs.explore", systemImage: "safari", value: MainCoordinator.Tab.explore) {
                    NavigationStack(path: coordinator.pathBinding(for: .explore)) {
                        ExploreView(
                            viewModel: ExploreViewModel(registry: exploreRegistry, seerrStore: seerrStore),
                            onSelectItem: coordinator.showExploreItem,
                            onSelectRail: coordinator.showExploreRail,
                            onShowRequests: coordinator.showSeerrRequests,
                            onShowSearch: { coordinator.explorePath.append(ExploreSearchRoute()) },
                        )
                        .clearsSidebarLabel(settingsManager.interface.tabBarPlacement)
                        .navigationDestination(for: ExploreSearchRoute.self) { _ in
                            ExploreSearchView(
                                viewModel: ExploreSearchViewModel(registry: exploreRegistry),
                                onSelectItem: coordinator.showExploreItem,
                            )
                        }
                        .navigationDestination(for: ExploreItem.self) { item in
                            ExploreDetailView(
                                viewModel: ExploreDetailViewModel(
                                    item: item,
                                    registry: exploreRegistry,
                                    seerrStore: seerrStore,
                                ),
                                onSelectItem: coordinator.showExploreItem,
                                onSelectSeerrMedia: coordinator.showSeerrMediaDetail,
                                onSelectCopy: coordinator.showMediaDetail,
                            )
                        }
                        .navigationDestination(for: ExploreRail.self) { rail in
                            ExploreRailView(
                                viewModel: ExploreRailViewModel(
                                    rail: rail,
                                    source: exploreRegistry.source(rail.source),
                                ),
                                onSelect: coordinator.showExploreItem,
                            )
                        }
                        .navigationDestination(for: SeerrRequestsRoute.self) { _ in
                            SeerrRequestsView(
                                viewModel: SeerrRequestsViewModel(store: seerrStore),
                                onSelectMedia: coordinator.showSeerrMediaDetail,
                            )
                        }
                        .navigationDestination(for: SeerrMedia.self) { media in
                            SeerrMediaDetailView(
                                viewModel: SeerrMediaDetailViewModel(
                                    media: media,
                                    store: seerrStore,
                                ),
                                explore: ExploreDetailViewModel.item(for: media).map {
                                    ExploreDetailViewModel(item: $0, registry: exploreRegistry, seerrStore: seerrStore)
                                },
                            )
                        }
                        .navigationDestination(for: MainCoordinator.Route.self) { route in
                            destination(for: route)
                        }
                    }
                }
            }

            Tab("tabs.search", systemImage: "magnifyingglass", value: MainCoordinator.Tab.search, role: .search) {
                NavigationStack(path: coordinator.pathBinding(for: .search)) {
                    SearchView(
                        viewModel: SearchViewModel(sessionManager: sessionManager, settingsManager: settingsManager),
                        onSelectMedia: { coordinator.showMediaDetail($0.media) },
                    )
                    .navigationDestination(for: MainCoordinator.Route.self) { route in
                        destination(for: route)
                    }
                }
            }

            Tab("tabs.libraries", systemImage: "rectangle.stack.fill", value: MainCoordinator.Tab.library) {
                NavigationStack(path: coordinator.pathBinding(for: .library)) {
                    LibraryView(viewModel: libraryViewModel) { library in
                        coordinator.libraryPath.append(library)
                    }
                    .navigationDestination(for: Library.self) { library in
                        ServerScopedView(server: library.server) { _ in
                            LibraryDetailView(
                                library: library,
                                onSelectMedia: coordinator.showMediaDetail,
                            )
                        }
                    }
                    .navigationDestination(for: MainCoordinator.Route.self) { route in
                        destination(for: route)
                    }
                }
            }

            if isLiveTVAvailable {
                Tab("livetv.title", systemImage: "tv", value: MainCoordinator.Tab.liveTV) {
                    NavigationStack(path: coordinator.pathBinding(for: .liveTV)) {
                        LiveTVServersView(
                            onPlayLive: { coordinator.showLivePlayer(context: $0, services: $1) },
                            onPlayRecording: { media, services in
                                Task { await PlaybackLauncher(services: services, coordinator: coordinator).play(
                                    ratingKey: media.id,
                                    type: media.type,
                                ) }
                            },
                            onOpenLibrary: { identity in
                                guard let library = libraryStore.library(identity) else { return }
                                coordinator.tab = .library
                                coordinator.libraryPath = NavigationPath([library])
                            },
                        )
                    }
                }
            }

            if settingsManager.interface.displayFavoritesTab {
                Tab("tabs.favorites", systemImage: "heart.fill", value: MainCoordinator.Tab.favorites) {
                    NavigationStack(path: coordinator.pathBinding(for: .favorites)) {
                        FavoritesView(
                            sessionManager: sessionManager,
                            onSelectMedia: coordinator.showMediaDetail,
                        )
                        .navigationDestination(for: MainCoordinator.Route.self) { route in
                            destination(for: route)
                        }
                    }
                }
            }

            ForEach(libraryStore.navigationLibraries, id: \.identity) { library in
                Tab(
                    library.title,
                    systemImage: library.iconName,
                    value: MainCoordinator.Tab.libraryDetail(library.identity),
                ) {
                    NavigationStack(path: coordinator.pathBinding(for: .libraryDetail(library.identity))) {
                        ServerScopedView(server: library.server) { _ in
                            LibraryDetailView(
                                library: library,
                                onSelectMedia: coordinator.showMediaDetail,
                            )
                        }
                        .clearsSidebarLabel(settingsManager.interface.tabBarPlacement)
                        .navigationDestination(for: MainCoordinator.Route.self) { route in
                            destination(for: route)
                        }
                    }
                }
            }

            Tab("settings.title", systemImage: "gearshape", value: MainCoordinator.Tab.more) {
                NavigationStack(path: coordinator.pathBinding(for: .more)) {
                    SettingsScreen(cache: settingsNavigationCache)
                        .navigationDestination(for: MainCoordinator.Route.self) { route in
                            destination(for: route)
                        }
                }
            }
        }
        .modifier(TabBarPlacementStyle(placement: settingsManager.interface.tabBarPlacement))
        .background(
            TabBarBackPressHandler(
                canGoBack: {
                    !coordinator.isPresentingPlayer && !coordinator.pathBinding(for: coordinator.tab).wrappedValue
                        .isEmpty
                },
                goBack: { coordinator.pathBinding(for: coordinator.tab).wrappedValue.removeLast() },
            ),
        )
        .environmentObject(coordinator)
        .mediaCardActions(
            registry: registry,
            presenter: coordinator,
            showMedia: coordinator.showMediaDetail,
            showItem: { coordinator.showMediaDetail($0, resolutionMode: .selectedMedia) },
        )
        .task {
            sharePlayCoordinator.configurePlaybackPresenter(coordinator)
            try? await libraryStore.loadLibraries()
        }
        .task(id: registry.readyServers) {
            await homeViewModel.syncServers()
            await libraryViewModel.syncServers()
            await refreshLiveTVAvailability()
            #if DEBUG
                await DemoRoute.apply(coordinator: coordinator, registry: registry)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await refreshLiveTVAvailability() }
        }
        .task(id: exploreRegistry.configurationKey) {
            await exploreRegistry.sync()
        }
        .onChange(of: isExploreAvailable, initial: true) { _, isAvailable in
            if isAvailable {
                coordinator.openPendingStartupTab(.explore)
            }
        }
        .onChange(of: isLiveTVAvailable, initial: true) { _, isAvailable in
            if isAvailable {
                coordinator.openPendingStartupTab(.liveTV)
            }
        }
        .onChange(of: settingsManager.interface.displayLiveTVTab) { _, isDisplayed in
            if !isDisplayed {
                coordinator.resetLiveTVNavigation()
            }
        }
        .handlesExternalPlaybackCallbacks { server in
            Task { await homeViewModel.refresh(server: server) }
        }
        .onChange(of: coordinator.isPresentingPlayer, initial: true) { _, isPresenting in
            homeViewModel.isPlaybackActive = isPresenting
            sessionManager.isPlaybackActive = isPresenting
        }
        .handlesDeepLinks(navigator: coordinator)
        .publishesAppEntryPoints(homeViewModel: homeViewModel)
        .uiKitPresentation(item: playerPresentation) { presentation, environment in
            player(for: presentation, environment: environment)
        }
    }

    private var playerPresentation: Binding<PlayerPresentation?> {
        Binding {
            guard coordinator.isPresentingPlayer, let services = coordinator.selectedMediaServices else { return nil }
            if let queue = coordinator.selectedMediaQueue {
                return PlayerPresentation(content: .queue(queue), services: services)
            }
            if let context = coordinator.selectedLiveTVContext {
                return PlayerPresentation(content: .live(context), services: services)
            }
            return nil
        } set: { presentation in
            guard presentation == nil, let current = playerPresentation.wrappedValue else { return }
            closePlayer(current)
        }
    }

    private func player(for presentation: PlayerPresentation, environment: EnvironmentValues) -> PlayerViewController {
        let viewModel = switch presentation.content {
        case let .queue(queue):
            PlayerViewModel(
                queue: queue,
                services: presentation.services,
                shouldResumeFromOffset: coordinator.shouldResumeFromOffset,
                launchNotice: coordinator.playerNotice,
            )
        case let .live(context):
            PlayerViewModel(live: context, services: presentation.services)
        }
        let session = PlayerSession(
            viewModel: viewModel,
            settingsManager: settingsManager,
            sharePlayCoordinator: sharePlayCoordinator,
            sessionManager: sessionManager,
            onClose: { closePlayer(presentation) },
        )
        return PlayerViewController(
            chrome: PlayerChrome(session: session, settingsManager: settingsManager),
            services: presentation.services,
            environment: environment,
        )
    }

    /// Only the server of the item that was played is reloaded, to update Reprendre and Next Up.
    private func closePlayer(_ presentation: PlayerPresentation) {
        guard coordinator.isPresentingPlayer else { return }
        coordinator.resetPlayer()
        if case .queue = presentation.content {
            Task {
                await presentation.services.waitForPlaybackStop()
                await homeViewModel.refresh(server: presentation.services.identity)
            }
        }
    }

    private func refreshLiveTVAvailability() async {
        await registry.refreshLiveTVAvailability()
        if registry.liveTVServices.isEmpty {
            coordinator.resetLiveTVNavigation()
        }
    }

    /// Every destination is shown with the services of its own server.
    private func destination(for route: MainCoordinator.Route) -> some View {
        ServerScopedView(server: route.server) { services in
            routeContent(route, services: services)
        }
    }

    @ViewBuilder
    private func routeContent(_ route: MainCoordinator.Route, services: MediaServices) -> some View {
        let playbackLauncher = PlaybackLauncher(services: services, coordinator: coordinator)
        let routeServices = services
        switch route {
        case let .mediaDetail(media, resolutionMode):
            MediaDetailView(
                viewModel: MediaDetailViewModel(
                    media: media,
                    services: routeServices,
                    resolutionMode: resolutionMode,
                    copyFinder: MediaCopyFinder(sessionManager: sessionManager),
                    watchlists: exploreRegistry,
                    onSelectCopy: { coordinator.showMediaDetail($0, resolutionMode: resolutionMode) },
                    preparedDetails: DetailPreparer.shared.ready(mediaID: media.id, services: routeServices),
                    takePreparedDetails: { await DetailPreparer.shared.take(mediaID: media.id, services: routeServices)
                    },
                ),
                onPlay: { ratingKey, type in
                    Task {
                        await playbackLauncher.play(ratingKey: ratingKey, type: type)
                    }
                },
                onPlayFromStart: { ratingKey, type in
                    Task {
                        await playbackLauncher.play(
                            ratingKey: ratingKey,
                            type: type,
                            shouldResumeFromOffset: false,
                        )
                    }
                },
                onShuffle: { ratingKey, type in
                    Task {
                        await playbackLauncher.play(
                            ratingKey: ratingKey,
                            type: type,
                            shuffle: true,
                        )
                    }
                },
                onSelectMedia: coordinator.showMediaDetail,
                onShowItem: { coordinator.showMediaDetail($0, resolutionMode: .selectedMedia) },
                onSelectPerson: { coordinator.showPersonDetail($0, server: services.identity) },
            )
        case let .collectionDetail(collection):
            CollectionDetailView(
                viewModel: CollectionDetailViewModel(
                    collection: collection,
                    services: routeServices,
                ),
                onSelectMedia: coordinator.showMediaDetail,
                onPlay: { ratingKey in
                    Task {
                        await playbackLauncher.play(ratingKey: ratingKey, type: .collection)
                    }
                },
                onShuffle: { ratingKey in
                    Task {
                        await playbackLauncher.play(
                            ratingKey: ratingKey,
                            type: .collection,
                            shuffle: true,
                        )
                    }
                },
            )
        case let .playlistDetail(playlist):
            PlaylistDetailView(
                viewModel: PlaylistDetailViewModel(
                    playlist: playlist,
                    services: routeServices,
                ),
                onSelectMedia: coordinator.showMediaDetail,
                onPlay: { ratingKey in
                    Task {
                        await playbackLauncher.play(ratingKey: ratingKey, type: .playlist)
                    }
                },
                onShuffle: { ratingKey in
                    Task {
                        await playbackLauncher.play(
                            ratingKey: ratingKey,
                            type: .playlist,
                            shuffle: true,
                        )
                    }
                },
                onPlayEntry: { entry in
                    Task {
                        await playbackLauncher.playPlaylist(id: playlist.id, startingWith: entry)
                    }
                },
            )
        case let .hubDetail(hub):
            HubDetailView(
                viewModel: HubDetailViewModel(hub: hub, services: routeServices),
                onSelectMedia: coordinator.showMediaDetail,
            )
        case let .personDetail(person, _):
            PersonDetailView(
                viewModel: PersonDetailViewModel(person: person, services: routeServices),
                onSelectMedia: coordinator.showMediaDetail,
            )
        }
    }
}

/// Tab view styles have distinct types, so switching between them needs two branches.
private struct TabBarPlacementStyle: ViewModifier {
    let placement: TabBarPlacement

    func body(content: Content) -> some View {
        switch placement {
        case .top:
            content.tabViewStyle(.automatic)
        case .sidebar:
            if #available(tvOS 27.0, *) {
                content.tabViewStyle(.sidebarAdaptable)
                    .tabViewSidebarHeader { SidebarProfileHeader() }
            } else {
                content.tabViewStyle(.sidebarAdaptable)
            }
        }
    }
}

/// The active profile at the top of the sidebar, as the Apple TV app shows it. Selecting it switches profiles.
private struct SidebarProfileHeader: View {
    /// Measured on the system sidebar rows, so the avatar sits in their icon column and the name on their labels.
    private enum Metrics {
        static let avatarSize: CGFloat = 36
        static let leadingInset: CGFloat = 16
        static let spacing: CGFloat = 14
        static let verticalInset: CGFloat = 15
    }

    @Environment(SessionManager.self) private var sessionManager

    var body: some View {
        if let profile = sessionManager.activeProfile {
            let choice = ProfileChoice(profile: profile, isActive: false)
            Button {
                sessionManager.requestProfileSelection()
            } label: {
                HStack(spacing: Metrics.spacing) {
                    ProfileAvatarView(choice: choice, size: Metrics.avatarSize, showsBadges: false)
                    Text(choice.name)
                        .lineLimit(1)
                }
                .padding(.leading, Metrics.leadingInset)
                .padding(.vertical, Metrics.verticalInset)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityHint(Text("common.actions.switchProfile"))
        }
    }
}

private struct PlayerPresentation: Identifiable {
    enum Content {
        case queue(PlaybackQueue)
        case live(LiveTVLaunchContext)
    }

    enum Kind {
        case queue
        case live
    }

    let content: Content
    let services: MediaServices

    var id: Kind {
        switch content {
        case .queue: .queue
        case .live: .live
        }
    }
}
