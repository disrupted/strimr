import SwiftUI
import UIKit

extension SettingsPages {
    static func seerr(_ viewModel: SeerrViewModel) -> UIViewController {
        SettingsPageController(title: String(localized: "integrations.seerr.title")) { controller in
            showSeerrError(viewModel, on: controller)
            var sections: [SettingsSection] = []
            if viewModel.user == nil {
                sections.append(SettingsSection(
                    "setup",
                    header: String(localized: "integrations.seerr.setup.title"),
                    footer: String(localized: "integrations.seerr.setup.description"),
                    rows: [.link("setup", title: String(localized: "integrations.seerr.setup.start")) {
                        seerrStep(.server, viewModel: viewModel)
                    }],
                ))
            }
            if let baseURL = viewModel.baseURLString {
                sections.append(SettingsSection(
                    "server",
                    header: String(localized: "integrations.seerr.server.title"),
                    rows: [.info(
                        "url",
                        title: String(localized: "integrations.seerr.server.url.title"),
                        value: baseURL,
                    )],
                ))
            }
            if let user = viewModel.user {
                sections.append(SettingsSection(
                    "account",
                    header: String(localized: "integrations.seerr.account.title"),
                    rows: [.info(
                        "userID", title: String(localized: "integrations.seerr.account.userId"), value: "\(user.id)",
                    )],
                ))
                sections.append(SettingsSection(
                    "quota",
                    header: String(localized: "integrations.seerr.quota.title"),
                    rows: [
                        .info(
                            "movies",
                            title: String(localized: "integrations.seerr.quota.movies"),
                            value: quotaSummary(viewModel.quota?.movie),
                        ),
                        .info(
                            "tv",
                            title: String(localized: "integrations.seerr.quota.tv"),
                            value: quotaSummary(viewModel.quota?.tv),
                        ),
                    ],
                ))
                sections.append(SettingsSection("signOut", rows: [
                    .action(
                        "signOut", title: String(localized: "integrations.seerr.actions.signOut"), destructive: true,
                    ) {
                        viewModel.signOut()
                    },
                ]))
            }
            return sections
        }
    }

    private enum SeerrStep {
        case server, method, local, jellyfin

        var title: String {
            switch self {
            case .server: String(localized: "integrations.seerr.server.title")
            case .method: String(localized: "integrations.seerr.setup.method.title")
            case .local: String(localized: "integrations.seerr.login.local.title")
            case .jellyfin: String(localized: "integrations.seerr.login.jellyfin")
            }
        }
    }

    private static func seerrStep(_ step: SeerrStep, viewModel: SeerrViewModel) -> UIViewController {
        SettingsPageController(title: step.title) { controller in
            showSeerrError(viewModel, on: controller)
            if viewModel.isLoggedIn {
                Task { @MainActor in popSeerrSetup(controller, keeping: 2) }
            } else if viewModel.baseURLString == nil, step != .server {
                Task { @MainActor in popSeerrSetup(controller, keeping: 3) }
            }
            let next = { [weak controller] (step: SeerrStep) in
                // Validation can finish after the user leaves this page.
                guard let controller, controller.isTopPage else { return }
                controller.navigationController?.pushViewController(
                    seerrStep(step, viewModel: viewModel), animated: true,
                )
            }
            return seerrSections(step, viewModel: viewModel, next: next)
        }
    }

    private static func seerrSections(
        _ step: SeerrStep,
        viewModel: SeerrViewModel,
        next: @escaping @MainActor (SeerrStep) -> Void,
    ) -> [SettingsSection] {
        let busy = viewModel.isAuthenticating
        switch step {
        case .server:
            let isEmpty = viewModel.baseURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return [SettingsSection("server", rows: [
                .text(
                    "url",
                    title: String(localized: "integrations.seerr.server.url.title"),
                    text: Bindable(viewModel).baseURLInput,
                    field: .init(
                        placeholder: String(localized: "integrations.seerr.server.url.placeholder"),
                        keyboardType: .URL,
                    ),
                ),
                SettingsRow.action("save", title: String(localized: "integrations.seerr.server.save")) {
                    Task {
                        await viewModel.validateServer()
                        if viewModel.baseURLString != nil {
                            next(.method)
                        }
                    }
                }
                .loading(viewModel.isValidating)
                .disabled(isEmpty || viewModel.isValidating),
            ])]
        case .method:
            let footer = [
                String(localized: "integrations.seerr.login.plex.connectedAccount"),
                viewModel.isPlexAuthAvailable ? nil : String(localized: "integrations.seerr.login.plex.unavailable"),
            ]
            return [
                SettingsSection("plex", footer: footer.compactMap(\.self).joined(separator: "\n"), rows: [
                    SettingsRow.action("plex", title: String(localized: "integrations.seerr.login.plex")) {
                        Task { await viewModel.signInWithPlex() }
                    }
                    .loading(busy)
                    .disabled(!viewModel.isPlexAuthAvailable || busy),
                ]),
                SettingsSection("other", rows: [
                    viewModel.isJellyfinAuthAvailable
                        ? SettingsRow
                        .action("jellyfin", title: String(localized: "integrations.seerr.login.jellyfin")) {
                            next(.jellyfin)
                        }
                        .disabled(busy) : nil,
                    SettingsRow.action("local", title: String(localized: "integrations.seerr.login.local")) {
                        next(.local)
                    }
                    .disabled(busy),
                ]),
            ]
        case .local:
            let isEmpty = viewModel.email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || viewModel.password.isEmpty
            return [
                SettingsSection("fields", rows: [
                    .text(
                        "email",
                        title: String(localized: "integrations.seerr.login.email"),
                        text: Bindable(viewModel).email,
                        field: .init(keyboardType: .emailAddress),
                    ),
                    .text(
                        "password",
                        title: String(localized: "integrations.seerr.login.password"),
                        text: Bindable(viewModel).password,
                        field: .init(isSecure: true),
                    ),
                ]),
                SettingsSection("login", rows: [
                    SettingsRow.action("login", title: String(localized: "integrations.seerr.login.local")) {
                        Task { await viewModel.signInWithLocal() }
                    }
                    .loading(busy)
                    .disabled(isEmpty || busy),
                ]),
            ]
        case .jellyfin:
            let isEmpty = viewModel.jellyfinUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || viewModel.jellyfinPassword.isEmpty
            return [
                SettingsSection("fields", rows: [
                    .text(
                        "username",
                        title: String(localized: "integrations.seerr.login.username"),
                        text: Bindable(viewModel).jellyfinUsername,
                        field: .init(keyboardType: .asciiCapable),
                    ),
                    .text(
                        "password",
                        title: String(localized: "integrations.seerr.login.password"),
                        text: Bindable(viewModel).jellyfinPassword,
                        field: .init(isSecure: true),
                    ),
                ]),
                SettingsSection("login", rows: [
                    SettingsRow.action("login", title: String(localized: "integrations.seerr.login.jellyfin")) {
                        Task { await viewModel.signInWithJellyfin() }
                    }
                    .loading(busy)
                    .disabled(isEmpty || busy),
                ]),
            ]
        }
    }

    /// The Seerr page is second on the stack, after Integrations, and the server step third.
    private static func popSeerrSetup(_ controller: SettingsPageController, keeping count: Int) {
        guard let stack = controller.navigationController, stack.viewControllers.count > count,
              stack.viewControllers.contains(controller) else { return }
        stack.popToViewController(stack.viewControllers[count - 1], animated: true)
    }

    private static func showSeerrError(_ viewModel: SeerrViewModel, on controller: SettingsPageController) {
        guard viewModel.isShowingError else { return }
        let message = viewModel.errorMessage
        Task { @MainActor [weak controller] in
            controller?.showAlert(title: String(localized: "integrations.seerr.error.title"), message: message) {
                viewModel.isShowingError = false
            }
        }
    }

    private static func quotaSummary(_ restriction: SeerrQuotaRestriction?) -> String {
        guard let restriction else {
            return String(localized: "integrations.seerr.quota.unavailable")
        }
        if restriction.limit == 0 {
            return String(localized: "integrations.seerr.quota.unlimited")
        }
        let parts = [
            restriction.used.map { String(localized: "integrations.seerr.quota.used \($0)") },
            restriction.remaining.map { String(localized: "integrations.seerr.quota.remaining \($0)") },
            restriction.limit.map { String(localized: "integrations.seerr.quota.limit \($0)") },
        ].compactMap(\.self)
        return parts.isEmpty
            ? String(localized: "integrations.seerr.quota.unavailable") : parts.joined(separator: " • ")
    }
}
