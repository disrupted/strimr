import SwiftUI
import UIKit

extension SettingsPages {
    static func appearance(_ context: SettingsContext) -> UIViewController {
        let settings = context.settingsManager
        return SettingsPageController(title: String(localized: "settings.appearance.title")) { _ in
            let interface = settings.interface
            return [
                SettingsSection("posters", header: String(localized: "settings.appearance.posters.section"), rows: [
                    .picker(
                        "posterSize",
                        title: String(localized: "settings.interface.posterSize"),
                        subtitle: String(localized: "settings.interface.posterSize.footer"),
                        selection: Binding(get: { settings.interface.posterSize }, set: settings.setPosterSize),
                        options: Array(PosterSize.allCases),
                        optionTitle: \.title,
                    ),
                    .toggle(
                        "cardLabels",
                        title: String(localized: "settings.interface.cardLabels"),
                        subtitle: String(localized: "settings.interface.cardLabels.footer"),
                        isOn: Binding(get: { interface.showsCardLabels }, set: settings.setShowsCardLabels),
                    ),
                    .toggle(
                        "watchStatusBadges",
                        title: String(localized: "settings.interface.watchStatusBadges"),
                        subtitle: String(localized: "settings.interface.watchStatusBadges.footer"),
                        isOn: Binding(
                            get: { interface.showsWatchStatusBadges }, set: settings.setShowsWatchStatusBadges,
                        ),
                    ),
                ]),
                SettingsSection(
                    "seriesArtwork",
                    header: String(localized: "settings.interface.seriesArtwork.title"),
                    footer: String(localized: "settings.interface.seriesArtwork.description"),
                    rows: [
                        .picker(
                            "spoilerProtection",
                            title: String(localized: "settings.interface.spoilerProtection.title"),
                            subtitle: String(localized: "settings.interface.spoilerProtection.description"),
                            selection: Binding(
                                get: { settings.interface.spoilerProtection }, set: settings.setSpoilerProtection,
                            ),
                            options: Array(SpoilerProtectionLevel.allCases),
                            optionTitle: \.title,
                        ),
                        .picker(
                            "landscapeEpisodeArtwork",
                            title: String(localized: "settings.interface.seriesArtwork.landscape"),
                            selection: Binding(
                                get: { settings.interface.landscapeEpisodeArtwork },
                                set: settings.setLandscapeEpisodeArtwork,
                            ),
                            options: Array(LandscapeEpisodeArtwork.allCases),
                            optionTitle: \.title,
                        ),
                        .picker(
                            "portraitEpisodeArtwork",
                            title: String(localized: "settings.interface.seriesArtwork.portrait"),
                            selection: Binding(
                                get: { settings.interface.portraitEpisodeArtwork },
                                set: settings.setPortraitEpisodeArtwork,
                            ),
                            options: Array(PortraitEpisodeArtwork.allCases),
                            optionTitle: \.title,
                        ),
                    ],
                ),
                SettingsSection("details", header: String(localized: "settings.appearance.details.section"), rows: [
                    .toggle(
                        "titleLogo",
                        title: String(localized: "settings.interface.titleLogo"),
                        subtitle: String(localized: "settings.interface.titleLogo.footer"),
                        isOn: Binding(get: { interface.showsTitleLogo }, set: settings.setShowsTitleLogo),
                    ),
                    .picker(
                        "themeMusic",
                        title: String(localized: "settings.interface.themeMusic"),
                        subtitle: String(localized: "settings.interface.themeMusic.footer"),
                        selection: Binding(
                            get: { settings.interface.themeMusicVolume }, set: settings.setThemeMusicVolume,
                        ),
                        options: Array(ThemeMusicVolume.allCases),
                        optionTitle: \.title,
                    ),
                ]),
            ]
        }
    }
}
