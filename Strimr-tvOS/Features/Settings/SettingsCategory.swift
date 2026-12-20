import Foundation

enum SettingsCategory: String, CaseIterable, Identifiable {
    case parental, accounts, profiles, playback, player, audio, subtitles, appearance, home, tabsLibraries
    case accountPreferences, integrations, privacy, about

    /// Restricted Plex profiles and child profiles cannot manage accounts nor profiles; only a child profile has its
    /// parental controls here.
    static func visible(canManageAccounts: Bool, isChildProfile: Bool = false) -> [SettingsCategory] {
        allCases.filter { category in
            switch category {
            case .parental: isChildProfile
            case .accounts, .profiles: canManageAccounts
            default: true
            }
        }
    }

    static let groups: [[SettingsCategory]] = [
        [.parental, .accounts, .profiles],
        [.playback, .player, .audio, .subtitles],
        [.appearance, .home, .tabsLibraries],
        [.accountPreferences, .integrations],
        [.privacy, .about],
    ]

    var id: String {
        rawValue
    }

    var title: LocalizedStringResource {
        switch self {
        case .parental: "parental.section.title"
        case .accounts: "settings.accounts.title"
        case .profiles: "profiles.title"
        case .playback: "settings.playback.title"
        case .player: "settings.player.title"
        case .audio: "settings.playback.audio.title"
        case .subtitles: "settings.playback.subtitles.title"
        case .accountPreferences: "settings.accountPreferences.title"
        case .appearance: "settings.appearance.title"
        case .home: "tabs.home"
        case .tabsLibraries: "settings.tabsLibraries.title"
        case .integrations: "settings.integrations.title"
        case .privacy: "settings.privacy.title"
        case .about: "settings.about.title"
        }
    }

    var symbol: String {
        switch self {
        case .parental: "figure.and.child.holdinghands"
        case .accounts: "server.rack"
        case .profiles: "person.crop.circle"
        case .playback: "play.rectangle"
        case .player: "slider.horizontal.below.rectangle"
        case .audio: "speaker.wave.2"
        case .subtitles: "captions.bubble"
        case .accountPreferences: "person.text.rectangle"
        case .appearance: "paintbrush"
        case .home: "house"
        case .tabsLibraries: "rectangle.grid.2x2"
        case .integrations: "square.stack.3d.up"
        case .privacy: "hand.raised"
        case .about: "info.circle"
        }
    }
}
