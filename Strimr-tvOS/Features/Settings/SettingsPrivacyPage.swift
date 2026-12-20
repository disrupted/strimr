import SwiftUI
import UIKit

extension SettingsPages {
    static func privacy(_: SettingsContext) -> UIViewController {
        SettingsPageController(title: String(localized: "settings.privacy.title")) { controller in
            [
                SettingsSection(
                    "errorReports",
                    footer: String(localized: "settings.privacy.errorReports.footer"),
                    rows: [
                        .toggle(
                            "errorReports",
                            title: String(localized: "settings.privacy.errorReports"),
                            isOn: Binding(get: { ErrorReporter.isEnabled }, set: { [weak controller] enabled in
                                ErrorReporter.setEnabled(enabled)
                                controller?.setNeedsUpdateProperties()
                            }),
                        ),
                    ],
                ),
                SettingsSection("trackers", rows: [
                    .info("trackers", title: String(localized: "settings.privacy.trackers")),
                ]),
                SettingsSection("policy", header: String(localized: "settings.privacy.policy"), rows: [
                    .content("policy") { QRCodeLink(url: AppInfo.privacyPolicyURL) },
                ]),
            ]
        }
    }
}
