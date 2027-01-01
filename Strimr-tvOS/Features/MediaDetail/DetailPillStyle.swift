import UIKit

/// The small buttons below Play: filled where they offer a choice, an outline of the same size where they only inform.
enum DetailPillStyle {
    private static let height: CGFloat = 48
    private static let inset: CGFloat = 21
    private static let font = UIFont.systemFont(ofSize: 22, weight: .semibold)
    private static let label = UIColor(white: 1, alpha: 0.9)
    private static let mutedLabel = HeroButtonStyle.mutedLabel
    /// A grey that shows on the dark button and on the white focused one.
    private static let separator = UIColor(white: 0.55, alpha: 1)

    static func setHeight(of button: UIButton) {
        button.heightAnchor.constraint(equalToConstant: height).isActive = true
    }

    static func show(_ title: String?, on pill: UIButton, isChangeable: Bool = true, isMuted: Bool = false) {
        guard var configuration = pill.configuration else { return }
        configuration.indicator = isChangeable ? .popup : .none
        configuration.baseBackgroundColor = isChangeable ? HeroButtonStyle.mutedFill : .clear
        configuration.background.strokeColor = isChangeable ? .clear : UIColor(white: 1, alpha: 0.18)
        configuration.background.strokeWidth = isChangeable ? 0 : 1
        letter(&configuration, title: title, isMuted: isMuted || !isChangeable)
        pill.configuration = configuration
        pill.isUserInteractionEnabled = isChangeable
        pill.accessibilityTraits = isChangeable ? .button : .staticText
        pill.accessibilityValue = title
    }

    static func letter(_ configuration: inout UIButton.Configuration, title: String?, isMuted: Bool) {
        configuration.baseForegroundColor = isMuted ? mutedLabel : label
        configuration.attributedTitle = title.map(attributed)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            pointSize: font.pointSize * 0.75, weight: .semibold,
        )
        let muted = UIConfigurationColorTransformer { $0.withAlphaComponent(0.7) }
        configuration.imageColorTransformer = muted
        configuration.indicatorColorTransformer = muted
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: inset, bottom: 0, trailing: inset)
    }

    private static func attributed(_ title: String) -> AttributedString {
        var text = AttributedString()
        for (index, part) in title.components(separatedBy: " · ").enumerated() {
            if index > 0 {
                var dot = AttributedString(" · ")
                dot.foregroundColor = separator
                text += dot
            }
            text += AttributedString(part)
        }
        text.font = font
        return text
    }
}
