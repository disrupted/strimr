import SwiftUI
import UIKit

extension SettingsPages {
    static func home(_ context: SettingsContext) -> UIViewController {
        let settings = context.settingsManager
        let viewModel = HomeViewModel(sessionManager: context.sessionManager, settingsManager: settings)
        let shownRow = { (row: HomeRow) -> SettingsRow in
            let move: @MainActor (Int) -> Void = { offset in
                guard let index = viewModel.shownRowsForEditing.firstIndex(where: { $0.id == row.id }) else { return }
                viewModel.moveRow(at: index, by: offset)
            }
            return SettingsRow.link(
                "row-\(row.id)",
                title: row.title,
                subtitle: subtitle(for: row),
                value: viewModel.rowStyle(of: row).settingsTitle,
            ) {
                homeRow(row, viewModel: viewModel)
            }
            .movable(move)
            .menu([.init(title: String(localized: "settings.interface.homeRows.hide"), symbol: "eye.slash") {
                viewModel.setRowVisible(row.id, visible: false)
            }])
        }
        let groupRow = { (group: HomeRowGroup) -> SettingsRow in
            let shown = group.rows.count(where: { viewModel.isRowVisible($0.id) })
            return .link(
                "group-\(group.id)",
                title: groupTitle(group),
                subtitle: group.serverName.map { String(localized: "settings.homeRows.serverSubtitle \($0)") },
                value: String(localized: "settings.interface.homeRows.groupCount \(shown) \(group.rows.count)"),
            ) {
                homeRowGroup(group.id, viewModel: viewModel)
            }
        }
        return SettingsPageController(title: String(localized: SettingsCategory.home.title)) {
            await viewModel.load()
            await viewModel.loadCatalog()
        } content: { _ in
            let shownRows = viewModel.shownRowsForEditing
            let groups = viewModel.rowGroups
            return [
                heroSection(context),
                continueWatchingSection(settings),
                SettingsSection(
                    "shown",
                    header: String(localized: "settings.interface.homeRows.section"),
                    footer: String(localized: "settings.interface.homeRows.description"),
                    rows: shownRowsContent(viewModel, shownRows: shownRows, row: shownRow),
                ),
                groups.isEmpty ? nil : SettingsSection(
                    "groups",
                    header: String(localized: "settings.interface.homeRows.addRows"),
                    rows: groups.map(groupRow),
                ),
                SettingsSection("restore", rows: [
                    .action(
                        "restore",
                        title: String(localized: "settings.interface.homeRows.restoreDefaults"),
                        destructive: true,
                        perform: viewModel.resetRowPreferences,
                    ),
                ]),
            ].compactMap(\.self)
        }
    }

    private static func continueWatchingSection(_ settings: SettingsManager) -> SettingsSection {
        SettingsSection(
            "continueWatching",
            header: String(localized: "settings.interface.continueWatching.section"),
            rows: [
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
                    footnote: String(localized: "settings.interface.mergeNextUp.footer"),
                    isOn: Binding(
                        get: { settings.interface.mergesNextUpIntoContinueWatching },
                        set: settings.setMergesNextUpIntoContinueWatching,
                    ),
                ),
            ],
        )
    }

    private static func heroSection(_ context: SettingsContext) -> SettingsSection {
        let settings = context.settingsManager
        let interface = settings.interface
        let footer = [
            interface.homeHero == .continueWatching
                ? String(localized: "settings.interface.homeHero.continueWatchingFooter") : nil,
            String(localized: "settings.interface.heroSize.footer"),
        ].compactMap(\.self).joined(separator: "\n")
        return SettingsSection(
            "hero",
            header: String(localized: "settings.interface.homeHero.section"),
            footer: footer,
            rows: [
                .picker(
                    "homeHero",
                    title: String(localized: "settings.interface.homeHero"),
                    selection: Binding(get: { settings.interface.homeHero }, set: settings.setHomeHero),
                    options: Array(HomeHeroSource.allCases),
                    optionTitle: \.title,
                ),
                interface.homeHero == .discover && context.seerrStore.isLoggedIn ? .toggle(
                    "includesTrending",
                    title: String(localized: "settings.interface.homeHero.includesTrending"),
                    isOn: Binding(
                        get: { settings.interface.homeHeroIncludesTrending },
                        set: settings.setHomeHeroIncludesTrending,
                    ),
                ) : nil,
                .picker(
                    "heroSize",
                    title: String(localized: "settings.interface.heroSize"),
                    selection: Binding(get: { settings.interface.heroSize }, set: settings.setHeroSize),
                    options: Array(HeroSize.allCases),
                    optionTitle: \.title,
                ),
            ],
        )
    }

    private static func shownRowsContent(
        _ viewModel: HomeViewModel,
        shownRows: [HomeRow],
        row: (HomeRow) -> SettingsRow,
    ) -> [SettingsRow] {
        if viewModel.availableRows.isEmpty, viewModel.isLoading {
            return [SettingsRow.info("loading", title: String(localized: "home.loading")).loading(true)]
        }
        if viewModel.availableRows.isEmpty, let errorMessage = viewModel.errorMessage {
            return [SettingsRow.info("error", title: errorMessage)
                .symbol("exclamationmark.triangle.fill", tint: .systemRed)]
        }
        if shownRows.isEmpty {
            return [.note("empty", text: String(localized: "common.empty.nothingToShow"))]
        }
        return shownRows.map(row)
    }

    private static func homeRow(_ row: HomeRow, viewModel: HomeViewModel) -> UIViewController {
        SettingsPageController(title: row.title) { controller in
            let style = viewModel.rowStyle(of: row)
            return [
                SettingsSection(
                    "style",
                    header: String(localized: "settings.interface.homeRows.style"),
                    rows: [HomeRowStyle.portrait, .landscape].map { option in
                        SettingsRow(
                            id: "style-\(option)",
                            title: option.settingsTitle,
                            kind: .choice(isSelected: style == option) {
                                viewModel.setRowStyle(option, of: row)
                            },
                        )
                    },
                ),
                SettingsSection("hide", rows: [
                    .action("hide", title: String(localized: "settings.interface.homeRows.hide")) { [weak controller] in
                        viewModel.setRowVisible(row.id, visible: false)
                        controller?.navigationController?.popViewController(animated: true)
                    },
                ]),
            ]
        }
    }

    private static func homeRowGroup(_ groupID: String, viewModel: HomeViewModel) -> UIViewController {
        let title = viewModel.rowGroups.first { $0.id == groupID }.map(groupTitle) ?? ""
        return SettingsPageController(title: title) { _ in
            guard let group = viewModel.rowGroups.first(where: { $0.id == groupID }) else {
                return [SettingsSection("rows", rows: [
                    .note("empty", text: String(localized: "common.empty.nothingToShow")),
                ])]
            }
            return [SettingsSection(
                "rows",
                header: group.serverName.map { String(localized: "settings.homeRows.serverSubtitle \($0)") },
                footer: group.isExcludedFromServerHome
                    ? String(localized: "settings.homeRows.excludedFromServerHome") : nil,
                rows: group.rows.map { row in
                    .toggle("row-\(row.id)", title: row.title, isOn: Binding(
                        get: { viewModel.isRowVisible(row.id) },
                        set: { viewModel.setRowVisible(row.id, visible: $0) },
                    ))
                },
            )]
        }
    }

    private static func groupTitle(_ group: HomeRowGroup) -> String {
        group.libraryName ?? String(localized: "settings.interface.homeRows.otherRows")
    }

    private static func subtitle(for row: HomeRow) -> String? {
        let server = row.serverName.map { String(localized: "settings.homeRows.serverSubtitle \($0)") }
        let parts = [row.libraryName, server].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private extension HomeRowStyle {
    var settingsTitle: String {
        switch self {
        case .portrait: String(localized: "settings.interface.homeRows.style.posters")
        case .landscape: String(localized: "settings.interface.homeRows.style.thumbnails")
        }
    }
}
