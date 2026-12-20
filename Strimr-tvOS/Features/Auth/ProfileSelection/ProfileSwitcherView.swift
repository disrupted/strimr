import SwiftUI

@MainActor
struct ProfileSwitcherView: View {
    @State private var viewModel: ProfileSwitcherViewModel
    @State private var isShowingProfiles = false
    @FocusState private var focusedUserID: String?
    @Namespace private var namespace
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(SessionManager.self) private var sessionManager
    @Environment(ServerRegistry.self) private var registry
    @Environment(SeerrStore.self) private var seerrStore
    @Environment(LibraryStore.self) private var libraryStore
    @Environment(ExploreSourceRegistry.self) private var exploreRegistry

    init(viewModel: ProfileSwitcherViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ZStack {
            ProfilePickerBackground(tint: viewModel.tint)

            if let entering = viewModel.enteringChoice {
                ProfileEntranceView(choice: entering, namespace: namespace)
            } else if let pinChoice = viewModel.pinChoice {
                pinStage(for: pinChoice)
            } else {
                picker
            }
        }
        .animation(ProfilePickerMetrics.entranceAnimation, value: viewModel.enteringID)
        .animation(ProfilePickerMetrics.entranceAnimation, value: viewModel.pinChoice)
        .parentalExitGate(viewModel)
        .environment(\.colorScheme, .dark)
        .task { await viewModel.load() }
        .onChange(of: viewModel.preferredProfileID, initial: true) { _, _ in
            viewModel.choosePreferredProfile()
        }
        .uiKitPresentation(isPresented: $isShowingProfiles, onDismiss: viewModel.refreshChoices) { environment in
            SettingsPanel.make(SettingsPages.profiles(settingsContext(environment)))
        }
        .uiKitPresentation(item: $viewModel.profileNeedingConnection) { _ in
            viewModel.refreshChoices()
        } make: { profile, environment in
            SettingsPanel.make(SettingsPages.profile(
                profile.id,
                context: settingsContext(environment),
                startsWithNewConnection: true,
            ))
        }
        .onChange(of: focusedUserID) { _, id in
            if let id {
                viewModel.highlightedID = id
            }
        }
        .onChange(of: viewModel.choices, initial: true) { _, choices in
            guard focusedUserID == nil else { return }
            focusedUserID = (choices.first(where: \.isActive) ?? choices.first)?.id
        }
        .onChange(of: viewModel.pinChoice) { _, choice in
            if choice == nil {
                focusedUserID = viewModel.highlightedID
            }
        }
    }

    private func settingsContext(_ environment: EnvironmentValues) -> SettingsContext {
        SettingsContext(
            environment: environment,
            settingsManager: settingsManager,
            sessionManager: sessionManager,
            registry: registry,
            seerrStore: seerrStore,
            libraryStore: libraryStore,
            exploreRegistry: exploreRegistry,
        )
    }

    private var picker: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 72) {
                    Text("auth.profile.header.title")
                        .font(.heroTitle)
                        .foregroundStyle(.textPrimary)

                    if let error = viewModel.errorMessage {
                        errorBanner(error)
                    }

                    profiles
                }
                .padding(80)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollClipDisabled()
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 24) {
                if viewModel.canManageProfiles {
                    Button("profiles.manage", systemImage: "pencil") { isShowingProfiles = true }
                }
                if viewModel.canCancel {
                    Button("common.actions.cancel") { viewModel.cancel() }
                }
            }
            .padding(48)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .focusSection()
        }
        .transition(.opacity)
    }

    @ViewBuilder
    private var profiles: some View {
        if viewModel.choices.isEmpty {
            if viewModel.isLoading {
                ProgressView("auth.profile.loading")
            } else {
                Text("auth.profile.empty")
                    .foregroundStyle(.textSecondary)
            }
        } else {
            CenteredFlowLayout(spacing: ProfilePickerMetrics.itemSpacing, lineSpacing: 56) {
                ForEach(viewModel.choices) { choice in
                    profileButton(for: choice)
                }
            }
            .focusSection()
        }
    }

    private func profileButton(for choice: ProfileChoice) -> some View {
        let isFocused = focusedUserID == choice.id
        return Button {
            viewModel.choose(choice)
        } label: {
            VStack(spacing: 28) {
                // No matched flight to the other stages: the system focus effect would not move with the avatar.
                ProfileAvatarView(
                    choice: choice,
                    isSwitching: viewModel.switchingID == choice.id,
                )
                .hoverEffect(.highlight)
                HStack(spacing: 12) {
                    if choice.isChild {
                        Text(Image(systemName: "figure.child"))
                            .accessibilityLabel(Text("parental.badge"))
                    }
                    Text(choice.name)
                        .font(.rowTitle)
                        .lineLimit(1)
                    if choice.requiresPIN {
                        Text(Image(systemName: "lock.fill"))
                    }
                }
                .font(.callout)
                .foregroundStyle(isFocused ? .textPrimary : .textSecondary)
                .frame(maxWidth: ProfilePickerMetrics.avatarSize * 1.2)
            }
        }
        .buttonStyle(.borderless)
        .buttonBorderShape(.circle)
        .focused($focusedUserID, equals: choice.id)
    }

    private func pinStage(for choice: ProfileChoice) -> some View {
        PINEntryPad(
            title: choice.name,
            message: viewModel.errorMessage ?? String(localized: "auth.profile.pin.prompt \(choice.name)"),
            pinCount: viewModel.pin.count,
            rejectedCount: viewModel.rejectedPINCount,
            isDisabled: viewModel.switchingID != nil,
            onDigit: viewModel.appendPINDigit,
            onDelete: viewModel.deletePINDigit,
        ) {
            ProfileAvatarView(
                choice: choice,
                size: ProfilePickerMetrics.entranceAvatarSize,
                isSwitching: viewModel.switchingID == choice.id,
                showsBadges: false,
                namespace: namespace,
            )
        } footer: {
            EmptyView()
        }
        .onExitCommand(perform: viewModel.cancelPIN)
        .transition(.opacity)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 32) {
            Text(message)
                .foregroundStyle(.textPrimary)
            Button("common.actions.retry", systemImage: "arrow.clockwise") {
                Task { await viewModel.load() }
            }
        }
        .padding(28)
        .glassSurface(in: RoundedRectangle(cornerRadius: LayoutMetrics.overlayCornerRadius, style: .continuous))
        .focusSection()
    }
}
