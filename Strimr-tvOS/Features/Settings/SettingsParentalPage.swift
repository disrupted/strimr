import SwiftUI
import UIKit

extension SettingsPages {
    static func parental(_ profileID: String, context: SettingsContext) -> SettingsPageController {
        let session = context.sessionManager
        let saved = session.profileStore.profile(id: profileID, accounts: session.accounts)?.localProfile?
            .parentalControls
        let draft = ParentalDraft(isChild: saved != nil, controls: saved ?? ParentalControls())
        return SettingsPageController(title: String(localized: "parental.section.title")) {
            draft.isLoadingLibraries = true
            defer { draft.isLoadingLibraries = false }
            guard let groups = await session.parentalLibraryGroups(profileID: profileID) else { return }
            draft.libraryGroups = groups
        } content: { controller in
            let canSave = !draft.isChild || draft.controls.restrictsContent
            let restrictions: [SettingsSection] = draft.isChild ? [
                librariesSection(draft),
                ageSection(draft),
                SettingsSection("liveTV", footer: String(localized: "parental.sharedHistory"), rows: [
                    .toggle("liveTV", title: String(localized: "parental.liveTV"), isOn: draft.binding(\.allowsLiveTV)),
                ]),
            ] : []
            return [
                SettingsSection("child", footer: String(localized: "parental.toggle.footer"), rows: [
                    .toggle("child", title: String(localized: "parental.toggle"), isOn: Binding(
                        get: { draft.isChild },
                        set: { draft.isChild = $0 },
                    )),
                ]),
            ] + restrictions + [
                SettingsSection(
                    "save",
                    footer: canSave ? nil : String(localized: "parental.validation.noRestriction"),
                    rows: [
                        SettingsRow.action("save", title: String(localized: "parental.save")) { [weak controller] in
                            session.setParentalControls(draft.isChild ? draft.controls : nil, profileID: profileID)
                            guard let navigation = controller?.navigationController,
                                  navigation.viewControllers.count > 1 else { return }
                            navigation.popViewController(animated: true)
                        }
                        .disabled(!canSave),
                    ],
                ),
            ]
        }
    }

    private static func librariesSection(_ draft: ParentalDraft) -> SettingsSection {
        let isAll = draft.controls.libraries == .all
        let groups = draft.libraryGroups
        let libraryRows: [SettingsRow] = groups.flatMap { group in
            group.libraries.map { library in
                SettingsRow.toggle(
                    "library-\(library.identity.stableKey)",
                    title: library.title,
                    subtitle: groups.count > 1 ? group.serverName : nil,
                    isOn: draft.libraryBinding(library.identity),
                )
            }
        }
        let placeholder: SettingsRow? = if !groups.isEmpty {
            nil
        } else if draft.isLoadingLibraries {
            SettingsRow.info("loading", title: String(localized: "parental.libraries.title")).loading(true)
        } else {
            .note("empty", text: String(localized: "parental.libraries.empty"))
        }
        return SettingsSection(
            "libraries",
            header: String(localized: "parental.libraries.title"),
            footer: isAll ? nil : String(localized: "parental.libraries.footer"),
            rows: [
                .toggle("all", title: String(localized: "parental.libraries.all"), isOn: Binding(
                    get: { draft.controls.libraries == .all },
                    set: { draft.controls.libraries = $0 ? .all : .only([]) },
                )),
            ] + (isAll ? [] : [placeholder] + libraryRows),
        )
    }

    private static func ageSection(_ draft: ParentalDraft) -> SettingsSection {
        let hasMaxAge = draft.controls.maxAge != nil
        return SettingsSection(
            "age",
            footer: hasMaxAge ? String(localized: "parental.unrated.footer") : nil,
            rows: [
                .picker(
                    "maxAge",
                    title: String(localized: "parental.maxAge.title"),
                    selection: draft.binding(\.maxAge),
                    options: [nil] + ParentalControls.ageOptions.map(Optional.some),
                    optionTitle: { age in
                        age.map { String(localized: "parental.maxAge.value \($0)") }
                            ?? String(localized: "parental.maxAge.none")
                    },
                ),
                hasMaxAge ? .toggle(
                    "unrated",
                    title: String(localized: "parental.unrated"),
                    isOn: draft.binding(\.allowsUnrated),
                ) : nil,
            ],
        )
    }
}

@MainActor
@Observable
private final class ParentalDraft {
    var isChild: Bool
    var controls: ParentalControls
    var libraryGroups: [ParentalLibraryGroup] = []
    var isLoadingLibraries = false

    init(isChild: Bool, controls: ParentalControls) {
        self.isChild = isChild
        self.controls = controls
    }

    func binding<Value>(_ keyPath: WritableKeyPath<ParentalControls, Value>) -> Binding<Value> {
        Binding(get: { self.controls[keyPath: keyPath] }, set: { self.controls[keyPath: keyPath] = $0 })
    }

    func libraryBinding(_ identity: LibraryIdentity) -> Binding<Bool> {
        Binding(
            get: {
                guard case let .only(allowed) = self.controls.libraries else { return true }
                return allowed.contains(identity)
            },
            set: { isOn in
                guard case var .only(allowed) = self.controls.libraries else { return }
                if isOn {
                    allowed.insert(identity)
                } else {
                    allowed.remove(identity)
                }
                self.controls.libraries = .only(allowed)
            },
        )
    }
}
