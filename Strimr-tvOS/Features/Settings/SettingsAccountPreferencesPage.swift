import UIKit

extension SettingsPages {
    static func accountPreferences(_ context: SettingsContext) -> UIViewController {
        let registry = context.sessionManager.registry
        var viewModels: [String: AccountPreferencesViewModel] = [:]
        let viewModel = { (target: AccountPreferencesTarget) in
            let key = "\(registry.generation).\(target.id)"
            if let viewModel = viewModels[key] {
                return viewModel
            }
            let viewModel = AccountPreferencesViewModel(service: target.service)
            viewModels[key] = viewModel
            return viewModel
        }
        return SettingsPageController(title: String(localized: "settings.accountPreferences.title")) {
            let targets = registry.accountPreferencesTargets()
            guard targets.count == 1, let target = targets.first else { return }
            await viewModel(target).load()
        } content: { controller in
            let targets = registry.accountPreferencesTargets()
            if targets.isEmpty {
                return [SettingsSection(
                    "empty",
                    header: String(localized: "settings.accountPreferences.empty.title"),
                    rows: [.info("empty", title: String(localized: "settings.accountPreferences.empty.message"))],
                )]
            }
            if targets.count == 1, let target = targets.first {
                return accountPreferencesSections(viewModel(target), on: controller)
            }
            let rows = targets.map { target in
                SettingsRow.link(target.id, title: target.title, subtitle: target.subtitle) {
                    let model = viewModel(target)
                    return SettingsPageController(title: target.title) {
                        await model.load()
                    } content: { controller in
                        accountPreferencesSections(model, on: controller)
                    }
                }
            }
            return [SettingsSection(
                "accounts", footer: String(localized: "settings.accountPreferences.pickAccount"), rows: rows,
            )]
        }
    }

    private static func accountPreferencesSections(
        _ viewModel: AccountPreferencesViewModel,
        on controller: SettingsPageController,
    ) -> [SettingsSection] {
        if viewModel.saveFailed {
            Task { @MainActor [weak controller] in
                controller?
                    .showAlert(title: String(localized: "settings.accountPreferences.saveFailed"), message: nil) {
                        viewModel.saveFailed = false
                    }
            }
        }
        if viewModel.loadFailed {
            return [SettingsSection(
                "failed",
                header: String(localized: "settings.accountPreferences.loadFailed"),
                rows: [.action("retry", title: String(localized: "common.actions.retry")) {
                    Task { await viewModel.load() }
                }],
            )]
        }
        guard let preferences = viewModel.preferences else {
            return [SettingsSection("loading", rows: [
                SettingsRow.info("loading", title: String(localized: "settings.accountPreferences.title"))
                    .loading(true),
            ])]
        }
        return [
            SettingsSection("audio", header: String(localized: "settings.playback.audio.title"), rows: [
                .picker(
                    "audioLanguage",
                    title: String(localized: "settings.accountPreferences.audioLanguage"),
                    selection: viewModel.audioLanguage,
                    options: viewModel.languageOptions(selected: preferences.audioLanguage),
                    optionTitle: viewModel.languageTitle,
                ),
                .toggle(
                    "selectsAudioByLanguage",
                    title: String(localized: "settings.accountPreferences.selectsAudioByLanguage"),
                    subtitle: String(localized: "settings.accountPreferences.selectsAudioByLanguage.footer"),
                    isOn: viewModel.selectsAudioByLanguage,
                ),
            ]),
            SettingsSection(
                "subtitles",
                header: String(localized: "settings.playback.subtitles.title"),
                footer: String(localized: "settings.accountPreferences.footer"),
                rows: [
                    .picker(
                        "subtitleLanguage",
                        title: String(localized: "settings.accountPreferences.subtitleLanguage"),
                        selection: viewModel.subtitleLanguage,
                        options: viewModel.languageOptions(selected: preferences.subtitleLanguage),
                        optionTitle: viewModel.languageTitle,
                    ),
                    .picker(
                        "subtitleMode",
                        title: String(localized: "settings.accountPreferences.subtitleMode"),
                        selection: viewModel.subtitleMode,
                        options: viewModel.subtitleModes,
                        optionTitle: \.title,
                    ),
                ],
            ),
        ]
    }
}
