import SwiftUI
#if os(iOS)
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

@MainActor
struct TrackerSettingsView: View {
    @Environment(LibraryStore.self) private var libraryStore

    let service: TrackerService
    @State private var connection: TrackerConnectionViewModel
    @State private var isCodeCopied = false

    private let coordinator = TrackerCoordinator.shared

    init(service: TrackerService) {
        self.service = service
        _connection = State(initialValue: TrackerConnectionViewModel(
            service: service,
            coordinator: TrackerCoordinator.shared,
        ))
    }

    private var state: TrackerAccountState {
        coordinator.state(for: service)
    }

    var body: some View {
        content
            .onDisappear { connection.cancel() }
    }

    private var content: some View {
        List { sections }
            .insetListStyle()
            .navigationTitle(service.displayName)
    }

    @ViewBuilder
    private var sections: some View {
        if state.isConnected {
            accountSection
            librariesSection
        } else {
            connectSection
        }
    }

    // MARK: - Connecting

    private var connectSection: some View {
        Section {
            Text("integrations.trackers.description \(service.displayName)")
                .foregroundStyle(.secondary)

            if state.settings.needsReconnect {
                Label("integrations.trackers.reconnectNeeded", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }

            connectionContent

            websiteLink
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("integrations.trackers.footer \(service.displayName)")
                Text("trackers.settings.sendRatings.footer")
            }
        }
    }

    @ViewBuilder
    private var connectionContent: some View {
        switch connection.state {
        case .idle, .connected:
            connectButton("integrations.trackers.connect")
        case .requestingCode, .finishing:
            ProgressView()
        case let .waiting(code):
            codeView(code)
            Button("common.actions.cancel", role: .cancel) {
                connection.cancel()
            }
        case let .failed(message):
            Label {
                Text(message)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .foregroundStyle(.red)
            connectButton("integrations.trackers.connect.retry")
        }
    }

    private func connectButton(_ title: LocalizedStringKey) -> some View {
        Button(title) {
            connection.start()
        }
    }

    private func codeView(_ code: TrackerDeviceCode) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("integrations.trackers.connect.instructions")
                .foregroundStyle(.secondary)

            HStack(alignment: .center, spacing: 24) {
                if let image = QRCodeImage.make(code.scanURL.absoluteString) {
                    image
                        .resizable()
                        .interpolation(.none)
                        .frame(width: Self.qrCodeSize, height: Self.qrCodeSize)
                        .clipShape(RoundedRectangle(cornerRadius: LayoutMetrics.cardCornerRadius, style: .continuous))
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(code.userCode)
                        .font(.heroTitle)
                        .monospaced()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(code.verificationURL.absoluteString)
                        .font(.facts)
                        .foregroundStyle(.secondary)
                    // Without a borderless style, a list row fires all of its buttons on any tap.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) {
                            codeActions(code)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            codeActions(code)
                        }
                    }
                    .buttonStyle(.borderless)
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("integrations.trackers.connect.waiting")
                            .font(.facts)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func codeActions(_ code: TrackerDeviceCode) -> some View {
        Link("integrations.trackers.connect.open", destination: code.scanURL)
        copyButton(code)
    }

    private func copyButton(_ code: TrackerDeviceCode) -> some View {
        Button {
            Self.copyToPasteboard(code.userCode)
            isCodeCopied = true
        } label: {
            if isCodeCopied {
                Label("integrations.trackers.connect.copied", systemImage: "checkmark")
            } else {
                Label("integrations.trackers.connect.copy", systemImage: "doc.on.doc")
            }
        }
        .task(id: isCodeCopied) {
            guard isCodeCopied else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled {
                isCodeCopied = false
            }
        }
    }

    private static func copyToPasteboard(_ text: String) {
        #if os(iOS)
            UIPasteboard.general.string = text
        #elseif os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    private static let qrCodeSize: CGFloat = 140

    private var websiteLink: some View {
        Link(service.displayName, destination: service.websiteURL)
            .foregroundStyle(.secondary)
    }

    // MARK: - Connected

    private var accountSection: some View {
        Section {
            if let username = state.settings.username {
                Text("integrations.trackers.connectedAs \(username)")
            } else {
                Text("integrations.trackers.connected")
            }

            if let issue = state.issue {
                Label(issue.message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }

            Toggle("integrations.trackers.sync", isOn: Binding(
                get: { state.settings.isEnabled },
                set: { coordinator.setEnabled($0, for: service) },
            ))

            Toggle("trackers.settings.sendRatings", isOn: Binding(
                get: { state.settings.sendsRatings },
                set: { coordinator.setSendsRatings($0, for: service) },
            ))
            .disabled(!state.settings.isEnabled)

            websiteLink

            Button("integrations.trackers.disconnect", role: .destructive) {
                Task { await coordinator.disconnect(service) }
            }
        } footer: {
            Text("integrations.trackers.footer \(service.displayName)")
        }
    }

    private var librariesSection: some View {
        Section {
            ForEach(libraryStore.libraries, id: \.identity) { library in
                Toggle(isOn: libraryBinding(library)) {
                    LibrarySettingsLabel(
                        title: library.title,
                        subtitle: libraryStore.showsServerNames ? libraryStore.serverName(for: library) : nil,
                    )
                }
            }
        } header: {
            Text("integrations.trackers.libraries")
        } footer: {
            Text("integrations.trackers.libraries.footer \(service.displayName)")
        }
        .task {
            try? await libraryStore.loadLibraries()
        }
    }

    private func libraryBinding(_ library: Library) -> Binding<Bool> {
        let key = TrackerCoordinator.libraryKey(server: library.server, libraryID: library.id)
        return Binding(
            get: { !state.settings.excludedLibraries.contains(key) },
            set: { coordinator.setLibrary(key, isExcluded: !$0, for: service) },
        )
    }
}

private extension TrackerIssue {
    var message: LocalizedStringKey {
        switch self {
        case .accountLimit: "integrations.trackers.issue.accountLimit"
        case .accountLocked: "integrations.trackers.issue.accountLocked"
        }
    }
}
