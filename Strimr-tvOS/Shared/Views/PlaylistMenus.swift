import UIKit

enum PlaylistAlerts {
    static func name(
        title: String,
        confirmTitle: String,
        initialName: String = "",
        onSubmit: @escaping (String) -> Void,
    ) -> UIAlertController {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        let confirm = UIAlertAction(title: confirmTitle, style: .default) { [weak alert] _ in
            onSubmit(trimmed(alert?.textFields?.first?.text))
        }
        alert.addTextField { field in
            field.text = initialName
            field.placeholder = String(localized: "playlist.name.placeholder")
            field.autocapitalizationType = .sentences
            field.addAction(UIAction { _ in
                confirm.isEnabled = !trimmed(field.text).isEmpty
            }, for: .editingChanged)
        }
        confirm.isEnabled = !trimmed(initialName).isEmpty
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.cancel"), style: .cancel))
        alert.addAction(confirm)
        alert.preferredAction = confirm
        return alert
    }

    static func deletion(playlistTitle: String, onDelete: @escaping () -> Void) -> UIAlertController {
        let alert = UIAlertController(
            title: String(localized: "playlist.delete.confirm.title \(playlistTitle)"),
            message: String(localized: "playlist.delete.confirm.message"),
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.delete"), style: .destructive) { _ in
            onDelete()
        })
        return alert
    }

    static func failure(_ failure: PlaylistActionFailure) -> UIAlertController {
        let alert = UIAlertController(title: failure.title, message: failure.message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .default))
        return alert
    }

    private static func trimmed(_ text: String?) -> String {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum AddToPlaylistMenu {
    /// The playlists load when the submenu opens, so they are current without a modal in between.
    static func make(
        for media: MediaItem,
        services: MediaServices,
        present: @escaping (UIViewController) -> Void,
    ) -> UIMenu {
        let model = AddToPlaylistViewModel(media: media, services: services)
        let reportFailure = { [weak model] in
            guard let failure = model?.failure else { return }
            model?.failure = nil
            present(PlaylistAlerts.failure(failure))
        }
        let newPlaylist = UIAction(
            title: String(localized: "playlist.add.new"),
            image: UIImage(systemName: "plus"),
        ) { _ in
            present(PlaylistAlerts.name(
                title: String(localized: "playlist.create.title"),
                confirmTitle: String(localized: "playlist.create.action"),
            ) { title in
                Task {
                    if await !model.createPlaylist(named: title) {
                        reportFailure()
                    }
                }
            })
        }
        let playlists = UIDeferredMenuElement.uncached { completion in
            Task {
                await model.load()
                if let error = model.errorMessage {
                    completion([UIAction(
                        title: error,
                        image: UIImage(systemName: "exclamationmark.triangle"),
                        attributes: .disabled,
                    ) { _ in }])
                    return
                }
                completion(model.playlists.map { playlist in
                    let action = UIAction(title: playlist.title) { _ in
                        Task {
                            if await !model.add(to: playlist) {
                                reportFailure()
                            }
                        }
                    }
                    action.subtitle = playlist.leafCount.map {
                        String(localized: "media.labels.elementsCount \($0)")
                    }
                    return action
                })
            }
        }
        return UIMenu(
            title: String(localized: "playlist.add.title"),
            image: UIImage(systemName: "text.badge.plus"),
            children: [
                UIMenu(options: .displayInline, children: [newPlaylist]),
                UIMenu(
                    title: String(localized: "playlist.add.existing"),
                    options: .displayInline,
                    children: [playlists],
                ),
            ],
        )
    }
}

extension UIApplication {
    /// The controller in front of the active window, for UIKit menus that have no screen of their own to present from.
    var frontController: UIViewController? {
        let window = connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .keyWindow
        var controller = window?.rootViewController
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        return controller
    }
}
