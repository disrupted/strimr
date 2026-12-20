import SwiftUI

/// Signs in again to an account whose token was revoked; only its servers are reloaded.
struct ReconnectAccountView: View {
    @Environment(SessionManager.self) private var sessionManager
    let account: MediaAccount
    let onDone: () -> Void

    var body: some View {
        Group {
            switch account {
            case .plex:
                SignInView(viewModel: SignInViewModel(onToken: { token in
                    let addition = try await sessionManager.addPlexAccount(token: token)
                    sessionManager.registry.reload(accountID: addition.account.id)
                    onDone()
                }))
            case let .jellyfin(jellyfin):
                JellyfinAuthenticationView(viewModel: JellyfinAuthenticationViewModel(
                    serverURL: jellyfin.connection.baseURL.absoluteString,
                ) { session, connection in
                    try sessionManager.addJellyfinAccount(authenticatedSession: session, connection: connection)
                    sessionManager.registry.reload(accountID: account.id)
                    onDone()
                })
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("common.actions.cancel", action: onDone)
            }
        }
    }
}
