import SwiftUI

/// Edits the restrictions of a local profile. Opened only after the parental PIN was entered or defined.
struct ParentalControlsEditorView: View {
    @Environment(SessionManager.self) private var sessionManager
    @Environment(\.dismiss) private var dismiss

    let profileID: String

    @State private var isChild = false
    @State private var controls = ParentalControls()
    @State private var libraryGroups: [ParentalLibraryGroup] = []
    @State private var isLoadingLibraries = false
    @State private var hasLoaded = false

    private var canSave: Bool {
        !isChild || controls.restrictsContent
    }

    private var profile: LocalProfile? {
        sessionManager.profileStore.profile(id: profileID, accounts: sessionManager.accounts)?.localProfile
    }

    var body: some View {
        Form {
            Section {
                Toggle("parental.toggle", isOn: $isChild)
            } footer: {
                Text("parental.toggle.footer")
            }

            if isChild {
                librariesSection
                ageSection
                Section {
                    Toggle("parental.liveTV", isOn: $controls.allowsLiveTV)
                }
                Section {
                    Text("parental.sharedHistory")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                #if os(tvOS)
                    Button("parental.save", action: save)
                        .disabled(!canSave)
                #endif
            } footer: {
                if !canSave {
                    Text("parental.validation.noRestriction")
                }
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("common.actions.cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("parental.save", action: save)
                    .disabled(!canSave)
            }
        }
        #endif
        .taskModalTitle(verbatim: String(localized: "parental.section.title"))
        .onAppear(perform: loadDraft)
        .task { await loadLibraries() }
    }

    private var librariesSection: some View {
        Section {
            Toggle("parental.libraries.all", isOn: allLibrariesBinding)
            if controls.libraries != .all {
                if isLoadingLibraries, libraryGroups.isEmpty {
                    ProgressView()
                } else if libraryGroups.isEmpty {
                    Text("parental.libraries.empty")
                        .foregroundStyle(.secondary)
                }
                ForEach(libraryGroups) { group in
                    ForEach(group.libraries, id: \.identity) { library in
                        Toggle(isOn: libraryBinding(library.identity)) {
                            LibrarySettingsLabel(
                                title: library.title,
                                subtitle: libraryGroups.count > 1 ? group.serverName : nil,
                            )
                        }
                    }
                }
            }
        } header: {
            Text("parental.libraries.title")
        } footer: {
            if controls.libraries != .all {
                Text("parental.libraries.footer")
            }
        }
    }

    private var ageSection: some View {
        Section {
            Picker("parental.maxAge.title", selection: $controls.maxAge) {
                Text("parental.maxAge.none").tag(Int?.none)
                ForEach(ParentalControls.ageOptions, id: \.self) { age in
                    Text("parental.maxAge.value \(age)").tag(Int?.some(age))
                }
            }
            if controls.maxAge != nil {
                Toggle("parental.unrated", isOn: $controls.allowsUnrated)
            }
        } footer: {
            if controls.maxAge != nil {
                Text("parental.unrated.footer")
            }
        }
    }

    private var allLibrariesBinding: Binding<Bool> {
        Binding(
            get: { controls.libraries == .all },
            set: { controls.libraries = $0 ? .all : .only([]) },
        )
    }

    private func libraryBinding(_ identity: LibraryIdentity) -> Binding<Bool> {
        Binding(
            get: {
                guard case let .only(allowed) = controls.libraries else { return true }
                return allowed.contains(identity)
            },
            set: { isOn in
                guard case var .only(allowed) = controls.libraries else { return }
                if isOn {
                    allowed.insert(identity)
                } else {
                    allowed.remove(identity)
                }
                controls.libraries = .only(allowed)
            },
        )
    }

    private func loadDraft() {
        guard !hasLoaded else { return }
        hasLoaded = true
        isChild = profile?.parentalControls != nil
        controls = profile?.parentalControls ?? ParentalControls()
    }

    private func loadLibraries() async {
        isLoadingLibraries = true
        defer { isLoadingLibraries = false }
        guard let groups = await sessionManager.parentalLibraryGroups(profileID: profileID) else { return }
        libraryGroups = groups
    }

    private func save() {
        sessionManager.setParentalControls(isChild ? controls : nil, profileID: profileID)
        dismiss()
    }
}
