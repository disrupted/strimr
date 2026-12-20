import SwiftUI
import UIKit

extension SettingsPages {
    static func borrowConnection(_ profileID: String, context: SettingsContext) -> UIViewController {
        let model = BorrowConnectionModel(profileID: profileID, sessionManager: context.sessionManager)
        return SettingsPageController(title: String(localized: "profiles.addConnection.borrow")) { controller in
            let finish = BorrowFinisher(model: model, context: context, controller: controller)
            let candidateRow = { (candidate: ProfileStore.BorrowableConnection) -> SettingsRow in
                SettingsRow.button(
                    "candidate-\(candidate.id)",
                    title: model.accountTitle(candidate),
                    subtitle: model.userName(candidate),
                    disclosure: false,
                ) {
                    Task { await finish.borrow(candidate) }
                }
                .disabled(model.isBorrowing)
            }
            let sources = model.sourceProfiles.map { source in
                SettingsSection(
                    "source-\(source.id)",
                    header: source.name,
                    rows: model.lockedProfile(source).map { local in
                        [SettingsRow.button(
                            "unlock-\(source.id)",
                            title: String(localized: "profiles.borrow.unlock"),
                            disclosure: false,
                        ) {
                            finish.unlock(local)
                        }]
                    } ?? model.candidates(of: source).map(candidateRow),
                )
            }
            let unused = model.unusedAccounts
            let status = SettingsSection("status", rows: [
                model.errorMessage.map { message in
                    SettingsRow.info("error", title: message).symbol("exclamationmark.triangle.fill", tint: .systemRed)
                },
                model.candidates.isEmpty ? .note("empty", text: String(localized: "profiles.borrow.empty")) : nil,
            ])
            let unusedSection: SettingsSection? = unused.isEmpty ? nil : SettingsSection(
                "unused",
                header: String(localized: "profiles.borrow.unusedAccounts"),
                rows: unused.map(candidateRow),
            )
            return ([status.rows.isEmpty ? nil : status] + sources + [unusedSection]).compactMap(\.self)
        }
    }
}

@MainActor
private struct BorrowFinisher {
    let model: BorrowConnectionModel
    let context: SettingsContext
    weak var controller: SettingsPageController?

    func unlock(_ local: LocalProfile) {
        controller?.presentTask(in: context) { [model] close in
            PINPrompt(
                title: String(localized: "auth.profile.pin.title"),
                message: String(localized: "auth.profile.pin.prompt \(local.name)"),
                purpose: .verify { pin in
                    guard model.unlock(local, pin: pin) else { return false }
                    close()
                    return true
                },
                onCancel: close,
            )
        }
    }

    func borrow(_ candidate: ProfileStore.BorrowableConnection) async {
        await finish(model.borrow(candidate), candidate)
    }

    private func finish(_ outcome: BorrowConnectionModel.Outcome, _ candidate: ProfileStore.BorrowableConnection) {
        switch outcome {
        case .linked:
            controller?.navigationController?.popViewController(animated: true)
        case .confirmSharedUser:
            controller?.confirm(
                String(localized: "profiles.borrow.confirm"),
                message: String(localized: "profiles.borrow.sharedUserWarning \(model.userName(candidate))"),
                actions: [(String(localized: "profiles.borrow.confirm.action"), false, { [model, controller] in
                    model.link(candidate)
                    controller?.navigationController?.popViewController(animated: true)
                })],
            )
        case .needsPlexPIN:
            controller?.presentTask(in: context) { [model] close in
                PINPrompt(
                    title: String(localized: "auth.profile.pin.title"),
                    message: String(localized: "auth.profile.pin.prompt \(model.userName(candidate))"),
                    purpose: .verify { pin in
                        close()
                        Task { await finish(model.borrowPlex(candidate, pin: pin), candidate) }
                        return true
                    },
                    onCancel: close,
                )
            }
        case .failed:
            break
        }
    }
}
