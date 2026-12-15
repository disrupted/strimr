import SwiftUI

struct LibraryDetailView: View {
    @Environment(MediaServices.self) private var mediaServices
    @Environment(SettingsManager.self) private var settingsManager
    let library: Library
    let onSelectMedia: (MediaDisplayItem) -> Void

    @State private var browseSession = LibraryBrowseSession()

    init(
        library: Library,
        onSelectMedia: @escaping (MediaDisplayItem) -> Void = { _ in },
    ) {
        self.library = library
        self.onSelectMedia = onSelectMedia
    }

    var body: some View {
        LibraryPage(
            library: library,
            services: mediaServices,
            settingsManager: settingsManager,
            browseSession: browseSession,
            onSelectMedia: onSelectMedia,
        )
    }
}

private struct LibraryPage: View {
    @Environment(MediaServices.self) private var mediaServices
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(MediaFocusModel.self) private var focusModel
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var coordinator: MainCoordinator

    let library: Library
    let onSelectMedia: (MediaDisplayItem) -> Void

    @State private var recommended: LibraryRecommendedViewModel
    @State private var browse: LibraryBrowseViewModel
    @State private var collections: LibraryCollectionsViewModel
    @State private var playlists: LibraryPlaylistsViewModel
    @State private var state = LibraryScreenState()
    @State private var menu = MediaCardMenuController()
    @State private var manageController = LibraryManageController()
    @State private var isFiltersPresented = false
    @State private var loadedSources: Set<LibraryDetailTab> = []

    private static let landscapeHubIdentifiers = ["inprogress", "nextup"]

    init(
        library: Library,
        services: MediaServices,
        settingsManager: SettingsManager,
        browseSession: LibraryBrowseSession,
        onSelectMedia: @escaping (MediaDisplayItem) -> Void,
    ) {
        self.library = library
        self.onSelectMedia = onSelectMedia
        _recommended = State(initialValue: LibraryRecommendedViewModel(
            library: library, services: services, settingsManager: settingsManager,
        ))
        _browse = State(initialValue: LibraryBrowseViewModel(
            library: library, services: services, settingsManager: settingsManager, browseSession: browseSession,
        ))
        _collections = State(initialValue: LibraryCollectionsViewModel(
            library: library, services: services, settingsManager: settingsManager,
        ))
        _playlists = State(initialValue: LibraryPlaylistsViewModel(library: library, services: services))
    }

    var body: some View {
        ZStack {
            Color("Background")
                .ignoresSafeArea()
            LibraryBackdrop(state: state, rowMedia: rowMedia)
            LibraryScreen(state: state, model: screenModel)
                .ignoresSafeArea()
        }
        .mediaCardMenuPresentation(menu)
        .taskPresentation(isPresented: $isFiltersPresented, style: .contextual) {
            LibraryBrowseFiltersView(
                viewModel: browse.controls,
                serverFilters: .available,
                canReset: browse.controls.canResetSelection,
                onReset: browse.controls.resetSelection,
                onDone: { isFiltersPresented = false },
            )
        }
        .libraryManagePresentation(manageController) { _ in manageActions }
        .environment(\.reloadAfterMediaCardAction) { _ in
            Task { await recommended.refreshSilently() }
        }
        .task {
            guard showsRecommended else { return }
            await recommended.load()
        }
        .task {
            await browse.load()
            loadedSources.insert(.browse)
        }
        .task(id: gridSource) {
            let source = gridSource
            switch source {
            case .collections: await collections.load()
            case .playlists: await playlists.load()
            default: return
            }
            loadedSources.insert(source)
        }
        .onChange(of: mediaServices.deletedMediaIDs) {
            browse.removeDeletedItems(ids: mediaServices.deletedMediaIDs)
        }
        .onChange(of: rowMedia.map(\.id)) { _, _ in
            updateInitialFocus()
        }
        .onAppear {
            updateInitialFocus()
            Task { await refreshIfNeeded() }
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task { await refreshIfNeeded() }
        }
    }

    private func refreshIfNeeded() async {
        if showsRecommended {
            await recommended.refreshIfNeeded()
        }
        switch gridSource {
        case .collections: await collections.refreshIfNeeded()
        case .playlists: await playlists.refreshIfNeeded()
        default: break
        }
    }

    // MARK: Sources

    private var availableTabs: [LibraryDetailTab] {
        LibraryDetailTab.available(
            for: library,
            provider: mediaServices.provider,
            displaysCollections: settingsManager.interface.displayCollections,
            displaysPlaylists: settingsManager.interface.displayPlaylists,
        )
    }

    private var showsRecommended: Bool {
        availableTabs.contains(.recommended)
    }

    private var preferencesKey: String {
        LibraryBrowsePreferences.key(scopeID: mediaServices.serverPreferencesScopeID, libraryID: library.id)
    }

    /// A Recommended saved before the rows and the grid shared a page means Browse.
    private var gridSource: LibraryDetailTab {
        let tab = LibraryDetailTab.resolved(
            saved: settingsManager.libraryBrowsePreferences(for: preferencesKey).selectedTab,
            available: availableTabs,
            library: library,
        )
        return tab == .recommended ? .browse : tab
    }

    private func select(_ tab: LibraryDetailTab) {
        var preferences = settingsManager.libraryBrowsePreferences(for: preferencesKey)
        preferences.setSelectedTab(tab, for: library)
        settingsManager.setLibraryBrowsePreferences(preferences, for: preferencesKey)
    }

    // MARK: Screen

    private var screenModel: LibraryScreenModel {
        LibraryScreenModel(
            rails: rails,
            isLoadingRails: showsRecommended && recommended.isLoading && !recommended.hasContent,
            grid: grid,
            header: header,
            menu: menu,
            onSelect: onSelectMedia,
        )
    }

    private var rails: [CardRail] {
        guard showsRecommended else { return [] }
        return recommended.hubs.filter(\.hasItems).map { hub in
            let identifier = hub.id.lowercased()
            return CardRail(
                id: hub.id,
                title: hub.title,
                systemImage: HubIcon.systemImage(for: hub),
                shape: Self.landscapeHubIdentifiers.contains { identifier.contains($0) } ? .landscape : .portrait,
                items: hub.items,
                onViewAll: hub.canShowViewAll ? { coordinator.showHubDetail(hub) } : nil,
            )
        }
    }

    private var grid: CardRailsGrid {
        let width = settingsManager.interface.posterSize.gridCardWidth
        switch gridSource {
        case .collections:
            return CardRailsGrid(
                entries: (0 ..< collections.totalItemCount)
                    .map { collections.itemsByIndex[$0].map(LibraryBrowseItem.media) },
                isLoading: collections.isLoading || !loadedSources.contains(.collections),
                targetCardWidth: width,
                onIndexAppeared: { index in
                    Task { await collections.loadPagesAround(index: index) }
                },
            )
        case .playlists:
            return CardRailsGrid(
                entries: playlists.items.map(LibraryBrowseItem.media),
                isLoading: playlists.isLoading || !loadedSources.contains(.playlists),
                targetCardWidth: width,
                onIndexAppeared: { index in
                    guard index >= playlists.items.count - 6 else { return }
                    Task { await playlists.loadMore() }
                },
            )
        default:
            return CardRailsGrid(
                entries: (0 ..< browse.totalItemCount).map { browse.itemsByIndex[$0] },
                isLoading: browse.isLoading || !loadedSources.contains(.browse),
                targetCardWidth: width,
                resetID: browse.scrollResetID,
                onSelectFolder: browse.enterFolder,
                onIndexAppeared: browse.itemAppeared,
            )
        }
    }

    // MARK: Grid header

    private var header: LibraryGridHeaderModel {
        let controls = browse.controls
        let isBrowse = gridSource == .browse
        var model = LibraryGridHeaderModel(
            canGoBack: isBrowse && browse.canNavigateBack,
            typeTitle: isBrowse ? (controls.hasDisplayTypes ? controls.typeTitle : library.title) : gridSource.title,
            typeMenu: typeMenu,
            manageMenu: manageMenu,
            onBack: browse.navigateBack,
            onFilters: { isFiltersPresented = true },
        )
        if isBrowse, controls.hasControls {
            if controls.showsFilterControl {
                model.filterCount = controls.activeFilters.count
            }
            if controls.showsSortControl {
                model.sortTitle = controls.selectedSortTitle ?? String(localized: "library.browse.sort.title")
                model.isSortAscending = controls.isSortAscending
                model.sortMenu = sortMenu
            }
        }
        if isBrowse, browse.viewModes.count > 1 {
            model.viewSymbol = browse.viewMode.systemImage
            model.viewMenu = UIMenu(children: browse.viewModes.map { mode in
                UIAction(
                    title: mode.title,
                    image: UIImage(systemName: mode.systemImage),
                    state: browse.viewMode == mode ? .on : .off,
                ) { _ in browse.setViewMode(mode) }
            })
        }
        (model.summary, model.isError) = summary
        return model
    }

    private var summary: (String?, Bool) {
        let count: Int
        let error: String?
        var parts: [String] = []
        switch gridSource {
        case .collections:
            count = collections.totalItemCount
            error = collections.errorMessage
        case .playlists:
            count = playlists.items.count
            error = playlists.errorMessage
        default:
            count = browse.totalItemCount
            error = browse.errorMessage
            parts = browse.controls.hasControls ? browse.controls.activeFilters.map(\.title) : []
        }
        if let error, count == 0 {
            return (error, true)
        }
        if count > 0 {
            parts.append(String(localized: "library.browse.count.items \(count)"))
        }
        return (parts.isEmpty ? nil : parts.joined(separator: " · "), false)
    }

    private var typeMenu: UIMenu? {
        let controls = browse.controls
        let isBrowse = gridSource == .browse
        let types: [UIAction] = if controls.hasDisplayTypes {
            controls.displayTypes.map { type in
                UIAction(
                    title: type.title,
                    state: isBrowse && controls.selectedDisplayType?.key == type.key ? .on : .off,
                ) { _ in
                    select(.browse)
                    controls.selectDisplayType(type)
                }
            }
        } else {
            [UIAction(title: library.title, state: isBrowse ? .on : .off) { _ in select(.browse) }]
        }
        let lists = availableTabs.filter { $0 == .collections || $0 == .playlists }.map { tab in
            UIAction(
                title: tab.title,
                image: UIImage(systemName: tab.systemImageName),
                state: gridSource == tab ? .on : .off,
            ) { _ in select(tab) }
        }
        guard types.count + lists.count > 1 else { return nil }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: types),
            UIMenu(options: .displayInline, children: lists),
        ])
    }

    private var sortMenu: UIMenu {
        let controls = browse.controls
        let sorts = controls.sortChoices.map { choice in
            UIAction(title: choice.title, state: controls.selectedSortID == choice.id ? .on : .off) { _ in
                controls.selectSort(id: choice.id)
            }
        }
        var children: [UIMenuElement] = [UIMenu(options: .displayInline, children: sorts)]
        if let isAscending = controls.isSortAscending {
            children.append(UIMenu(options: .displayInline, children: [
                UIAction(
                    title: String(localized: "library.browse.sort.direction.asc"),
                    image: UIImage(systemName: "arrow.up"),
                    state: isAscending ? .on : .off,
                ) { _ in controls.setSortAscending(true) },
                UIAction(
                    title: String(localized: "library.browse.sort.direction.desc"),
                    image: UIImage(systemName: "arrow.down"),
                    state: isAscending ? .off : .on,
                ) { _ in controls.setSortAscending(false) },
            ]))
        }
        return UIMenu(children: children)
    }

    private var manageActions: LibraryManageActions {
        LibraryManageActions(services: mediaServices, isReachable: true)
    }

    /// A menu of its own, unlike a card's, so the actions need no dialog to avoid a nested menu.
    private var manageMenu: UIMenu? {
        let actions = manageActions.actions(for: library)
        guard !actions.isEmpty else { return nil }
        return UIMenu(children: actions.map { action in
            var attributes: UIMenuElement.Attributes = action == .emptyTrash ? .destructive : []
            if manageController.isPerforming {
                attributes.insert(.disabled)
            }
            return UIAction(
                title: action.title,
                image: UIImage(systemName: action.systemImage),
                attributes: attributes,
            ) { _ in manageController.request(action, on: library) }
        })
    }

    // MARK: Focused card

    private var rowMedia: [MediaItem] {
        rails.flatMap { $0.items.compactMap(\.playableItem) }
    }

    private func updateInitialFocus() {
        let rowMedia = rowMedia
        guard let first = rowMedia.first else { return }
        if let focused = focusModel.focusedMedia, rowMedia.contains(where: { $0.id == focused.id }) {
            return
        }
        focusModel.focusedMedia = first
    }
}

private struct LibraryScreen: UIViewControllerRepresentable {
    let state: LibraryScreenState
    let model: LibraryScreenModel

    func makeUIViewController(context _: Context) -> LibraryController {
        LibraryController(state: state)
    }

    func updateUIViewController(_ controller: LibraryController, context: Context) {
        var model = model
        model.environment = context.environment
        controller.model = model
    }
}

/// Reads the focused card apart from `LibraryPage`, so focus moves do not rebuild the rows.
private struct LibraryBackdrop: View {
    @Environment(MediaFocusModel.self) private var focusModel
    let state: LibraryScreenState
    let rowMedia: [MediaItem]

    var body: some View {
        if let media = HomeHeroState.browsingMedia(among: rowMedia, focused: focusModel.focusedMedia) {
            MediaHeroBackgroundView(media: media)
                .opacity(state.showsGrid ? 0 : 1)
        }
    }
}
