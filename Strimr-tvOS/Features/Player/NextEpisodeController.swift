import SwiftUI
import UIKit

/// Shown once an episode has ended, over the whole screen.
final class NextEpisodeController: UIViewController, PlayerPromptScreen {
    let prompt: PlayerPrompt

    private static let margin: CGFloat = 80
    private static let stillSize = CGSize(width: 640, height: 360)
    private static let textWidth: CGFloat = 960
    private static let pictureFade: TimeInterval = 0.6

    private let chrome: PlayerChrome
    private let environment: EnvironmentValues
    private let backdropView = UIImageView()
    private let stillView = UIImageView()
    private let textView = MediaHeroTextView()
    private let playButton = CountdownButton(configuration: HeroButtonStyle.play)
    private let closeButton = UIButton(configuration: HeroButtonStyle.muted())
    private let playColor = PlayButtonColorLoader()
    private var tasks: [Task<Void, Never>] = []

    init(chrome: PlayerChrome, prompt: PlayerPrompt, environment: EnvironmentValues) {
        self.chrome = chrome
        self.prompt = prompt
        self.environment = environment
        super.init(nibName: nil, bundle: nil)
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        tasks.forEach { $0.cancel() }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [playButton]
    }

    private var presentation: NextEpisodePresentation {
        chrome.session.nextEpisodePresentation
    }

    private var spoilerProtection: SpoilerProtectionLevel {
        environment[SettingsManager.self]?.interface.spoilerProtection ?? .off
    }

    private var isRightToLeft: Bool {
        view.effectiveUserInterfaceLayoutDirection == .rightToLeft
    }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        backdropView.frame = view.bounds
        backdropView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backdropView.contentMode = .scaleAspectFill
        backdropView.alpha = 0
        view.addSubview(backdropView)

        stillView.contentMode = .scaleAspectFill
        stillView.clipsToBounds = true
        stillView.backgroundColor = UIColor(white: 0.12, alpha: 1)
        stillView.layer.cornerRadius = 24
        stillView.layer.cornerCurve = .continuous
        // Dark pictures would lose their edge on the dark backdrop.
        stillView.layer.borderWidth = 1
        stillView.layer.borderColor = UIColor(white: 1, alpha: 0.12).cgColor
        stillView.widthAnchor.constraint(equalToConstant: Self.stillSize.width).isActive = true
        stillView.heightAnchor.constraint(equalToConstant: Self.stillSize.height).isActive = true

        PlayerPromptStyle.configure(playButton, title: String(localized: "player.nextEpisode.playNow"))
        PlayerPromptStyle.configure(closeButton, title: String(localized: "player.nextEpisode.close"))
        playButton.addAction(
            UIAction { [session = chrome.session] _ in session.playNextEpisode() }, for: .primaryActionTriggered,
        )
        closeButton.addAction(UIAction { [weak self] _ in self?.close() }, for: .primaryActionTriggered)

        textView.keepsFocusRoom = false
        textView.widthAnchor.constraint(equalToConstant: Self.textWidth).isActive = true
        let content = UIStackView(arrangedSubviews: [
            stillView, PlayerPromptStyle.column(text: textView, buttons: [playButton, closeButton]),
        ])
        content.alignment = .bottom
        content.spacing = 56
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.margin),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.margin),
        ])

        guard let media = presentation.nextMedia else { return }
        showText(of: media)
        let services = chrome.viewModel.artworkServices
        let still = MediaImageViewModel(services: services, artworkKind: .art, media: media, level: spoilerProtection)
        stillView.isHidden = still?.artworkPath == nil
        tasks = [
            Task { [weak self] in await self?.loadStill(still) },
            Task { [weak self] in
                await self?.loadBackdrop(of: media, stillPath: still?.artworkPath, services: services)
            },
        ]
        playColor.load(for: media, environment: environment, isRightToLeft: isRightToLeft) { [weak self] in
            self?.applyPlayColor()
        }
        applyPlayColor()
        startCountdown()
    }

    private func applyPlayColor() {
        guard let color = playColor.color else { return }
        playButton.configuration?.baseBackgroundColor = color
    }

    // MARK: Content

    private func showText(of media: MediaItem) {
        let isEpisode = media.type == .episode
        let facts = isEpisode ? [media.primaryLabel, media.tertiaryLabel] : [media.year.map(String.init)]
        textView.show(
            eyebrow: String(localized: "player.nextEpisode.upNext"),
            title: isEpisode ? media.spoilerSafeTitle(at: spoilerProtection) : media.primaryLabel,
            facts: (facts + [media.duration?.mediaDurationText()]).compactMap(\.self).joined(separator: " · "),
            summary: media.shouldHideSpoilerSummary(at: spoilerProtection) ? nil : media.summary,
        )
    }

    private func loadStill(_ model: MediaImageViewModel?) async {
        await model?.load()
        guard let resource = model?.resource,
              let pixelSize = ArtworkPixelSize(displaySize: Self.stillSize, scale: scale),
              let image = await ArtworkResourceView.uiImage(for: resource, pixelSize: pixelSize), !Task.isCancelled
        else { return }
        UIView.transition(with: stillView, duration: 0.25, options: .transitionCrossDissolve) {
            self.stillView.image = image
        }
    }

    /// Its top takes the colours of the show's artwork and its bottom those of the episode, like the show's page.
    private func loadBackdrop(of media: MediaItem, stillPath: String?, services: MediaServices?) async {
        let artwork = HeroArtwork(media: media, spoilerProtection: spoilerProtection)
        async let picture = artwork.picture(services: services)
        async let colors = artwork.colors(withEpisode: stillPath, services: services)
        let image = await NextEpisodeBackdropRenderer.image(
            artwork: picture, colors: colors.map { UIColor($0) }, size: view.bounds.size, scale: scale,
            isRightToLeft: isRightToLeft,
        )
        guard !Task.isCancelled else { return }
        backdropView.image = image
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : Self.pictureFade) {
            self.backdropView.alpha = 1
        }
    }

    private var scale: CGFloat {
        traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
    }

    // MARK: Countdown

    private func startCountdown() {
        guard let seconds = presentation.remainingSeconds else { return }
        playButton.startCountdown(seconds: seconds)
        playButton.accessibilityValue = String(localized: "player.nextEpisode.playingIn \(seconds)")
        presentation.startCountdown { [session = chrome.session] in await session.startPlayback(using: $0) }
    }

    /// Whoever moves to another button wants to decide on their own.
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard context.nextFocusedView === closeButton else { return }
        presentation.cancelCountdown()
        playButton.accessibilityValue = nil
        coordinator.addCoordinatedAnimations { [playButton] in
            playButton.stopCountdown()
        }
    }

    func stop() {
        presentation.cancelCountdown()
    }

    private func close() {
        presentation.cancel()
        chrome.session.close()
    }
}

private extension MediaImageViewModel {
    convenience init?(
        services: MediaServices?, artworkKind: ArtworkKind, media: MediaItem, level: SpoilerProtectionLevel,
    ) {
        guard let services else { return nil }
        self.init(services: services, artworkKind: artworkKind, media: .playable(media))
        spoilerProtection = level
    }
}
