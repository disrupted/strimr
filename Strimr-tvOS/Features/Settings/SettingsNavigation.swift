import SwiftUI
import UIKit

/// Lets the SwiftUI settings pages push onto the UIKit navigation stack of their category.
@MainActor
@Observable
final class SettingsNavigation {
    @ObservationIgnored weak var host: UIViewController?
    @ObservationIgnored private let context: SettingsContext
    init(context: SettingsContext) {
        self.context = context
    }

    func push(_ title: LocalizedStringResource, @ViewBuilder content: () -> some View) {
        push(SettingsHostedPage(title: String(localized: title), context: context, content: content))
    }

    func push(_ title: String, @ViewBuilder content: () -> some View) {
        push(SettingsHostedPage(title: title, context: context, content: content))
    }

    func push(_ controller: UIViewController) {
        host?.navigationController?.pushViewController(controller, animated: true)
    }

    func pop() {
        host?.navigationController?.popViewController(animated: true)
    }

    func finishSeerrSetup() {
        popToPage(at: 1)
    }

    func restartSeerrSetup() {
        popToPage(at: 2)
    }

    private func popToPage(at index: Int) {
        guard let stack = host?.navigationController, stack.viewControllers.count > index + 1 else { return }
        stack.popToViewController(stack.viewControllers[index], animated: true)
    }
}

enum SettingsCategory: String, CaseIterable, Identifiable {
    case parental, accounts, profiles, playback, player, audio, subtitles, appearance, home, tabsLibraries
    case accountPreferences, integrations, privacy, about

    /// Restricted Plex profiles and child profiles cannot manage accounts nor profiles; only a child profile has its
    /// parental controls here.
    static func visible(canManageAccounts: Bool, isChildProfile: Bool = false) -> [SettingsCategory] {
        allCases.filter { category in
            switch category {
            case .parental: isChildProfile
            case .accounts, .profiles: canManageAccounts
            default: true
            }
        }
    }

    static let groups: [[SettingsCategory]] = [
        [.parental, .accounts, .profiles],
        [.playback, .player, .audio, .subtitles],
        [.appearance, .home, .tabsLibraries],
        [.accountPreferences, .integrations],
        [.privacy, .about],
    ]

    var id: String {
        rawValue
    }

    var title: LocalizedStringResource {
        switch self {
        case .parental: "parental.section.title"
        case .accounts: "settings.accounts.title"
        case .profiles: "profiles.title"
        case .playback: "settings.playback.title"
        case .player: "settings.player.title"
        case .audio: "settings.playback.audio.title"
        case .subtitles: "settings.playback.subtitles.title"
        case .accountPreferences: "settings.accountPreferences.title"
        case .appearance: "settings.appearance.title"
        case .home: "tabs.home"
        case .tabsLibraries: "settings.tabsLibraries.title"
        case .integrations: "settings.integrations.title"
        case .privacy: "settings.privacy.title"
        case .about: "settings.about.title"
        }
    }

    var symbol: String {
        switch self {
        case .parental: "figure.and.child.holdinghands"
        case .accounts: "server.rack"
        case .profiles: "person.crop.circle"
        case .playback: "play.rectangle"
        case .player: "slider.horizontal.below.rectangle"
        case .audio: "speaker.wave.2"
        case .subtitles: "captions.bubble"
        case .accountPreferences: "person.text.rectangle"
        case .appearance: "paintbrush"
        case .home: "house"
        case .tabsLibraries: "rectangle.grid.2x2"
        case .integrations: "square.stack.3d.up"
        case .privacy: "hand.raised"
        case .about: "info.circle"
        }
    }
}

extension View {
    func settingsFocus(_: String, isDefault _: Bool = false, exitsLeft _: Bool = true) -> some View {
        self
    }
}

struct SettingsLink<Label: View, Destination: View>: View {
    @Environment(SettingsNavigation.self) private var navigation
    let title: LocalizedStringResource
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            navigation.push(title, content: destination)
        } label: {
            label()
        }
    }
}

extension SettingsLink where Label == Text {
    init(_ title: LocalizedStringResource, @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title
        self.destination = destination
        label = { Text(title) }
    }
}

struct SettingsPicker<Value: Hashable>: View {
    @Environment(SettingsNavigation.self) private var navigation
    let title: LocalizedStringResource
    let description: LocalizedStringKey?
    @Binding var selection: Value
    let options: [Value]
    let optionTitle: (Value) -> Text

    init(
        _ title: LocalizedStringResource,
        description: LocalizedStringKey? = nil,
        selection: Binding<Value>,
        options: [Value],
        optionTitle: @escaping (Value) -> Text,
    ) {
        self.title = title
        self.description = description
        _selection = selection
        self.options = options
        self.optionTitle = optionTitle
    }

    var body: some View {
        Button {
            navigation.push(title) {
                SettingsOptionsView(selection: $selection, options: options, optionTitle: optionTitle)
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                SettingsRowLabel(title, description: description)
                Spacer(minLength: 16)
                optionTitle(selection)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right")
                    .font(.cardMetadata.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct SettingsOptionsView<Value: Hashable>: View {
    @Environment(SettingsNavigation.self) private var navigation
    @Namespace private var namespace
    @Binding var selection: Value
    let options: [Value]
    let optionTitle: (Value) -> Text

    var body: some View {
        SettingsList {
            ForEach(options, id: \.self) { value in
                Button {
                    selection = value
                    navigation.pop()
                } label: {
                    HStack {
                        optionTitle(value)
                        Spacer()
                        if selection == value {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.selectionAccent)
                        }
                    }
                }
                .id(value)
                .prefersDefaultFocus(selection == value, in: namespace)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .focusScope(namespace)
    }
}
