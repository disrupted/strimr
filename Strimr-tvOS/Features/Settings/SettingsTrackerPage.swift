import SwiftUI
import UIKit

extension SettingsPages {
    static func tracker(_ service: TrackerService, context: SettingsContext) -> UIViewController {
        let coordinator = TrackerCoordinator.shared
        let connection = TrackerConnectionViewModel(service: service, coordinator: coordinator)
        let libraryStore = context.libraryStore
        let controller = SettingsPageController(title: service.displayName) {
            try? await libraryStore.loadLibraries()
        } content: { _ in
            let state = coordinator.state(for: service)
            guard state.isConnected else {
                return [trackerConnectSection(service, state: state, connection: connection)]
            }
            let settings = state.settings
            return [
                SettingsSection(
                    "account",
                    footer: String(localized: "integrations.trackers.footer \(service.displayName)"),
                    rows: [
                        .info(
                            "account",
                            title: settings.username
                                .map { String(localized: "integrations.trackers.connectedAs \($0)") }
                                ?? String(localized: "integrations.trackers.connected"),
                        ),
                        state.issue.map { issue in
                            SettingsRow.info("issue", title: issue.title)
                                .symbol("exclamationmark.triangle.fill", tint: .systemOrange)
                        },
                        .toggle(
                            "sync",
                            title: String(localized: "integrations.trackers.sync"),
                            isOn: Binding(
                                get: { coordinator.state(for: service).settings.isEnabled },
                                set: { coordinator.setEnabled($0, for: service) },
                            ),
                        ),
                        SettingsRow.toggle(
                            "sendRatings",
                            title: String(localized: "trackers.settings.sendRatings"),
                            isOn: Binding(
                                get: { coordinator.state(for: service).settings.sendsRatings },
                                set: { coordinator.setSendsRatings($0, for: service) },
                            ),
                        )
                        .disabled(!settings.isEnabled),
                        .action(
                            "disconnect", title: String(localized: "integrations.trackers.disconnect"),
                            destructive: true,
                        ) {
                            Task { await coordinator.disconnect(service) }
                        },
                    ],
                ),
                SettingsSection(
                    "libraries",
                    header: String(localized: "integrations.trackers.libraries"),
                    footer: String(localized: "integrations.trackers.libraries.footer \(service.displayName)"),
                    rows: libraryStore.libraries.map { library in
                        let key = TrackerCoordinator.libraryKey(server: library.server, libraryID: library.id)
                        return .toggle(
                            library.identity.stableKey,
                            title: library.title,
                            subtitle: libraryStore.showsServerNames ? libraryStore.serverName(for: library) : nil,
                            isOn: Binding(
                                get: { !coordinator.state(for: service).settings.excludedLibraries.contains(key) },
                                set: { coordinator.setLibrary(key, isExcluded: !$0, for: service) },
                            ),
                        )
                    },
                ),
            ]
        }
        controller.onDisappear = { connection.cancel() }
        return controller
    }

    private static func trackerConnectSection(
        _ service: TrackerService,
        state: TrackerAccountState,
        connection: TrackerConnectionViewModel,
    ) -> SettingsSection {
        var rows: [SettingsRow?] = [
            .note("description", text: String(localized: "integrations.trackers.description \(service.displayName)")),
            state.settings.needsReconnect
                ? SettingsRow.info("reconnect", title: String(localized: "integrations.trackers.reconnectNeeded"))
                .symbol("exclamationmark.triangle.fill", tint: .systemOrange) : nil,
        ]
        let connect = { (title: String) in
            SettingsRow.action("connect", title: title) { connection.start() }
        }
        switch connection.state {
        case .idle, .connected:
            rows.append(connect(String(localized: "integrations.trackers.connect")))
        case .requestingCode, .finishing:
            rows
                .append(SettingsRow.info("progress", title: String(localized: "integrations.trackers.connect"))
                    .loading(true))
        case let .waiting(code):
            rows.append(.content("code") { TrackerDeviceCodeView(code: code) })
            rows.append(.action("cancel", title: String(localized: "common.actions.cancel")) { connection.cancel() })
        case let .failed(message):
            rows.append(SettingsRow.info("failed", title: String(localized: message))
                .symbol("exclamationmark.triangle.fill", tint: .systemRed))
            rows.append(connect(String(localized: "integrations.trackers.connect.retry")))
        }
        return SettingsSection(
            "connect",
            footer: String(localized: "integrations.trackers.footer \(service.displayName)") + "\n"
                + String(localized: "trackers.settings.sendRatings.footer"),
            rows: rows,
        )
    }
}

private extension TrackerIssue {
    var title: String {
        switch self {
        case .accountLimit: String(localized: "integrations.trackers.issue.accountLimit")
        case .accountLocked: String(localized: "integrations.trackers.issue.accountLocked")
        }
    }
}

private struct TrackerDeviceCodeView: View {
    let code: TrackerDeviceCode

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("integrations.trackers.connect.instructions")
                .foregroundStyle(.secondary)
            HStack(spacing: 32) {
                if let image = QRCodeImage.make(code.scanURL.absoluteString) {
                    image
                        .resizable()
                        .interpolation(.none)
                        .frame(width: 260, height: 260)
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
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("integrations.trackers.connect.waiting")
                            .font(.facts)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}
