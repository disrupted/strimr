import Foundation

extension SessionManager {
    func connectionTitle(_ link: ProfileLink) -> String {
        switch accountStore.account(id: link.accountID) {
        case let .plex(account):
            "Plex · \(account.displayName)"
        case let .jellyfin(account):
            account.connection.serverName
        case nil:
            link.accountID
        }
    }

    func connectionSubtitle(_ link: ProfileLink) -> String {
        switch link.user {
        case let .plexHome(uuid):
            profileStore.plexHomeUsers(accountID: link.accountID).first { $0.uuid == uuid }?.displayName ?? uuid
        case .jellyfin:
            accountStore.account(id: link.accountID)?.displayName ?? ""
        }
    }

    func plexAccountIDs(of profile: StrimrProfile) -> [String] {
        links(for: profile).map(\.accountID).filter { accountStore.account(id: $0)?.provider == .plex }
    }
}
