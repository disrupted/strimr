import UIKit

extension SettingsPages {
    static func player(_ context: SettingsContext) -> UIViewController {
        let viewModel = SettingsViewModel(settingsManager: context.settingsManager)
        let seconds = { (value: Int) in String(localized: "settings.playback.seconds \(value)") }
        return SettingsPageController(title: String(localized: "settings.player.title")) { _ in
            [
                SettingsSection("remote", header: String(localized: "settings.playback.remote.title"), rows: [
                    .picker(
                        "rewind",
                        title: String(localized: "settings.playback.rewind"),
                        selection: viewModel.rewindBinding,
                        options: Array(viewModel.seekOptions),
                        optionTitle: seconds,
                    ),
                    .picker(
                        "fastForward",
                        title: String(localized: "settings.playback.fastForward"),
                        selection: viewModel.fastForwardBinding,
                        options: Array(viewModel.seekOptions),
                        optionTitle: seconds,
                    ),
                    .picker(
                        "centerClick",
                        title: String(localized: "settings.playback.centerClick"),
                        selection: viewModel.centerClickActionBinding,
                        options: PlayerCenterClickAction.allCases,
                        optionTitle: \.title,
                    ),
                ]),
                SettingsSection("timeline", header: String(localized: "settings.playback.timeline.title"), rows: [
                    .toggle(
                        "chapters",
                        title: String(localized: "settings.playback.showChaptersOnTimeline"),
                        isOn: viewModel.showChaptersOnTimelineBinding,
                    ),
                    .toggle(
                        "skipSegments",
                        title: String(localized: "settings.playback.showSkipSegmentsOnTimeline"),
                        isOn: viewModel.showSkipSegmentsOnTimelineBinding,
                    ),
                    .toggle(
                        "endsAt",
                        title: String(localized: "settings.playback.showEndsAtTime"),
                        isOn: viewModel.showEndsAtTimeBinding,
                    ),
                    .toggle(
                        "scrubThumbnails",
                        title: String(localized: "settings.playback.scrubThumbnails"),
                        footnote: String(localized: "settings.playback.scrubThumbnails.description"),
                        isOn: viewModel.showScrubThumbnailPreviewsBinding,
                    ),
                    SettingsRow.toggle(
                        "generateScrubThumbnails",
                        title: String(localized: "settings.playback.generateMissingScrubThumbnails"),
                        footnote: String(localized: "settings.playback.generateMissingScrubThumbnails.description"),
                        isOn: viewModel.generateMissingScrubThumbnailPreviewsBinding,
                    )
                    .disabled(!viewModel.showsScrubThumbnailPreviews),
                ]),
                SettingsSection("overlay", header: String(localized: "settings.playback.overlay.title"), rows: [
                    .toggle(
                        "clock",
                        title: String(localized: "settings.playback.showClock"),
                        isOn: viewModel.showClockBinding,
                    ),
                    .toggle(
                        "infoWhenPaused",
                        title: String(localized: "settings.playback.showInfoWhenPaused"),
                        footnote: String(localized: "settings.playback.showInfoWhenPaused.description"),
                        isOn: viewModel.showInfoWhenPausedBinding,
                    ),
                ]),
            ]
        }
    }
}
