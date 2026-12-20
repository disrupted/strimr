import SwiftUI
import UIKit

extension SettingsPages {
    static func integrations(_ context: SettingsContext) -> UIViewController {
        SettingsPageController(title: String(localized: "settings.integrations.title")) { _ in
            let store = context.seerrStore
            return [
                SettingsSection("seerr", rows: [
                    SettingsRow.link(
                        "seerr",
                        title: String(localized: "integrations.seerr.title"),
                        subtitle: store.baseURLString ?? String(localized: "integrations.seerr.setup.description"),
                    ) {
                        seerr(SeerrViewModel(
                            store: store,
                            sessionManager: context.sessionManager,
                            sessionService: SeerrSessionService(),
                        ))
                    }
                    .symbol("film"),
                ]),
                SettingsSection("trackers", rows: TrackerService.allCases.map { service in
                    SettingsRow.link(
                        service.rawValue,
                        title: service.displayName,
                        subtitle: TrackerCoordinator.shared.state(for: service).statusText,
                    ) {
                        SettingsHostedPage(title: service.displayName, context: context) {
                            TrackerSettingsView(service: service)
                        }
                    }
                    .symbol("arrow.triangle.2.circlepath")
                }),
            ]
        }
    }
}
