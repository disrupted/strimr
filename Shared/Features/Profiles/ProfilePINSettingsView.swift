import SwiftUI

/// Edits a local profile's PIN only when explicitly opened from its settings.
struct ProfilePINSettingsView: View {
    @Environment(SessionManager.self) private var sessionManager
    @Environment(\.dismiss) private var dismiss
    let profileID: String

    private var profile: LocalProfile? {
        sessionManager.profileStore.profile(id: profileID, accounts: sessionManager.accounts)?.localProfile
    }

    var body: some View {
        PINPrompt(
            title: String(localized: profile?.pin == nil ? "profiles.pin.define" : "profiles.pin.edit"),
            message: String(localized: "profiles.pin.set"),
            purpose: .define(save),
            onCancel: { dismiss() },
        ) {
            if profile?.pin != nil {
                Button("profiles.pin.remove", role: .destructive, action: removePIN)
                    .actionButtonStyle(.secondary)
            }
        }
    }

    private func save(_ pin: String) -> String? {
        guard var updated = profile else { return nil }
        updated.pin = LocalProfilePIN(pin: pin)
        sessionManager.profileStore.updateLocalProfile(updated)
        dismiss()
        return nil
    }

    private func removePIN() {
        guard var updated = profile else { return }
        updated.pin = nil
        sessionManager.profileStore.updateLocalProfile(updated)
        dismiss()
    }
}
