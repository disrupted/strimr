import UIKit

extension MediaCardMenuController {
    func menu(
        for media: MediaDisplayItem,
        services: MediaServices?,
        in environment: MediaCardMenuEnvironment,
    ) -> UIMenu? {
        let disabled: UIMenuElement.Attributes = isPerforming ? .disabled : []
        if let item = media.playableItem, let services, environment.actions != nil {
            let children = entries(for: item, services: services, in: environment).map { entry -> UIMenuElement in
                if case .action(.addToPlaylist) = entry {
                    return AddToPlaylistMenu.make(for: item, services: services) { alert in
                        UIApplication.shared.frontController?.present(alert, animated: true)
                    }
                }
                let (title, symbol) = switch entry {
                case let .action(action): (action.title, action.systemImage)
                case .watchlist: (String(localized: "explore.watchlist.menu"), "bookmark")
                }
                return UIAction(
                    title: title,
                    image: UIImage(systemName: symbol),
                    attributes: disabled,
                ) { [weak self] _ in
                    self?.perform(entry, on: item, services: services, in: environment)
                }
            }
            return children.isEmpty ? nil : UIMenu(children: children)
        }
        if let target = Self.managesPlaylist(media, services: services) {
            return UIMenu(children: [
                UIAction(
                    title: String(localized: "playlist.rename.menuTitle"),
                    image: UIImage(systemName: "pencil"),
                    attributes: disabled,
                ) { [weak self] _ in
                    self?.renamePlaylist(target)
                },
                UIAction(
                    title: String(localized: "playlist.delete.menuTitle"),
                    image: UIImage(systemName: "trash"),
                    attributes: disabled.union(.destructive),
                ) { [weak self] _ in
                    self?.confirmPlaylistDeletion(target)
                },
            ])
        }
        return nil
    }
}
