import UIKit

extension SettingsPages {
    static func audio(_ context: SettingsContext) -> UIViewController {
        let settingsManager = context.settingsManager
        let viewModel = SettingsViewModel(settingsManager: settingsManager)
        return SettingsPageController(title: String(localized: "settings.playback.audio.title")) { _ in
            let delay = settingsManager.playback.audioDelayMilliseconds
            return [
                SettingsSection("audio", rows: [
                    .toggle(
                        "lossless",
                        title: String(localized: "settings.playback.losslessAudio"),
                        subtitle: String(localized: "settings.playback.losslessAudio.footer"),
                        isOn: viewModel.losslessAudioBinding,
                    ),
                    viewModel.isSpatialAudioAvailable ? .toggle(
                        "spatial",
                        title: String(localized: "settings.playback.spatialAudio"),
                        subtitle: String(localized: "settings.playback.spatialAudio.footer"),
                        isOn: viewModel.spatialAudioBinding,
                    ) : nil,
                    .toggle(
                        "rememberTracks",
                        title: String(localized: "settings.playback.rememberTrackSelections"),
                        subtitle: String(localized: "settings.playback.rememberTrackSelections.footer"),
                        isOn: viewModel.rememberTrackSelectionsBinding,
                    ),
                ]),
                SettingsSection(
                    "enhancements",
                    header: String(localized: "settings.playback.audioEnhancements"),
                    footer: String(localized: "settings.playback.audioEnhancements.footer"),
                    rows: [
                        .toggle(
                            "nightMode",
                            title: String(localized: "settings.playback.nightMode"),
                            subtitle: String(localized: "settings.playback.nightMode.footer"),
                            isOn: viewModel.nightModeBinding,
                        ),
                        .picker(
                            "dialogueBoost",
                            title: String(localized: "settings.playback.dialogueBoost"),
                            subtitle: String(localized: "settings.playback.dialogueBoost.footer"),
                            selection: viewModel.dialogueBoostBinding,
                            options: DialogueBoost.allCases,
                            optionTitle: \.title,
                        ),
                    ],
                ),
                SettingsSection("delay", footer: String(localized: "settings.playback.audioDelay.footer"), rows: [
                    .adjust(
                        "delay",
                        title: String(localized: "settings.playback.audioDelay"),
                        subtitle: PlaybackOffsetKind.audio.directionLabel(milliseconds: delay),
                        value: PlaybackOffsetFormatter.string(milliseconds: delay),
                    ) { direction in
                        let stepped = PlaybackOffsetRange.audio.stepped(
                            PlaybackOffset(milliseconds: delay), by: direction, coarse: false,
                        )
                        settingsManager.setAudioDelayMilliseconds(stepped.milliseconds)
                    },
                    delay != 0 ? .action("resetDelay", title: String(localized: "player.settings.sync.reset")) {
                        settingsManager.setAudioDelayMilliseconds(0)
                    } : nil,
                ]),
            ]
        }
    }
}
