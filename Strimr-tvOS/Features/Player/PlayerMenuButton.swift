import UIKit

/// Round glass button of the player controls, which opens its menu on a click.
final class PlayerMenuButton: UIButton {
    var onMenuPresentationChange: ((Bool) -> Void)?
    private let indicator = UIView()

    init(symbol: String, accessibilityLabel: String) {
        super.init(frame: .zero)
        configuration = Self.configuration(symbol: symbol)
        self.accessibilityLabel = accessibilityLabel
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: Self.size).isActive = true
        heightAnchor.constraint(equalToConstant: Self.size).isActive = true

        indicator.backgroundColor = UIColor(resource: .brandPrimary)
        indicator.layer.cornerRadius = 6
        indicator.isHidden = true
        indicator.isUserInteractionEnabled = false
        indicator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(indicator)
        NSLayoutConstraint.activate([
            indicator.widthAnchor.constraint(equalToConstant: 12),
            indicator.heightAnchor.constraint(equalToConstant: 12),
            indicator.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            indicator.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static let size: CGFloat = 66

    static func configuration(symbol: String) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.glass()
        configuration.cornerStyle = .capsule
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            pointSize: 24,
            weight: .semibold,
        )
        return configuration
    }

    var showsIndicator: Bool {
        get { !indicator.isHidden }
        set { indicator.isHidden = !newValue }
    }

    func setSymbol(_ symbol: String) {
        guard configuration?.image != UIImage(systemName: symbol) else { return }
        configuration?.image = UIImage(systemName: symbol)
    }

    /// The menu is built when it opens, so it always shows the current state.
    func setMenu(_ sections: @escaping () -> [PlayerMenuSection]) {
        menu = UIMenu(children: [UIDeferredMenuElement.uncached { completion in
            completion(PlayerMenuBuilder.elements(sections()))
        }])
        showsMenuAsPrimaryAction = true
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?,
    ) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        onMenuPresentationChange?(true)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?,
    ) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        guard let animator else {
            onMenuPresentationChange?(false)
            return
        }
        // The menu hands the focus back to this button as it closes, so a layer an action opened takes it after.
        animator.addCompletion { [weak self] in self?.onMenuPresentationChange?(false) }
    }
}

enum PlayerMenuBuilder {
    static func elements(_ sections: [PlayerMenuSection]) -> [UIMenuElement] {
        sections.map { section in
            UIMenu(title: section.title ?? "", options: .displayInline, children: section.options.map(element))
        }
    }

    private static func element(_ option: PlayerMenuOption) -> UIMenuElement {
        let image = option.systemImage.flatMap { UIImage(systemName: $0) }
        if case let .submenu(sections) = option.kind, !option.isDisabled {
            return UIMenu(title: option.title, subtitle: option.subtitle, image: image, children: elements(sections))
        }
        let action = UIAction(title: option.title, subtitle: option.subtitle, image: image) { _ in
            option.perform()
        }
        if option.isDisabled {
            action.attributes.insert(.disabled)
        }
        switch option.kind {
        case let .choice(isSelected):
            action.state = isSelected ? .on : .off
        case let .toggle(isOn):
            action.state = isOn ? .on : .off
        case .submenu, .action:
            break
        }
        return action
    }
}
