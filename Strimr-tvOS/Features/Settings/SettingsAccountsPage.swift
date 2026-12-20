import SwiftUI
import UIKit

extension SettingsPages {
    static func accounts(_ context: SettingsContext) -> UIViewController {
        let session = context.sessionManager
        return SettingsPageController(title: String(localized: SettingsCategory.accounts.title)) { controller in
            session.accounts.map { accountSection($0, context: context, controller: controller) } + [
                SettingsSection("add", rows: [
                    SettingsRow.button("add", title: String(localized: "settings.accounts.add"), disclosure: false) {
                        [weak controller] in
                        controller?.presentTask(in: context, style: .fullScreen) { close in
                            AccountSetupView(purpose: .settings, sessionManager: session, onFinished: close)
                        }
                    }
                    .symbol("plus.circle"),
                ]),
            ]
        }
    }

    private static func accountSection(
        _ account: MediaAccount,
        context: SettingsContext,
        controller: SettingsPageController,
    ) -> SettingsSection {
        let session = context.sessionManager
        let registry = session.registry
        let sessions = registry.sessions(accountID: account.id)
        let reconnect = { (id: String) -> SettingsRow in
            .button(id, title: String(localized: "settings.accounts.reconnect"), disclosure: false) {
                [weak controller] in
                controller?.presentTask(in: context, style: .fullScreen) { close in
                    NavigationStack {
                        ReconnectAccountView(account: account, onDone: close)
                    }
                }
            }
        }
        let serverRows = sessions.flatMap { server -> [SettingsRow] in
            let key = server.identity.stableKey
            let status = ServerStatusText.title(
                server, connectionKind: registry.plexConnectionKind(for: server.identity),
            )
            return [
                .link("server-\(key)", title: server.name, subtitle: String(localized: status)) {
                    serverDetail(server.identity, context: context)
                },
                server.status == .needsReauthentication ? reconnect("reconnect-\(key)") : nil,
            ].compactMap(\.self)
        }
        let isLinked = session.activeProfile.map { profile in
            session.links(for: profile).contains { $0.accountID == account.id }
        } ?? false
        let provider = String(localized: account.provider == .plex ? "provider.plex" : "provider.jellyfin")
        return SettingsSection(
            "account-\(account.id)",
            header: "\(account.displayName) · \(provider)",
            footer: session.isAccountUnused(account.id) ? String(localized: "settings.accounts.unused") : nil,
            rows: [
                sessions.isEmpty ? .note(
                    "empty-\(account.id)",
                    text: String(localized: isLinked ? "settings.accounts.noServers" : "settings.accounts.notLinked"),
                ) : nil,
            ] + serverRows + [
                registry.linkStatuses[account.id] == .needsReauthentication && sessions.isEmpty
                    ? reconnect("reconnect-\(account.id)") : nil,
                .action(
                    "remove-\(account.id)",
                    title: String(localized: "settings.accounts.remove"),
                    destructive: true,
                ) {
                    [weak controller] in
                    controller?.confirm(
                        String(localized: "settings.accounts.remove.title"),
                        message: String(localized: "settings.accounts.remove.message \(account.displayName)"),
                        actions: [(String(localized: "settings.accounts.remove"), true, {
                            session.removeAccount(account.id)
                        })],
                    )
                },
            ],
        )
    }

    private static func serverDetail(_ server: ServerIdentity, context: SettingsContext) -> UIViewController {
        let registry = context.sessionManager.registry
        let address = CustomAddress()
        let loadAddress = {
            address.url = registry.plexResource(for: server).flatMap { PlexAPIContext().customServerURL(for: $0) }
        }
        return SettingsPageController(title: registry.serverName(for: server) ?? "") {
            loadAddress()
        } content: { controller in
            guard let session = registry.session(for: server) else {
                return [SettingsSection("missing", rows: [
                    .note("missing", text: String(localized: "settings.server.missing")),
                ])]
            }
            let kind = registry.plexConnectionKind(for: server)
            let connectionRow: SettingsRow? = session.isEnabled && session.status == .ready ? kind.map {
                .info(
                    "connection",
                    title: String(localized: "settings.server.connection"),
                    value: String(localized: $0.title),
                )
            } : nil
            let addressSection = registry.plexResource(for: server).map { _ in
                SettingsSection("address", footer: String(localized: "settings.server.customAddress.footer"), rows: [
                    .button(
                        "address",
                        title: String(localized: "settings.server.customAddress"),
                        value: address.url?.absoluteString ?? String(localized: "settings.server.customAddress.none"),
                    ) { [weak controller] in
                        let current = address.url
                        controller?.presentTask(in: context) { close in
                            CustomServerAddressView(model: CustomServerAddressModel(
                                address: current,
                                save: { url in try await registry.setCustomAddress(url, server: server) },
                                remove: current == nil ? nil :
                                    { try await registry.setCustomAddress(nil, server: server) },
                                onDone: {
                                    close()
                                    loadAddress()
                                },
                            ))
                        }
                    },
                ])
            }
            return [
                SettingsSection("server", rows: [
                    .toggle("enabled", title: String(localized: "settings.server.enabled"), isOn: Binding(
                        get: { session.isEnabled },
                        set: { registry.setEnabled($0, server: server) },
                    )),
                    SettingsRow.info(
                        "status",
                        title: String(localized: "settings.server.status"),
                        value: String(localized: ServerStatusText.title(session, connectionKind: kind)),
                    )
                    .valueTint(UIColor(ServerStatusText.color(session, connectionKind: kind))),
                    connectionRow,
                ]),
                addressSection,
            ].compactMap(\.self)
        }
    }
}

@MainActor
@Observable
private final class CustomAddress {
    var url: URL?
}
