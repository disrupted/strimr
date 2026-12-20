import Foundation
import Observation

/// Borrows a connection of another profile. A Plex Home user gets its own token through `/switch`; a Jellyfin
/// connection is copied, so both profiles share that Jellyfin user. Jellyfin accounts no profile uses are linked as is.
@MainActor
@Observable
final class BorrowConnectionModel {
    enum Outcome {
        case linked
        /// Everything keyed by the Jellyfin user is shared: watch state, downloads, offline journal, cache.
        case confirmSharedUser
        case needsPlexPIN
        case failed
    }

    let profileID: String
    private let sessionManager: SessionManager
    private(set) var unlockedProfileIDs: Set<String> = []
    private(set) var isBorrowing = false
    var errorMessage: String?

    init(profileID: String, sessionManager: SessionManager) {
        self.profileID = profileID
        self.sessionManager = sessionManager
    }

    var candidates: [ProfileStore.BorrowableConnection] {
        guard let profile = sessionManager.profileStore.profile(id: profileID, accounts: sessionManager.accounts)
        else { return [] }
        return sessionManager.profileStore.borrowableConnections(for: profile, accounts: sessionManager.accounts)
    }

    var sourceProfiles: [StrimrProfile] {
        var seen = Set<String>()
        return candidates.compactMap(\.sourceProfile).filter { seen.insert($0.id).inserted }
    }

    var unusedAccounts: [ProfileStore.BorrowableConnection] {
        candidates.filter { $0.sourceProfile == nil }
    }

    func candidates(of source: StrimrProfile) -> [ProfileStore.BorrowableConnection] {
        candidates.filter { $0.sourceProfile?.id == source.id }
    }

    /// The profile's PIN must be entered before its connections are offered.
    func lockedProfile(_ source: StrimrProfile) -> LocalProfile? {
        guard let local = source.localProfile, local.pin != nil, !unlockedProfileIDs.contains(local.id) else {
            return nil
        }
        return local
    }

    func unlock(_ local: LocalProfile, pin: String) -> Bool {
        guard local.pin?.verify(pin) == true else { return false }
        unlockedProfileIDs.insert(local.id)
        errorMessage = nil
        return true
    }

    func accountTitle(_ candidate: ProfileStore.BorrowableConnection) -> String {
        sessionManager.connectionTitle(ProfileLink(
            profileID: profileID,
            accountID: candidate.accountID,
            user: candidate.user,
        ))
    }

    func userName(_ candidate: ProfileStore.BorrowableConnection) -> String {
        sessionManager.connectionSubtitle(ProfileLink(
            profileID: profileID,
            accountID: candidate.accountID,
            user: candidate.user,
        ))
    }

    func borrow(_ candidate: ProfileStore.BorrowableConnection) async -> Outcome {
        errorMessage = nil
        guard candidate.sourceProfile != nil else {
            link(candidate)
            return .linked
        }
        switch candidate.user {
        case .jellyfin:
            return .confirmSharedUser
        case let .plexHome(uuid):
            let isProtected = sessionManager.profileStore.plexHomeUsers(accountID: candidate.accountID)
                .first { $0.uuid == uuid }?.protected ?? false
            return isProtected ? .needsPlexPIN : await borrowPlex(candidate, pin: nil)
        }
    }

    /// Plex checks the PIN itself; a wrong one comes back as `errorMessage`.
    func borrowPlex(_ candidate: ProfileStore.BorrowableConnection, pin: String?) async -> Outcome {
        guard case let .plexHome(uuid) = candidate.user else { return .failed }
        isBorrowing = true
        defer { isBorrowing = false }
        do {
            _ = try await sessionManager.switchPlexHomeUser(accountID: candidate.accountID, userUUID: uuid, pin: pin)
            link(candidate)
            return .linked
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return .failed }
            if !error.isTransportFailure, !error.isAuthenticationFailure {
                ErrorReporter.capture(error)
            }
            errorMessage = String(localized: "auth.profile.error.switchFailed")
            return .failed
        }
    }

    func link(_ candidate: ProfileStore.BorrowableConnection) {
        sessionManager.addLink(ProfileLink(profileID: profileID, accountID: candidate.accountID, user: candidate.user))
    }
}
