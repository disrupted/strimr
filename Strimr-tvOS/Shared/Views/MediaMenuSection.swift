import UIKit

/// The groups of a media menu, in the order they are shown.
enum MediaMenuSection: CaseIterable {
    case play
    case personal
    case open
    case tracks
    case manage

    static func menu(_ sections: [MediaMenuSection: [UIMenuElement]]) -> [UIMenuElement] {
        allCases.compactMap { section in
            guard let children = sections[section], !children.isEmpty else { return nil }
            return UIMenu(options: .displayInline, children: children)
        }
    }
}

extension MediaCardMenuEntry {
    var section: MediaMenuSection {
        switch self {
        case .action(.showDetails), .action(.play), .action(.resume), .action(.playFromStart): .play
        case .action(.goToSeries), .action(.goToSeason): .open
        case .action(.manage): .manage
        case .action, .watchlist: .personal
        }
    }
}
