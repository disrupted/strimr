import SwiftUI
import UIKit

extension SettingsPages {
    static func homeNavigation(_ context: SettingsContext) -> UIViewController {
        let settings = context.settingsManager
        return SettingsPageController(title: String(localized: "settings.homeNavigation.title")) { _ in
            let interface = settings.interface
            let layouts = settings.customLibraryLayoutCount
            return [
                SettingsSection("home", header: String(localized: "settings.interface.homeRows.section"), rows: [
                    .link("homeRows", title: String(localized: "settings.interface.homeRows.title")) {
                        SettingsHostedPage(
                            title: String(localized: "settings.interface.homeRows.title"),
                            context: context,
                        ) {
                            HomeRowsSettingsView(sessionManager: context.sessionManager, settingsManager: settings)
                        }
                    },
                    .picker(
                        "continueWatchingAction",
                        title: String(localized: "settings.interface.continueWatchingAction"),
                        selection: Binding(
                            get: { settings.interface.continueWatchingAction }, set: settings.setContinueWatchingAction,
                        ),
                        options: Array(ContinueWatchingAction.allCases),
                        optionTitle: \.title,
                    ),
                    .toggle(
                        "mergeNextUp",
                        title: String(localized: "settings.interface.mergeNextUp"),
                        subtitle: String(localized: "settings.interface.mergeNextUp.footer"),
                        isOn: Binding(
                            get: { interface.mergesNextUpIntoContinueWatching },
                            set: settings.setMergesNextUpIntoContinueWatching,
                        ),
                    ),
                ]),
                SettingsSection("tabs", header: String(localized: "settings.interface.tabs.section"), rows: [
                    .picker(
                        "tabBarPlacement",
                        title: String(localized: "settings.interface.tabBarPlacement"),
                        selection: Binding(
                            get: { settings.interface.tabBarPlacement },
                            set: settings.setTabBarPlacement,
                        ),
                        options: Array(TabBarPlacement.allCases),
                        optionTitle: \.title,
                    ),
                    .picker(
                        "startupScreen",
                        title: String(localized: "settings.interface.startupScreen"),
                        selection: Binding(get: { settings.interface.startupScreen }, set: settings.setStartupScreen),
                        options: StartupScreen.selectableCases,
                        optionTitle: \.title,
                    ),
                    .toggle(
                        "favoritesTab",
                        title: String(localized: "settings.interface.displayFavoritesTab"),
                        isOn: Binding(get: { interface.displayFavoritesTab }, set: settings.setDisplayFavoritesTab),
                    ),
                    context.exploreRegistry.hasConnectedSources ? .toggle(
                        "exploreTab",
                        title: String(localized: "settings.interface.displayExploreTab"),
                        isOn: Binding(get: { interface.displayExploreTab }, set: settings.setDisplayExploreTab),
                    ) : nil,
                    .toggle(
                        "liveTVTab",
                        title: String(localized: "settings.interface.displayLiveTVTab"),
                        isOn: Binding(get: { interface.displayLiveTVTab }, set: settings.setDisplayLiveTVTab),
                    ),
                    interface.displayLiveTVTab ? .toggle(
                        "guideTint",
                        title: String(localized: "settings.interface.liveTVGuideCategoryTint"),
                        isOn: Binding(
                            get: { interface.tintsLiveTVGuideCategories }, set: settings.setTintsLiveTVGuideCategories,
                        ),
                    ) : nil,
                ]),
                SettingsSection(
                    "libraries",
                    header: String(localized: "settings.interface.libraries.section"),
                    footer: String(localized: "settings.interface.libraries.footer"),
                    rows: [
                        .link("manageLibraries", title: String(localized: "settings.interface.manageLibraries")) {
                            SettingsHostedPage(
                                title: String(localized: "settings.interface.manageLibraries"), context: context,
                            ) {
                                LibrariesSettingsView(settingsManager: settings, libraryStore: context.libraryStore)
                            }
                        },
                        .toggle(
                            "collections",
                            title: String(localized: "settings.interface.displayCollections"),
                            isOn: Binding(get: { interface.displayCollections }, set: settings.setDisplayCollections),
                        ),
                        .toggle(
                            "playlists",
                            title: String(localized: "settings.interface.displayPlaylists"),
                            isOn: Binding(get: { interface.displayPlaylists }, set: settings.setDisplayPlaylists),
                        ),
                        .picker(
                            "libraryDefaultLayout",
                            title: String(localized: "settings.interface.libraries.defaultLayout"),
                            selection: Binding(
                                get: { settings.interface.libraryDefaultLayout }, set: settings.setLibraryDefaultLayout,
                            ),
                            options: Array(LibraryDefaultLayout.allCases),
                            optionTitle: \.title,
                        ),
                        SettingsRow.action(
                            "resetLayouts",
                            title: String(localized: "settings.interface.libraries.resetLayouts \(layouts)"),
                        ) {
                            settings.resetLibraryLayouts()
                        }
                        .disabled(layouts == 0),
                    ],
                ),
            ]
        }
    }
}
