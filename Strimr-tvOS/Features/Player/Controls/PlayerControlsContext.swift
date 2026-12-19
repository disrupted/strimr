import SwiftUI

struct PlayerControlBadge: Identifiable {
    var id: String
    var title: String
    var systemImage: String?

    static func playback(resolution: String?, format: PlayerVideoFormatBadge?) -> [PlayerControlBadge] {
        var badges: [PlayerControlBadge] = []
        if let resolution {
            badges.append(PlayerControlBadge(id: "resolution", title: resolution))
        }
        if let format {
            badges.append(PlayerControlBadge(id: format.id, title: format.title, systemImage: "sparkles"))
        }
        return badges
    }
}

/// Room the controls take over the video, so subtitles, messages and statistics stay clear of them.
enum PlayerControlsMetrics {
    static let subtitleInset: CGFloat = 340
    /// With the tabs open.
    static let expandedSubtitleInset: CGFloat = 560
    static let feedbackBottomInset: CGFloat = 340
    static let statisticsTopInset: CGFloat = 110
    static let adjustmentBarBottomInset: CGFloat = 340
}
