import Foundation

/// What a trailer or bonus video is. Plex and Jellyfin use the same names, capitalized differently.
enum ExtraKind: String, Codable, CaseIterable {
    case trailer
    case behindTheScenes
    case deletedScene
    case featurette
    case interview
    case scene
    case short

    init?(serverName: String?) {
        guard let serverName,
              let kind = Self.allCases.first(where: { $0.rawValue.lowercased() == serverName.lowercased() })
        else { return nil }
        self = kind
    }

    var title: String {
        switch self {
        case .trailer: String(localized: "media.extra.trailer")
        case .behindTheScenes: String(localized: "media.extra.behindTheScenes")
        case .deletedScene: String(localized: "media.extra.deletedScene")
        case .featurette: String(localized: "media.extra.featurette")
        case .interview: String(localized: "media.extra.interview")
        case .scene: String(localized: "media.extra.scene")
        case .short: String(localized: "media.extra.short")
        }
    }
}
