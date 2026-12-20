import Foundation

struct ParentalLibraryGroup: Identifiable {
    let id: ServerIdentity
    let serverName: String
    let libraries: [Library]
}

extension SessionManager {
    /// Only connected servers can list their libraries, so these are the servers both the active profile and the
    /// edited one reach. Nil when the loading was cancelled.
    func parentalLibraryGroups(profileID: String) async -> [ParentalLibraryGroup]? {
        guard let edited = profileStore.profile(id: profileID, accounts: accounts) else { return [] }
        let accountIDs = Set(links(for: edited).map(\.accountID))
        var groups: [ParentalLibraryGroup] = []
        for session in registry.activeSessions where accountIDs.contains(session.accountID) {
            guard let services = session.services else { continue }
            do {
                let libraries = try await services.unrestrictedLibraries()
                guard !libraries.isEmpty else { continue }
                groups.append(ParentalLibraryGroup(
                    id: session.identity,
                    serverName: session.name,
                    libraries: libraries,
                ))
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return nil }
                ErrorReporter.capture(error)
            }
        }
        return groups
    }
}

extension MediaServices {
    /// Every library of the server, also while a child profile restricts them.
    func unrestrictedLibraries() async throws -> [Library] {
        if let parental = library as? ParentalLibraryService {
            return try await parental.base.libraries()
        }
        return try await library.libraries()
    }
}
