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

    static func muted(symbol: String) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.bordered()
        configuration.baseBackgroundColor = mutedFill
        configuration.image = UIImage(systemName: symbol)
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

/// Finds the Play fill that suits the backdrop of an item, sampling the artwork when the server sends no colours.
final class PlayButtonColorLoader {
    private static let cacheLimit = 64
    private static var cache: [String: UIColor] = [:]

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
        let path = artwork.path
        let key = "\(artwork.key)-\(isRightToLeft)"
        guard key != self.key else { return }
        self.key = key
        task?.cancel()
        task = nil
        if let cached = Self.cache[key] {
            color = cached
            return
        }
        let provided = MediaBackdropGradient.colors(for: artwork.owner).map { UIColor($0) }
        color = HeroButtonStyle.playColor(from: provided, isRightToLeft: isRightToLeft)
        guard provided.count != 4 else { return }
        let services = artwork.services(
            registry: environment[ServerRegistry.self], scoped: environment[MediaServices.self],
        )
        task = Task { [weak self] in
            guard let path, let services,
                  let resource = try? await services.artwork.artwork(path: path, width: 3840, height: 2160),
                  let sampled = try? await ImageCornerColorSampler.colors(from: resource),
                  let self, self.key == key else { return }
            let color = HeroButtonStyle.playColor(from: sampled.map { UIColor($0) }, isRightToLeft: isRightToLeft)
            if Self.cache.count >= Self.cacheLimit {
                Self.cache.removeAll()
            }
            Self.cache[key] = color
            self.color = color
            onChange()
        }
    }
}
