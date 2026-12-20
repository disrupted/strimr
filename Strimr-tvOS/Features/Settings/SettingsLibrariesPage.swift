import SwiftUI
import UIKit

extension SettingsPages {
    static func libraries(_ context: SettingsContext) -> UIViewController {
        let displayed = DisplayedLibrariesViewModel(
            settingsManager: context.settingsManager, libraryStore: context.libraryStore,
        )
        let pinned = NavigationLibrariesViewModel(
            settingsManager: context.settingsManager, libraryStore: context.libraryStore,
        )
        let displayedRow = { (library: Library) -> SettingsRow in
            let move: @MainActor (Int) -> Void = { offset in
                guard let index = displayed.libraries.firstIndex(where: { $0.identity == library.identity })
                else { return }
                displayed.moveLibrary(at: index, by: offset)
            }
            let isDisplayed = displayed.displayedBinding(for: library)
            return SettingsRow.toggle(
                library.identity.stableKey,
                title: library.title,
                subtitle: displayed.subtitle(for: library),
                isOn: isDisplayed,
            )
            .movable(move)
            .menu([.init(
                title: isDisplayed.wrappedValue
                    ? String(localized: "library.menu.hide") : String(localized: "library.menu.show"),
                symbol: isDisplayed.wrappedValue ? "eye.slash" : "eye",
            ) {
                isDisplayed.wrappedValue.toggle()
            }])
        }
        let pinnedRow = { (library: Library) -> SettingsRow in
            let move: @MainActor (Int) -> Void = { offset in
                guard let index = pinned.libraries.firstIndex(where: { $0.identity == library.identity })
                else { return }
                pinned.moveLibrary(at: index, by: offset)
            }
            return SettingsRow.toggle(
                library.identity.stableKey,
                title: library.title,
                subtitle: pinned.subtitle(for: library),
                isOn: pinned.navigationBinding(for: library),
            )
            .movable(pinned.isSelected(library) ? move : nil)
        }
        return SettingsPageController(title: String(localized: "settings.interface.manageLibraries")) {
            await displayed.loadLibraries()
        } content: { _ in
            [
                SettingsSection(
                    "displayed",
                    header: String(localized: "settings.interface.displayedLibraries"),
                    rows: libraryRows(
                        displayed.libraries, isLoading: displayed.isLoading, id: "displayed", row: displayedRow,
                    ),
                ),
                SettingsSection(
                    "pinned",
                    header: String(localized: "settings.interface.navigationLibraries"),
                    rows: libraryRows(pinned.libraries, isLoading: pinned.isLoading, id: "pinned", row: pinnedRow),
                ),
            ]
        }
    }

    private static func libraryRows(
        _ libraries: [Library],
        isLoading: Bool,
        id: String,
        row: (Library) -> SettingsRow,
    ) -> [SettingsRow] {
        if libraries.isEmpty {
            return [isLoading
                ? SettingsRow.info("\(id).loading", title: String(localized: "settings.interface.manageLibraries"))
                .loading(true)
                : .note("\(id).empty", text: String(localized: "settings.interface.displayedLibraries.empty"))]
        }
        return libraries.map(row)
    }
}
