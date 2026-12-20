import SwiftUI
import UIKit

extension SettingsPages {
    static func subtitles(_ context: SettingsContext) -> UIViewController {
        let viewModel = SettingsViewModel(settingsManager: context.settingsManager)
        return SettingsPageController(title: String(localized: "settings.playback.subtitles.title")) { _ in
            [
                SettingsSection(
                    "styledASS",
                    footer: String(localized: "settings.playback.subtitles.styledASS.description"),
                    rows: [.toggle(
                        "styledASS",
                        title: String(localized: "settings.playback.subtitles.styledASS"),
                        isOn: viewModel.styledASSSubtitlesBinding,
                    )],
                ),
                SettingsSection(
                    "automaticSearch",
                    footer: String(localized: "settings.playback.subtitles.automaticSearch.description"),
                    rows: [.toggle(
                        "automaticSearch",
                        title: String(localized: "settings.playback.subtitles.automaticSearch"),
                        isOn: viewModel.automaticSubtitleSearchBinding,
                    )],
                ),
                SettingsSection(
                    "skipBack",
                    footer: String(localized: "settings.playback.subtitles.showOnSkipBack.description"),
                    rows: [.toggle(
                        "skipBack",
                        title: String(localized: "settings.playback.subtitles.showOnSkipBack"),
                        isOn: viewModel.showSubtitlesOnSkipBackBinding,
                    )],
                ),
                SettingsSection(
                    "preview",
                    header: String(localized: "settings.playback.subtitles.preview.title"),
                    rows: [
                        .content("preview") {
                            SubtitleAppearancePreview(appearance: context.settingsManager.playback.subtitleAppearance)
                                .frame(height: 180)
                        },
                    ],
                ),
                SettingsSection("appearance", footer: String(localized: "settings.playback.subtitles.footer"), rows: [
                    .picker(
                        "fontSize",
                        title: String(localized: "settings.playback.subtitleFontSize"),
                        selection: viewModel.subtitleFontSizeBinding,
                        options: Array(viewModel.subtitleFontSizeOptions),
                    ) { String(localized: "settings.playback.fontSize \($0)") },
                    .picker(
                        "color",
                        title: String(localized: "settings.playback.subtitles.color"),
                        selection: viewModel.subtitleTextColorBinding,
                        options: Array(viewModel.subtitleTextColorOptions),
                    ) { String(localized: $0.localizedName) },
                    .picker(
                        "weight",
                        title: String(localized: "settings.playback.subtitles.weight"),
                        selection: viewModel.subtitleFontWeightBinding,
                        options: Array(viewModel.subtitleFontWeightOptions),
                    ) { String(localized: $0.localizedName) },
                    .picker(
                        "background",
                        title: String(localized: "settings.playback.subtitles.background"),
                        selection: viewModel.subtitleBackgroundStrengthBinding,
                        options: Array(viewModel.subtitleBackgroundStrengthOptions),
                    ) { String(localized: $0.localizedName) },
                    .picker(
                        "edge",
                        title: String(localized: "settings.playback.subtitles.edge"),
                        selection: viewModel.subtitleEdgeStyleBinding,
                        options: Array(viewModel.subtitleEdgeStyleOptions),
                    ) { String(localized: $0.localizedName) },
                    .picker(
                        "position",
                        title: String(localized: "settings.playback.subtitles.position"),
                        selection: viewModel.subtitleVerticalPositionBinding,
                        options: Array(viewModel.subtitleVerticalPositionOptions),
                    ) { String(localized: $0.localizedName) },
                ]),
                viewModel.showsSubtitleBottomMargin ? SettingsSection(
                    "bottomMargin",
                    footer: String(localized: "settings.playback.subtitles.bottomMargin.description"),
                    rows: [.picker(
                        "bottomMargin",
                        title: String(localized: "settings.playback.subtitles.bottomMargin"),
                        selection: viewModel.subtitleBottomMarginBinding,
                        options: Array(viewModel.subtitleBottomMarginOptions),
                    ) { String(localized: $0.localizedName) }],
                ) : nil,
                SettingsSection(
                    "brightness",
                    footer: String(localized: "settings.playback.subtitles.brightness.description"),
                    rows: [.picker(
                        "brightness",
                        title: String(localized: "settings.playback.subtitles.brightness"),
                        selection: viewModel.subtitleBrightnessBinding,
                        options: Array(viewModel.subtitleBrightnessOptions),
                    ) { String(localized: $0.localizedName) }],
                ),
                SettingsSection("reset", rows: [
                    .action("reset", title: String(localized: "settings.playback.subtitles.reset")) {
                        viewModel.resetSubtitleAppearance()
                    },
                ]),
            ].compactMap(\.self)
        }
    }
}
