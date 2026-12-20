import SwiftUI

/// Profiles of the app: local profiles and Plex Home users, with the option to ask for the profile at launch.
struct ProfilesSettingsView: View {
    @Environment(SessionManager.self) private var sessionManager
    @State private var isCreatingProfile = false
    @State private var createdProfileID: String?
    @State private var isChangingParentalPIN = false

    var body: some View {
        List {
            Section {
                ForEach(sessionManager.profiles) { profile in
                    NavigationLink {
                        ProfileDetailView(profileID: profile.id)
                    } label: {
                        ProfileRow(profile: profile, isActive: profile.id == sessionManager.activeProfile?.id)
                    }
                }
            }

            Section {
                Button { isCreatingProfile = true } label: {
                    Label("profiles.create", systemImage: "plus.circle")
                }
                .foregroundStyle(.primary)
            }

            if sessionManager.profiles.count > 1 {
                Section {
                    Toggle("profiles.askOnLaunch", isOn: Binding(
                        get: { sessionManager.profileStore.asksProfileOnLaunch },
                        set: { sessionManager.setAsksProfileOnLaunch($0) },
                    ))
                } footer: {
                    Text("profiles.askOnLaunch.footer")
                }
            }

            if sessionManager.parentalPINStore.hasPIN {
                Section {
                    Button("parental.pin.change") { isChangingParentalPIN = true }
                        .foregroundStyle(.primary)
                }
            }
        }
        .taskModalTitle("profiles.title")
        .taskPresentation(isPresented: $isChangingParentalPIN) {
            ParentalPINChangeView { isChangingParentalPIN = false }
        }
        .taskPresentation(isPresented: $isCreatingProfile, style: .compactModal) {
            CreateLocalProfileView(
                onCreate: { profile in
                    isCreatingProfile = false
                    createdProfileID = profile.id
                },
                onCancel: { isCreatingProfile = false },
            )
        }
        .navigationDestination(item: $createdProfileID) { profileID in
            // A new local profile goes straight to "Add a connection": without one it cannot be activated.
            ProfileDetailView(profileID: profileID, startsWithNewConnection: true)
        }
    }
}

/// Name and optional PIN of a new local profile.
struct CreateLocalProfileView: View {
    @Environment(SessionManager.self) private var sessionManager
    let onCreate: (LocalProfile) -> Void
    let onCancel: () -> Void
    @State private var name = ""
    @State private var pin = ""
    @State private var isEnteringPIN = false

    var body: some View {
        TaskModalNavigationView {
            form
        }
        .taskPresentation(isPresented: $isEnteringPIN) {
            PINPrompt(
                title: String(localized: "profiles.pin.define"),
                message: String(localized: "profiles.pin.set"),
                purpose: .define { entered in
                    pin = entered
                    isEnteringPIN = false
                    return nil
                },
                onCancel: { isEnteringPIN = false },
            ) {
                if !pin.isEmpty {
                    Button("profiles.pin.remove", role: .destructive) {
                        pin = ""
                        isEnteringPIN = false
                    }
                    .actionButtonStyle(.secondary)
                }
            }
        }
    }

    private var pinRow: some View {
        Button { isEnteringPIN = true } label: {
            HStack {
                Text("profiles.pin.optional")
                Spacer()
                Text(pin.isEmpty ? "profiles.pin.disabled" : "profiles.pin.enabled")
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }

    private var form: some View {
        Form {
            TextField("profiles.name", text: $name)
            pinRow
        }
        .navigationTitle("profiles.create")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("common.actions.cancel", action: onCancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("common.actions.continue", action: create)
                    .disabled(isNameEmpty)
            }
        }
    }

    private var isNameEmpty: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func create() {
        onCreate(sessionManager.createLocalProfile(name: name, pin: pin))
    }
}

struct ProfileRow: View {
    let profile: StrimrProfile
    let isActive: Bool

    var body: some View {
        HStack(spacing: 12) {
            avatar
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: MediaArtworkMetrics.compactCornerRadius, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                Text(profile.isLocal ? "profiles.kind.local" : "profiles.kind.plexHome")
                    .font(.cardMetadata)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isActive {
                Image(systemName: "checkmark")
                    .foregroundStyle(.selectionAccent)
            }
        }
    }

    @ViewBuilder
    private var avatar: some View {
        switch profile {
        case let .local(local):
            ProfileInitialsAvatar(
                initials: ProfileChoice.initials(for: local.name),
                tint: ProfileTint.color(for: local.id),
            )
        case let .plexHome(home):
            AsyncImage(url: home.user.thumb) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "person.crop.square.fill")
                    .resizable()
                    .foregroundStyle(.secondary)
            }
        }
    }
}
