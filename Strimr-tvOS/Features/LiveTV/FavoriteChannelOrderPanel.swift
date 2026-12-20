import UIKit

enum FavoriteChannelOrderPanel {
    static func make(store: LiveTVStore) -> PanelController {
        let model = FavoriteChannelOrderModel(store: store)
        let page = SettingsPageController(
            title: String(localized: "livetv.favorites.manage"),
            style: .panel,
        ) { _ in
            let favorites = model.favorites
            guard !favorites.isEmpty else {
                return [SettingsSection("empty", rows: [
                    .info("empty", title: String(localized: "livetv.empty.favorites")),
                ])]
            }
            return [SettingsSection("favorites", rows: favorites.map { channel in
                SettingsRow.info(
                    channel.identity.storageKey,
                    title: channel.name,
                    value: channel.number,
                )
                .symbol("star.fill", tint: .systemYellow)
                .movable { offset in model.move(channelID: channel.id, by: offset) }
            })]
        }
        let navigation = UINavigationController(rootViewController: page)
        navigation.setNavigationBarHidden(true, animated: false)
        return PanelController(content: navigation, placement: .side)
    }
}
