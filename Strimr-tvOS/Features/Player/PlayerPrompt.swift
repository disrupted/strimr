import UIKit

enum PlayerPrompt: Equatable {
    /// Every episode offered next gets a screen of its own.
    case nextEpisode(generation: Int)
    case sleepTimer
}

protocol PlayerPromptScreen: UIViewController {
    var prompt: PlayerPrompt { get }
    /// Ends what the prompt does on its own, once it goes away.
    func stop()
}

/// What the prompts share: the texts of the detail pages over their buttons.
enum PlayerPromptStyle {
    static func configure(_ button: UIButton, title: String) {
        button.configuration?.title = title
        button.configuration?.cornerStyle = .capsule
        button.configuration?.titleLineBreakMode = .byTruncatingTail
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.setContentHuggingPriority(.required, for: .horizontal)
    }

    static func column(text: UIView, buttons: [UIButton]) -> UIStackView {
        let actions = UIStackView(arrangedSubviews: buttons)
        actions.spacing = 24
        let column = UIStackView(arrangedSubviews: [text, actions])
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = 36
        return column
    }
}
