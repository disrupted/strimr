import SwiftUI

struct BorrowConnectionView: View {
    let onDone: () -> Void

    @State private var model: BorrowConnectionModel
    @State private var unlockingProfile: LocalProfile?
    @State private var pendingJellyfin: ProfileStore.BorrowableConnection?
    @State private var pendingPlexPIN: ProfileStore.BorrowableConnection?

    init(profileID: String, sessionManager: SessionManager, onDone: @escaping () -> Void) {
        _model = State(initialValue: BorrowConnectionModel(profileID: profileID, sessionManager: sessionManager))
        self.onDone = onDone
    }

    var body: some View {
        List {
            if let errorMessage = model.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
            if model.candidates.isEmpty {
                Text("profiles.borrow.empty")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.sourceProfiles) { source in
                Section(source.name) {
                    if let local = model.lockedProfile(source) {
                        Button("profiles.borrow.unlock") { unlockingProfile = local }
                    } else {
                        ForEach(model.candidates(of: source)) { candidate in
                            candidateButton(candidate)
                        }
                    }
                }
            }
            if !model.unusedAccounts.isEmpty {
                Section("profiles.borrow.unusedAccounts") {
                    ForEach(model.unusedAccounts) { candidate in
                        candidateButton(candidate)
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
        .taskModalTitle("profiles.addConnection.borrow")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("common.actions.cancel", action: onDone)
            }
        }
        .taskPresentation(item: $unlockingProfile) { local in
            PINPrompt(
                title: String(localized: "auth.profile.pin.title"),
                message: String(localized: "auth.profile.pin.prompt \(local.name)"),
                purpose: .verify { pin in
                    guard model.unlock(local, pin: pin) else { return false }
                    unlockingProfile = nil
                    return true
                },
                onCancel: { unlockingProfile = nil },
            )
        }
        .taskPresentation(item: $pendingPlexPIN) { candidate in
            PINPrompt(
                title: String(localized: "auth.profile.pin.title"),
                message: String(localized: "auth.profile.pin.prompt \(model.userName(candidate))"),
                purpose: .verify { pin in
                    pendingPlexPIN = nil
                    Task { await finish(model.borrowPlex(candidate, pin: pin), candidate) }
                    return true
                },
                onCancel: { pendingPlexPIN = nil },
            )
        }
        .alert(
            "profiles.borrow.confirm",
            isPresented: Binding(get: { pendingJellyfin != nil }, set: {
                if !$0 {
                    pendingJellyfin = nil
                }
            }),
            presenting: pendingJellyfin,
        ) { candidate in
            Button("profiles.borrow.confirm.action") {
                model.link(candidate)
                onDone()
            }
            Button("common.actions.cancel", role: .cancel) {}
        } message: { candidate in
            Text("profiles.borrow.sharedUserWarning \(model.userName(candidate))")
        }
    }

    private func candidateButton(_ candidate: ProfileStore.BorrowableConnection) -> some View {
        Button {
            Task { await finish(model.borrow(candidate), candidate) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.accountTitle(candidate))
                Text(model.userName(candidate))
                    .font(.cardMetadata)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(model.isBorrowing)
    }

    private func finish(_ outcome: BorrowConnectionModel.Outcome, _ candidate: ProfileStore.BorrowableConnection) {
        switch outcome {
        case .linked: onDone()
        case .confirmSharedUser: pendingJellyfin = candidate
        case .needsPlexPIN: pendingPlexPIN = candidate
        case .failed: break
        }
    }
}
