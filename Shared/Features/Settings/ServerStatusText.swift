import SwiftUI

/// Status of a server, with the relay and custom address hints of a Plex server.
struct ServerStatusText: View {
    let session: ServerSession
    let connectionKind: PlexConnectionKind?

    var body: some View {
        Text(Self.title(session, connectionKind: connectionKind))
            .foregroundStyle(Self.color(session, connectionKind: connectionKind))
    }

    static func title(_ session: ServerSession, connectionKind: PlexConnectionKind?) -> LocalizedStringResource {
        guard session.isEnabled else { return "settings.accounts.status.disabled" }
        switch session.status {
        case .connecting:
            return "settings.accounts.status.connecting"
        case .ready:
            return connectionKind == .relay ? "settings.accounts.status.readyRelay" : "settings.accounts.status.ready"
        case .unreachable:
            return session.identity.provider == .plex
                ? "settings.accounts.status.unreachableSetAddress"
                : "settings.accounts.status.unreachable"
        case .needsReauthentication:
            return "settings.accounts.status.needsReauthentication"
        }
    }

    static func color(_ session: ServerSession, connectionKind: PlexConnectionKind?) -> Color {
        guard session.isEnabled else { return .secondary }
        switch session.status {
        case .ready:
            return connectionKind == .relay ? .orange : .green
        case .connecting:
            return .secondary
        case .unreachable, .needsReauthentication:
            return .orange
        }
    }
}

extension PlexConnectionKind {
    var title: LocalizedStringResource {
        switch self {
        case .local:
            "settings.server.connection.local"
        case .remote:
            "settings.server.connection.remote"
        case .relay:
            "settings.server.connection.relay"
        case .custom:
            "settings.server.connection.custom"
        }
    }
}
