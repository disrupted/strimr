import SwiftUI
import UIKit

@MainActor
enum SettingsPages {}

extension SettingsPages {
    static func playback(_ context: SettingsContext) -> UIViewController {
        let viewModel = SettingsViewModel(settingsManager: context.settingsManager)
        return SettingsPageController(title: String(localized: "settings.playback.title")) { _ in
            // Commercial markers come from DVR recordings in practice, so the settings stay hidden without Live TV.
            let hasLiveTV = !context.registry.liveTVServices.isEmpty
            return [
                SettingsSection(
                    "externalPlayer",
                    header: String(localized: "settings.playback.externalPlayer.title"),
                    footer: viewModel.externalPlayerFooter,
                    rows: [
                        .link(
                            "externalPlayer",
                            title: String(localized: "settings.playback.externalPlayer.playIn"),
                            value: viewModel.title(for: viewModel.selectedExternalPlayerOption),
                        ) { externalPlayerOptions(viewModel) },
                        viewModel.customExternalPlayer.map { player in
                            .link(
                                "customPlayer",
                                title: String(localized: "settings.playback.externalPlayer.custom.edit"),
                            ) {
                                customExternalPlayer(player) { viewModel.saveCustomExternalPlayer($0) }
                            }
                        },
                    ],
                ),
                SettingsSection("quality", header: String(localized: "settings.playback.quality.section"), rows: [
                    .picker(
                        "quality",
                        title: String(localized: "settings.playback.quality"),
                        footnote: String(localized: "settings.playback.quality.footer"),
                        selection: viewModel.qualityPresetBinding,
                        options: Array(TranscodeQualityPreset.displayOrder),
                        optionTitle: \.title,
                    ),
                    .picker(
                        "readAhead",
                        title: String(localized: "settings.playback.readAhead"),
                        footnote: String(localized: "settings.playback.readAhead.footer"),
                        selection: viewModel.readAheadBinding,
                        options: PlaybackReadAhead.allCases,
                        optionTitle: \.title,
                    ),
                    hasLiveTV ? .toggle(
                        "transcodeLiveTV",
                        title: String(localized: "settings.playback.transcodeLiveTV"),
                        footnote: String(localized: "settings.playback.transcodeLiveTV.footer"),
                        isOn: viewModel.transcodeLiveTVBinding,
                    ) : nil,
                ]),
                SettingsSection("watching", header: String(localized: "settings.playback.watching.section"), rows: [
                    .picker(
                        "nextEpisodeAutoplay",
                        title: String(localized: "settings.playback.nextEpisodeAutoplay"),
                        selection: viewModel.nextEpisodeAutoplayBinding,
                        options: Array(viewModel.nextEpisodeAutoplayOptions),
                        optionTitle: \.title,
                    ),
                    .picker(
                        "specialsOrder",
                        title: String(localized: "settings.playback.specialsOrder"),
                        selection: viewModel.specialsOrderBinding,
                        options: SpecialsOrder.allCases,
                        optionTitle: \.title,
                    ),
                    .picker(
                        "defaultSpeed",
                        title: String(localized: "settings.playback.defaultSpeed"),
                        selection: viewModel.defaultPlaybackRateBinding,
                        options: PlaybackSpeedOptions.all.map(\.rate),
                    ) { rate in
                        String(localized: "player.settings.speed.value \(PlaybackSpeedOption(rate: rate).valueText)")
                    },
                    .picker(
                        "defaultSleepTimer",
                        title: String(localized: "settings.playback.defaultSleepTimer"),
                        selection: viewModel.defaultSleepTimerBinding,
                        options: viewModel.defaultSleepTimerOptions,
                        optionTitle: viewModel.defaultSleepTimerTitle,
                    ),
                ]),
                SettingsSection("skipping", header: String(localized: "settings.playback.skipping.title"), rows: [
                    .toggle(
                        "autoSkipIntros",
                        title: String(localized: "settings.playback.autoSkipIntros"),
                        isOn: viewModel.autoSkipIntrosBinding,
                    ),
                    .toggle(
                        "autoSkipCredits",
                        title: String(localized: "settings.playback.autoSkipCredits"),
                        isOn: viewModel.autoSkipCreditsBinding,
                    ),
                    hasLiveTV ? .toggle(
                        "autoSkipCommercials",
                        title: String(localized: "settings.playback.autoSkipCommercials"),
                        footnote: String(localized: "settings.playback.autoSkipCommercials.footer"),
                        isOn: viewModel.autoSkipCommercialsBinding,
                    ) : nil,
                ]),
            ]
        }
    }

    private static func externalPlayerOptions(_ viewModel: SettingsViewModel) -> UIViewController {
        SettingsPageController(title: String(localized: "settings.playback.externalPlayer.title")) { controller in
            [SettingsSection("options", rows: viewModel.externalPlayerOptions.map { option in
                SettingsRow(
                    id: "\(option)",
                    title: viewModel.title(for: option),
                    kind: .choice(isSelected: viewModel.selectedExternalPlayerOption == option) { [weak controller] in
                        guard let stack = controller?.navigationController else { return }
                        guard !viewModel.selectExternalPlayer(option) else {
                            stack.popViewController(animated: true)
                            return
                        }
                        let editor = customExternalPlayer(nil) { viewModel.saveCustomExternalPlayer($0) }
                        stack.setViewControllers(stack.viewControllers.dropLast() + [editor], animated: true)
                    },
                )
            })]
        }
    }

    private static func customExternalPlayer(
        _ player: CustomExternalPlayer?,
        onSave: @escaping (CustomExternalPlayer) -> Void,
    ) -> UIViewController {
        let model = CustomExternalPlayerFormModel(player: player)
        return SettingsPageController(title: String(localized: "settings.playback.externalPlayer.custom.title")) {
            controller in
            [
                SettingsSection(
                    "fields",
                    footer: String(localized: "settings.playback.externalPlayer.custom.help"),
                    rows: [
                        .text(
                            "name",
                            title: String(localized: "settings.playback.externalPlayer.custom.name"),
                            text: Bindable(model).name,
                        ),
                        .text(
                            "template",
                            title: String(localized: "settings.playback.externalPlayer.custom.template"),
                            subtitle: model.templateError,
                            text: Bindable(model).template,
                            field: .init(placeholder: "myplayer://play?url={url}", keyboardType: .URL),
                        ),
                    ],
                ),
                SettingsSection("save", rows: [
                    SettingsRow.action("save", title: String(localized: "common.actions.done")) { [weak controller] in
                        onSave(model.player)
                        controller?.navigationController?.popViewController(animated: true)
                    }
                    .disabled(!model.canSave),
                ]),
            ]
        }
    }
}
