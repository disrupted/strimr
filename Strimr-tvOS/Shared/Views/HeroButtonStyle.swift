import SwiftUI
import UIKit

enum HeroButtonStyle {
    static let height: CGFloat = 60
    static let mutedFill = UIColor(white: 1, alpha: 0.07)
    static let mutedLabel = UIColor(white: 1, alpha: 0.7)
    static let pickerMaxWidth: CGFloat = 760

    /// No glass at rest: on tvOS a button turns into Liquid Glass when it takes focus.
    static var play: UIButton.Configuration {
        var configuration = UIButton.Configuration.borderedProminent()
        configuration.baseBackgroundColor = playColor(from: [], isRightToLeft: false)
        configuration.baseForegroundColor = .white
        configuration.image = UIImage(systemName: "play.fill")
        configuration.imagePadding = 12
        return configuration
    }

    static func muted(symbol: String? = nil) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.bordered()
        configuration.baseBackgroundColor = mutedFill
        configuration.image = symbol.flatMap { UIImage(systemName: $0) }
        configuration.imagePadding = 12
        return configuration
    }

    static var roundConfiguration: UIButton.Configuration {
        var configuration = UIButton.Configuration.plain()
        configuration.baseForegroundColor = mutedLabel
        configuration.cornerStyle = .capsule
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            pointSize: 22, weight: .semibold,
        )
        return configuration
    }

    static func round() -> UIButton {
        let button = UIButton(configuration: roundConfiguration)
        sizeRound(button)
        return button
    }

    static func sizeRound(_ button: UIButton) {
        button.widthAnchor.constraint(equalToConstant: height).isActive = true
        button.heightAnchor.constraint(equalToConstant: height).isActive = true
    }

    /// tvOS has no pop-up button style, so the indicator marks the choice.
    static func picker(symbol: String?, size: UIButton.Configuration.Size = .mini) -> UIButton {
        var configuration = UIButton.Configuration.bordered()
        configuration.baseBackgroundColor = mutedFill
        configuration.buttonSize = size
        configuration.cornerStyle = .capsule
        configuration.image = symbol.flatMap { UIImage(systemName: $0) }
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(scale: .small)
        configuration.imagePadding = 8
        configuration.indicator = .popup
        configuration.titleLineBreakMode = .byTruncatingTail
        let button = UIButton(configuration: configuration)
        button.showsMenuAsPrimaryAction = true
        button.widthAnchor.constraint(lessThanOrEqualToConstant: pickerMaxWidth).isActive = true
        return button
    }

    static func playColor(from colors: [UIColor], isRightToLeft: Bool) -> UIColor {
        let backdrop = HeroBackdropRenderer.headerColor(
            glowColors: colors,
            background: UIColor(named: "Background") ?? .black,
            isRightToLeft: isRightToLeft,
        )
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        backdrop.getRed(&red, green: &green, blue: &blue, alpha: nil)
        let fill = PlayButtonTone.fill(over: PlayButtonTone.RGB(red: red, green: green, blue: blue))
        return UIColor(red: fill.red, green: fill.green, blue: fill.blue, alpha: PlayButtonTone.opacity)
    }
}

/// Finds the Play fill that suits the backdrop of an item.
final class PlayButtonColorLoader {
    /// Nil until the artwork is sampled.
    private(set) var color: UIColor?
    private var key: String?
    private var task: Task<Void, Never>?

    func load(
        for media: MediaItem,
        environment: EnvironmentValues,
        isRightToLeft: Bool,
        onChange: @escaping () -> Void,
    ) {
        load(
            for: HeroArtwork(
                media: media,
                spoilerProtection: environment[SettingsManager.self]?.interface.spoilerProtection ?? .off,
            ),
            environment: environment,
            isRightToLeft: isRightToLeft,
            onChange: onChange,
        )
    }

    func load(
        for artwork: HeroArtwork,
        environment: EnvironmentValues,
        isRightToLeft: Bool,
        onChange: @escaping () -> Void,
    ) {
        let key = "\(artwork.key)-\(isRightToLeft)"
        guard key != self.key else { return }
        self.key = key
        task?.cancel()
        task = nil
        let services = artwork.services(
            registry: environment[ServerRegistry.self], scoped: environment[MediaServices.self],
        )
        if let cached = artwork.cachedColors(services: services) {
            color = HeroButtonStyle.playColor(from: cached.map { UIColor($0) }, isRightToLeft: isRightToLeft)
            return
        }
        color = nil
        task = Task { [weak self] in
            let colors = await artwork.colors(services: services)
            guard let self, self.key == key else { return }
            color = HeroButtonStyle.playColor(from: colors.map { UIColor($0) }, isRightToLeft: isRightToLeft)
            onChange()
        }
    }
}
