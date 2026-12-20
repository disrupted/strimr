import SwiftUI
import UIKit

extension SettingsPages {
    static func profiles(_ context: SettingsContext) -> UIViewController {
        let session = context.sessionManager
        let avatars = ProfileAvatars()
        return SettingsPageController(title: String(localized: SettingsCategory.profiles.title)) { controller in
            [
                SettingsSection("profiles", rows: session.profiles.map { profile in
                    SettingsRow.link(
                        "profile-\(profile.id)",
                        title: profile.name,
                        subtitle: String(localized: profile.isLocal ? "profiles.kind.local" : "profiles.kind.plexHome"),
                    ) {
                        self.profile(profile.id, context: context)
                    }
                    .image(avatars.image(for: profile))
                    .checked(profile.id == session.activeProfile?.id)
                }),
                SettingsSection("create", rows: [
                    SettingsRow.button("create", title: String(localized: "profiles.create"), disclosure: false) {
                        [weak controller] in
                        controller?.navigationController?.pushViewController(newProfile(context), animated: true)
                    }
                    .symbol("plus.circle"),
                ]),
                session.profiles.count > 1 ? SettingsSection(
                    "askOnLaunch",
                    footer: String(localized: "profiles.askOnLaunch.footer"),
                    rows: [
                        .toggle("askOnLaunch", title: String(localized: "profiles.askOnLaunch"), isOn: Binding(
                            get: { session.profileStore.asksProfileOnLaunch },
                            set: session.setAsksProfileOnLaunch,
                        )),
                    ],
                ) : nil,
            ].compactMap(\.self)
        }
    }

    private static func newProfile(_ context: SettingsContext) -> UIViewController {
        let session = context.sessionManager
        let draft = ProfileDraft()
        return SettingsPageController(title: String(localized: "profiles.create")) { controller in
            let pinRow = SettingsRow.button(
                "pin",
                title: String(localized: "profiles.pin.optional"),
                value: String(localized: draft.pin.isEmpty ? "profiles.pin.disabled" : "profiles.pin.enabled"),
            ) { [weak controller] in
                controller?.presentTask(in: context) { close in
                    PINPrompt(
                        title: String(localized: "profiles.pin.define"),
                        message: String(localized: "profiles.pin.set"),
                        purpose: .define { entered in
                            draft.pin = entered
                            close()
                            return nil
                        },
                        onCancel: close,
                    ) {
                        if !draft.pin.isEmpty {
                            Button("profiles.pin.remove", role: .destructive) {
                                draft.pin = ""
                                close()
                            }
                            .actionButtonStyle(.secondary)
                        }
                    }
                }
            }
            let createRow = SettingsRow.action("create", title: String(localized: "common.actions.continue")) {
                [weak controller] in
                guard let navigation = controller?.navigationController else { return }
                let created = session.createLocalProfile(name: draft.name, pin: draft.pin)
                navigation.setViewControllers(
                    navigation.viewControllers.dropLast() + [profile(
                        created.id, context: context, startsWithNewConnection: true,
                    )],
                    animated: true,
                )
            }
            return [
                SettingsSection("name", rows: [
                    .text("name", title: String(localized: "profiles.name"), text: Binding(
                        get: { draft.name },
                        set: { draft.name = $0 },
                    )),
                    pinRow,
                ]),
                SettingsSection("create", rows: [
                    createRow.disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty),
                ]),
            ]
        }
    }

    private static func profile(
        _ profileID: String,
        context: SettingsContext,
        startsWithNewConnection: Bool = false,
    ) -> UIViewController {
        let session = context.sessionManager
        let settings = context.settingsManager
        let page = SettingsPageController(title: "") { controller in
            guard let profile = session.profileStore.profile(id: profileID, accounts: session.accounts) else {
                return [SettingsSection("missing", rows: [
                    .note("missing", text: String(localized: "profiles.missing")),
                ])]
            }
            controller.title = profile.name
            let actions = ProfileActions(profileID: profileID, context: context, controller: controller)
            return (profile.localProfile.map { localSections($0, actions: actions) } ?? []) + [
                connectionsSection(profile, actions: actions),
                watchlistSection(profile, session: session),
                settings.hasOwnSettings(profileID: profileID) ? SettingsSection(
                    "reset",
                    footer: String(localized: "profiles.resetSettings.footer"),
                    rows: [.action(
                        "reset",
                        title: String(localized: "profiles.resetSettings"),
                        destructive: true,
                        perform: actions.resetSettings,
                    )],
                ) : nil,
                session.canDeleteProfile(profile) ? SettingsSection("delete", rows: [
                    .action(
                        "delete",
                        title: String(localized: "profiles.delete"),
                        destructive: true,
                        perform: actions.delete,
                    ),
                ]) : nil,
            ].compactMap(\.self)
        }
        if startsWithNewConnection {
            page.onDidAppear = { [weak page] in
                page?.onDidAppear = nil
                guard let page else { return }
                ProfileActions(profileID: profileID, context: context, controller: page).addConnection()
            }
        }
        return page
    }

    private static func localSections(_ local: LocalProfile, actions: ProfileActions) -> [SettingsSection] {
        let session = actions.context.sessionManager
        let name = Binding(
            get: { local.name },
            set: { (name: String) in
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed != local.name else { return }
                var updated = local
                updated.name = trimmed
                session.profileStore.updateLocalProfile(updated)
            },
        )
        return [
            SettingsSection("local", rows: [
                .text("name", title: String(localized: "profiles.name"), text: name),
                .button(
                    "pin",
                    title: String(localized: "profiles.pin"),
                    value: String(localized: local.pin == nil ? "profiles.pin.disabled" : "profiles.pin.enabled"),
                    perform: actions.editPIN,
                ),
            ]),
            SettingsSection("parental", footer: String(localized: "parental.section.footer"), rows: [
                .button(
                    "parental",
                    title: String(localized: "parental.section.title"),
                    value: String(localized: local
                        .parentalControls == nil ? "parental.status.off" : "parental.status.on"),
                    perform: actions.editParentalControls,
                ),
            ]),
        ]
    }

    private static func connectionsSection(_ profile: StrimrProfile, actions: ProfileActions) -> SettingsSection {
        let session = actions.context.sessionManager
        let implicit = profile.plexHomeProfile?.implicitLink
        let links = session.links(for: profile).map { link in
            SettingsRow.button(
                "link-\(link.accountID)",
                title: session.connectionTitle(link),
                subtitle: session.connectionSubtitle(link),
                disclosure: false,
            ) {
                actions.removeConnection(link)
            }
            .disabled(link == implicit)
        }
        return SettingsSection(
            "connections",
            header: String(localized: "profiles.connections"),
            footer: session.profileStore.hasLinks(profile) ? nil : String(localized: "profiles.connections.required"),
            rows: links + [
                SettingsRow.button(
                    "addConnection",
                    title: String(localized: "profiles.addConnection"),
                    disclosure: false,
                    perform: actions.addConnection,
                )
                .symbol("plus.circle"),
            ],
        )
    }

    private static func watchlistSection(_ profile: StrimrProfile, session: SessionManager) -> SettingsSection? {
        let accountIDs = session.plexAccountIDs(of: profile)
        guard accountIDs.count > 1 else { return nil }
        return SettingsSection("watchlist", rows: [
            .picker(
                "watchlist",
                title: String(localized: "profiles.watchlistAccount"),
                selection: Binding(
                    get: { session.profileStore.watchlistAccountID(for: profile, accounts: session.accounts) ?? "" },
                    set: { session.profileStore.setWatchlistAccount($0, profileID: profile.id) },
                ),
                options: accountIDs,
                optionTitle: { session.accountStore.account(id: $0)?.displayName ?? $0 },
            ),
        ])
    }
}

@MainActor
private struct ProfileActions {
    let profileID: String
    let context: SettingsContext
    weak var controller: SettingsPageController?

    func editPIN() {
        controller?.presentTask(in: context) { _ in
            ProfilePINSettingsView(profileID: profileID)
        }
    }

    func editParentalControls() {
        var isUnlocked = false
        controller?.presentTask(in: context, onDismiss: { [controller, context, profileID] in
            guard isUnlocked else { return }
            controller?.navigationController?.pushViewController(
                SettingsHostedPage(title: String(localized: "parental.section.title"), context: context) {
                    ParentalControlsEditorView(profileID: profileID)
                },
                animated: true,
            )
        }) { close in
            ParentalPINGate(message: String(localized: "parental.pin.enter.message")) {
                isUnlocked = true
                close()
            } onCancel: {
                close()
            }
        }
    }

    func addConnection() {
        controller?.confirm(String(localized: "profiles.addConnection"), style: .actionSheet, actions: [
            (String(localized: "profiles.addConnection.new"), false, addNewConnection),
            (String(localized: "profiles.addConnection.borrow"), false, borrowConnection),
        ])
    }

    private func addNewConnection() {
        let session = context.sessionManager
        controller?.presentTask(in: context, style: .fullScreen) { [profileID] close in
            AccountSetupView(purpose: .profile(profileID), sessionManager: session, onFinished: close)
        }
    }

    private func borrowConnection() {
        controller?.presentTask(in: context, style: .compactModal) { [profileID] close in
            TaskModalNavigationView {
                BorrowConnectionView(profileID: profileID, onDone: close)
            }
        }
    }

    func removeConnection(_ link: ProfileLink) {
        let session = context.sessionManager
        controller?.confirm(session.connectionTitle(link), style: .actionSheet, actions: [
            (String(localized: "profiles.connection.remove"), true, { [profileID] in
                session.removeLink(profileID: profileID, accountID: link.accountID)
            }),
        ])
    }

    func resetSettings() {
        let settings = context.settingsManager
        controller?.confirm(
            String(localized: "profiles.resetSettings.title"),
            message: String(localized: "profiles.resetSettings.message"),
            actions: [(String(localized: "profiles.resetSettings"), true, { [profileID] in
                settings.resetSettings(profileID: profileID)
            })],
        )
    }

    func delete() {
        let session = context.sessionManager
        controller?.confirm(
            String(localized: "profiles.delete.title"),
            message: String(localized: "profiles.delete.message"),
            actions: [(String(localized: "profiles.delete"), true, { [profileID, controller] in
                controller?.navigationController?.popViewController(animated: true)
                session.deleteLocalProfile(profileID)
            })],
        )
    }
}

@MainActor
@Observable
private final class ProfileDraft {
    var name = ""
    var pin = ""
}

@MainActor
@Observable
private final class ProfileAvatars {
    private var remote: [URL: UIImage] = [:]
    @ObservationIgnored private var initials: [String: UIImage] = [:]
    @ObservationIgnored private var loading: Set<URL> = []

    func image(for profile: StrimrProfile) -> UIImage? {
        switch profile {
        case let .local(local):
            let key = "\(local.id)|\(local.name)"
            if let image = initials[key] {
                return image
            }
            let renderer = ImageRenderer(content: ProfileInitialsAvatar(
                initials: ProfileChoice.initials(for: local.name),
                tint: ProfileTint.color(for: local.id),
            ).frame(width: 60, height: 60))
            renderer.scale = 2
            initials[key] = renderer.uiImage
            return initials[key]
        case let .plexHome(home):
            guard let url = home.user.thumb else { return Self.placeholder }
            if let image = remote[url] {
                return image
            }
            load(url)
            return Self.placeholder
        }
    }

    private static let placeholder = UIImage(systemName: "person.crop.square.fill")?
        .withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal)

    private func load(_ url: URL) {
        guard loading.insert(url).inserted else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { return }
            remote[url] = image
        }
    }
}
