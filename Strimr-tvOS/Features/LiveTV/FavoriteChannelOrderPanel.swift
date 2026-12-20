import UIKit

enum FavoriteChannelOrderPanel {
    static func make(store: LiveTVStore) -> PanelController {
        let model = FavoriteChannelOrderModel(store: store)
        return SettingsPanel.make(SettingsPageController(title: String(localized: "livetv.favorites.manage")) { _ in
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
        })
    }
}
