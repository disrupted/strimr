import UIKit

extension MediaCardMenuController {
    func menu(
        for media: MediaDisplayItem,
        services: MediaServices?,
        in environment: MediaCardMenuEnvironment,
        extras: [MediaMenuSection: [UIMenuElement]] = [:],
    ) -> UIMenu? {
        let disabled: UIMenuElement.Attributes = isPerforming ? .disabled : []
        if let item = media.playableItem, let services, environment.actions != nil {
            var sections: [MediaMenuSection: [UIMenuElement]] = [:]
            for entry in entries(for: item, services: services, in: environment) {
                sections[entry.section, default: []].append(
                    element(for: entry, on: item, services: services, in: environment),
                )
            }
            // Manage closes the menu, also after what a screen adds.
            for (section, elements) in extras {
                let own = sections[section] ?? []
                sections[section] = section == .manage ? elements + own : own + elements
            }
            let children = MediaMenuSection.menu(sections)
            return children.isEmpty ? nil : UIMenu(children: children)
        }
        if let target = Self.managesPlaylist(media, services: services) {
            let reload = environment.reloadAfterPlaylistChange
            return UIMenu(children: [
                UIAction(
                    title: String(localized: "playlist.rename.menuTitle"),
                    image: UIImage(systemName: "pencil"),
                    attributes: disabled,
                ) { [weak self] _ in
                    Self.present(PlaylistAlerts.name(
                        title: String(localized: "playlist.rename.title"),
                        confirmTitle: String(localized: "playlist.rename.action"),
                        initialName: target.playlist.title,
                    ) { title in
                        self?.present(target)
                        self?.rename(target, to: title, reload: reload)
                    })
                },
                UIAction(
                    title: String(localized: "playlist.delete.menuTitle"),
                    image: UIImage(systemName: "trash"),
                    attributes: disabled.union(.destructive),
                ) { [weak self] _ in
                    Self.present(PlaylistAlerts.deletion(playlistTitle: target.playlist.title) {
                        self?.present(target)
                        self?.delete(target, reload: reload)
                    })
                },
            ])
        }
        return nil
    }

    private func element(
        for entry: MediaCardMenuEntry,
        on item: MediaItem,
        services: MediaServices,
        in environment: MediaCardMenuEnvironment,
    ) -> UIMenuElement {
        if let submenu = submenu(for: entry, on: item, services: services, in: environment) {
            return submenu
        }
        let (title, symbol) = switch entry {
        case let .action(action): (action.title, action.systemImage)
        case .watchlist: (String(localized: "explore.watchlist.menu"), "bookmark")
        }
        return UIAction(
            title: title,
            image: UIImage(systemName: symbol),
            attributes: isPerforming ? .disabled : [],
        ) { [weak self] _ in
            self?.perform(entry, on: item, services: services, in: environment)
        }
    }

    /// Choices that used to open a dialog, as submenus: UIKit menus nest well on tvOS, unlike SwiftUI ones.
    private func submenu(
        for entry: MediaCardMenuEntry,
        on item: MediaItem,
        services: MediaServices,
        in environment: MediaCardMenuEnvironment,
    ) -> UIMenuElement? {
        switch entry {
        case .action(.addToPlaylist):
            AddToPlaylistMenu.make(for: item, services: services, present: Self.present)
        case .action(.manage):
            manage.menu(
                for: item,
                quickActions: MediaQuickActions(services: services),
                onAccepted: { [reload = environment.reload] in
                    MediaCardMenuController.reloadAfterServerUpdate(item, reload: reload)
                },
                beforePerform: { [weak self] in self?.present(item, services: services) },
            )
        case .watchlist:
            watchlistMenu(for: item, services: services, in: environment)
        case .action:
            nil
        }
    }

    private func watchlistMenu(
        for item: MediaItem,
        services: MediaServices,
        in environment: MediaCardMenuEnvironment,
    ) -> UIMenuElement? {
        guard let registry = environment.exploreRegistry else { return nil }
        let options = UIDeferredMenuElement.uncached { [weak self] completion in
            Task {
                let options = await registry.watchlistOptions(for: item, services: services)
                let known = options.filter { $0.watchlist.contains($0.target) != nil }
                guard !known.isEmpty else {
                    let message = options.isEmpty
                        ? String(localized: "explore.watchlist.noMatch")
                        : String(localized: "explore.watchlist.error.generic")
                    completion([UIAction(title: message, attributes: .disabled) { _ in }])
                    return
                }
                completion(known.map { option in
                    UIAction(
                        title: option.title,
                        image: UIImage(systemName: option.systemImage),
                        attributes: option.isUpdating ? .disabled : [],
                    ) { _ in
                        self?.present(item, services: services)
                        self?.toggle(option)
                    }
                })
            }
        }
        if registry.watchlistSources.count == 1 {
            return options
        }
        return UIMenu(
            title: String(localized: "explore.watchlist.menu"),
            image: UIImage(systemName: "bookmark"),
            children: [options],
        )
    }

    private static func present(_ alert: UIViewController) {
        UIApplication.shared.frontController?.present(alert, animated: true)
    }
}
