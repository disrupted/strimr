import SwiftUI

extension PlaybackOffsetKind {
    var title: String {
        switch self {
        case .audio: String(localized: "player.settings.sync.audio")
        case .subtitles: String(localized: "player.settings.sync.subtitles")
        }
    }

    var systemImage: String {
        switch self {
        case .audio: "waveform"
        case .subtitles: "captions.bubble"
        }
    }

    /// The value shown next to the menu entry: "Off" at zero.
    func menuValue(milliseconds: Int) -> String {
        milliseconds == 0
            ? String(localized: "player.settings.sync.off")
            : PlaybackOffsetFormatter.string(milliseconds: milliseconds)
    }

    func directionLabel(milliseconds: Int) -> String? {
        switch (self, milliseconds.signum()) {
        case (.audio, 1): String(localized: "player.settings.sync.audio.later")
        case (.audio, -1): String(localized: "player.settings.sync.audio.earlier")
        case (.subtitles, 1): String(localized: "player.settings.sync.subtitles.later")
        case (.subtitles, -1): String(localized: "player.settings.sync.subtitles.earlier")
        default: nil
        }
    }
}

extension PlaybackOffsetAvailability {
    var message: String? {
        switch self {
        case .available, .noSubtitleTrack: nil
        case .unavailableForStream: String(localized: "player.settings.sync.unavailable")
        case .burnedInSubtitles: String(localized: "player.settings.sync.subtitles.burnedIn")
        }
    }
}

/// An entry of the player menu that opens the sync bar.
struct PlaybackOffsetMenuItem: Hashable, Identifiable {
    let kind: PlaybackOffsetKind
    let milliseconds: Int
    let availability: PlaybackOffsetAvailability

    var id: PlaybackOffsetKind {
        kind
    }

    var value: String {
        kind.menuValue(milliseconds: milliseconds)
    }

    var isActive: Bool {
        milliseconds != 0
    }
}

extension PlayerController {
    func offsetMenuItem(_ kind: PlaybackOffsetKind, burnsSubtitles: Bool) -> PlaybackOffsetMenuItem {
        switch kind {
        case .audio:
            PlaybackOffsetMenuItem(
                kind: .audio,
                milliseconds: audioDelayMilliseconds,
                availability: audioDelayAvailability,
            )
        case .subtitles:
            PlaybackOffsetMenuItem(
                kind: .subtitles,
                milliseconds: subtitleDelayMilliseconds,
                availability: subtitleDelayAvailability(burnsSubtitles: burnsSubtitles),
            )
        }
    }

    func offsetMenuItems(burnsSubtitles: Bool) -> [PlaybackOffsetMenuItem] {
        [
            offsetMenuItem(.audio, burnsSubtitles: burnsSubtitles),
            offsetMenuItem(.subtitles, burnsSubtitles: burnsSubtitles),
        ]
    }
}
