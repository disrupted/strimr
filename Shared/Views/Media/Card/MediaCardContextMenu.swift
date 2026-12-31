import SwiftUI

/// Playback and navigation the card menus hand back to the app.
struct MediaCardActions {
    let play: (MediaItem, _ fromStart: Bool) -> Void
    let showMedia: (MediaItem) -> Void
    /// Opens the item's own page, where `showMedia` opens an episode or season on its series page.
    let showItem: (MediaItem) -> Void
}

extension EnvironmentValues {
    @Entry var mediaCardActions: MediaCardActions?
    /// Set where selecting a card plays it instead of opening its details, so the menu offers the details instead.
    @Entry var mediaCardOffersDetails = false
    /// Set on the cards of a Continue Watching row, which can take their item off the row.
    @Entry var mediaCardIsInContinueWatching = false
    /// Set on the season chips of a series page, whose series is the page itself.
    @Entry var mediaCardHidesGoToSeries = false
    /// Reloads the rows or page holding the card once a menu action changed its item, which can move it out of
    /// Continue Watching or change its badge.
    @Entry var reloadAfterMediaCardAction: ((MediaItem) -> Void)?
    /// Reloads the rows or page holding a playlist card once it was renamed or deleted from its menu.
    @Entry var reloadAfterPlaylistChange: ((ServerIdentity) -> Void)?
    /// Takes the item off Continue Watching at once. The returned closure puts it back when the server refuses.
    @Entry var hideFromContinueWatching: ((MediaItem) -> () -> Void)?
}

extension View {
    func mediaCardActions(
        registry: ServerRegistry,
        presenter: any PlaybackPresenting,
        showMedia: @escaping (MediaItem) -> Void,
        showItem: ((MediaItem) -> Void)? = nil,
    ) -> some View {
        modifier(MediaCardActionsModifier(actions: MediaCardActions(
            play: { item, fromStart in
                guard let services = registry.services(for: item.identity.server) else { return }
                Task {
                    await PlaybackLauncher(services: services, coordinator: presenter).play(
                        ratingKey: item.id,
                        type: item.type,
                        shouldResumeFromOffset: !fromStart,
                    )
                }
            },
            showMedia: showMedia,
            showItem: showItem ?? showMedia,
        )))
    }

    func mediaCardContextMenu(_ media: MediaDisplayItem) -> some View {
        modifier(MediaCardContextMenu(media: media))
    }
}

/// Keeps the first actions, as new closures would update every page on each navigation.
private struct MediaCardActionsModifier: ViewModifier {
    @State var actions: MediaCardActions

    func body(content: Content) -> some View {
        content.environment(\.mediaCardActions, actions)
    }
}

private struct MediaCardContextMenu: ViewModifier {
    @Environment(ServerRegistry.self) private var registry
    @Environment(MediaServices.self) private var scopedServices: MediaServices?
    @Environment(\.mediaCardActions) private var actions
    @Environment(\.mediaCardOffersDetails) private var offersDetails
    @Environment(\.mediaCardIsInContinueWatching) private var isInContinueWatching
    @Environment(\.mediaCardHidesGoToSeries) private var hidesGoToSeries
    @Environment(\.reloadAfterMediaCardAction) private var reload
    @Environment(\.reloadAfterPlaylistChange) private var reloadAfterPlaylistChange
    @Environment(\.hideFromContinueWatching) private var hideFromContinueWatching
    @Environment(ExploreSourceRegistry.self) private var exploreRegistry: ExploreSourceRegistry?
    #if !os(tvOS)
        @Environment(DownloadManager.self) private var downloadManager
    #endif

    let media: MediaDisplayItem

    @State private var controller = MediaCardMenuController()

    func body(content: Content) -> some View {
        if let item = media.playableItem, let services, actions != nil {
            content
                .contextMenu {
                    menu(for: item, services: services)
                }
                .modifier(MediaCardItemPresentation(controller: controller, item: item, services: services))
        } else if let target = MediaCardMenuController.managesPlaylist(media, services: services) {
            content
                .contextMenu {
                    PlaylistManagementMenuItems(
                        isDisabled: controller.isPerforming,
                        onRename: { controller.renamePlaylist(target) },
                        onDelete: { controller.confirmPlaylistDeletion(target) },
                    )
                }
                .modifier(MediaCardPlaylistPresentation(controller: controller, target: target))
        } else {
            content
        }
    }

    private var services: MediaServices? {
        registry.services(for: media, scoped: scopedServices)
    }

    private var menuEnvironment: MediaCardMenuEnvironment {
        var environment = MediaCardMenuEnvironment(
            actions: actions,
            exploreRegistry: exploreRegistry,
            offersDetails: offersDetails,
            isInContinueWatching: isInContinueWatching,
            hidesGoToSeries: hidesGoToSeries,
            reload: reload,
            reloadAfterPlaylistChange: reloadAfterPlaylistChange,
            hideFromContinueWatching: hideFromContinueWatching,
        )
        #if !os(tvOS)
            let downloadManager = downloadManager
            environment.canDownload = { item, services in
                services.capabilities.downloads && downloadManager.status(for: item.identity) == nil
            }
            environment.download = { item, services in
                if item.type == .season {
                    await downloadManager.enqueueItems(itemID: item.id, kind: .season, services: services)
                } else {
                    await downloadManager.enqueueItem(itemID: item.id, services: services)
                }
            }
        #endif
        return environment
    }

    @ViewBuilder
    private func menu(for item: MediaItem, services: MediaServices) -> some View {
        let environment = menuEnvironment
        ForEach(controller.entries(for: item, services: services, in: environment), id: \.self) { entry in
            switch entry {
            case .action(.manage):
                MediaManageMenu(
                    item: item,
                    quickActions: MediaQuickActions(services: services),
                    controller: controller.manage,
                ) {
                    MediaCardMenuController.reloadAfterServerUpdate(item, reload: reload)
                }
            case let .action(action):
                Button {
                    controller.perform(entry, on: item, services: services, in: environment)
                } label: {
                    Label(action.title, systemImage: action.systemImage)
                }
                .disabled(controller.isPerforming)
            case .watchlist:
                Button {
                    controller.perform(entry, on: item, services: services, in: environment)
                } label: {
                    Label("explore.watchlist.menu", systemImage: "bookmark")
                }
                .disabled(controller.isPerforming)
            }
        }

        #if !os(tvOS)
            CopyDeepLinkButton(media: item)
        #endif
    }
}

extension View {
    /// Presents what the card menus of a UIKit screen open, for the card whose menu was used last.
    func mediaCardMenuPresentation(_ controller: MediaCardMenuController) -> some View {
        background {
            if let item = controller.presentedItem, let services = controller.presentedServices {
                Color.clear
                    .modifier(MediaCardItemPresentation(controller: controller, item: item, services: services))
            }
            if let target = controller.presentedPlaylist {
                Color.clear.modifier(MediaCardPlaylistPresentation(controller: controller, target: target))
            }
        }
    }
}

private struct MediaCardItemPresentation: ViewModifier {
    @Bindable var controller: MediaCardMenuController
    let item: MediaItem
    let services: MediaServices
    @Environment(\.reloadAfterMediaCardAction) private var reload

    func body(content: Content) -> some View {
        content
            .addToPlaylistPresentation(media: $controller.mediaToAddToPlaylist, services: services)
            .ratingPresentation($controller.ratingEditor)
            .confirmationDialog(
                "explore.watchlist.choose",
                isPresented: Binding(
                    get: { controller.watchlistChoices != nil },
                    set: {
                        if !$0 {
                            controller.watchlistChoices = nil
                        }
                    },
                ),
                presenting: controller.watchlistChoices,
            ) { options in
                ForEach(options) { option in
                    Button(option.title) {
                        controller.toggle(option)
                    }
                }
            }
            .mediaManagePresentation(
                controller.manage,
                quickActions: MediaQuickActions(services: services),
                onEdited: { reload?(item) },
                onDeleted: { reload?(item) },
            ) {
                MediaCardMenuController.reloadAfterServerUpdate(item, reload: reload)
            }
            .modifier(MediaCardMenuFeedback(controller: controller))
    }
}

private struct MediaCardPlaylistPresentation: ViewModifier {
    @Bindable var controller: MediaCardMenuController
    let target: MediaCardMenuController.PlaylistTarget
    @Environment(\.reloadAfterPlaylistChange) private var reload

    func body(content: Content) -> some View {
        content
            .playlistNamePrompt(
                isPresented: $controller.isRenamingPlaylist,
                title: "playlist.rename.title",
                confirmTitle: "playlist.rename.action",
                initialName: target.playlist.title,
            ) { title in
                controller.rename(target, to: title, reload: reload)
            }
            .playlistDeleteConfirmation(
                isPresented: $controller.isConfirmingPlaylistDeletion,
                playlistTitle: target.playlist.title,
            ) {
                controller.delete(target, reload: reload)
            }
            .modifier(MediaCardMenuFeedback(controller: controller))
    }
}

private struct MediaCardMenuFeedback: ViewModifier {
    @Bindable var controller: MediaCardMenuController

    func body(content: Content) -> some View {
        content
            .toast($controller.failure)
        #if os(iOS)
            .sensoryFeedback(.success, trigger: controller.successCount)
        #endif
    }
}
