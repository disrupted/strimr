import SwiftUI
import UIKit

enum PlayerPrompt: Equatable {
    case nextEpisode
    case sleepTimer
}

final class PlayerPromptController: UIViewController {
    let prompt: PlayerPrompt

    private let chrome: PlayerChrome
    private let settings: SettingsManager?
    private let card = UIView()
    private let artworkView = UIImageView()
    private let eyebrowLabel = UILabel()
    private let headlineLabel = UILabel()
    private let titleLabel = UILabel()
    private let factsLabel = UILabel()
    private let countdownLabel = UILabel()
    private let primaryButton = UIButton(configuration: .bordered())
    private let secondaryButton = UIButton(configuration: .bordered())
    private var artworkTask: Task<Void, Never>?
    private var artworkMediaID: String?
    private var countdownGeneration: Int?
    private var countdownTimer: Timer?

    private static let artworkWidth: CGFloat = 300

    init(chrome: PlayerChrome, prompt: PlayerPrompt, settings: SettingsManager?) {
        self.chrome = chrome
        self.prompt = prompt
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        artworkTask?.cancel()
        countdownTimer?.invalidate()
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [primaryButton]
    }

    private var session: PlayerSession {
        chrome.session
    }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Color.overlayScrim)

        card.layer.cornerRadius = LayoutMetrics.overlayCornerRadius
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)
        let surface: UIView
        if UIAccessibility.isReduceTransparencyEnabled {
            surface = UIView()
            surface.backgroundColor = UIColor.black.withAlphaComponent(0.88)
        } else {
            let glass = UIGlassEffect()
            glass.tintColor = UIColor.black.withAlphaComponent(0.5)
            surface = UIVisualEffectView(effect: glass)
        }
        surface.frame = card.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        card.addSubview(surface)

        let primary = UIColor(Color.textPrimary)
        let secondary = UIColor(Color.textSecondary)
        eyebrowLabel.textColor = secondary
        headlineLabel.font = .systemFont(ofSize: 36, weight: .semibold)
        headlineLabel.textColor = primary
        headlineLabel.numberOfLines = 2
        titleLabel.font = .systemFont(ofSize: 38, weight: .bold)
        titleLabel.textColor = primary
        titleLabel.numberOfLines = 2
        factsLabel.font = .systemFont(ofSize: 24)
        factsLabel.textColor = secondary
        countdownLabel.font = .monospacedDigitSystemFont(ofSize: 24, weight: .medium)
        countdownLabel.textColor = secondary
        let details = UIStackView(arrangedSubviews: [
            eyebrowLabel, headlineLabel, titleLabel, factsLabel, countdownLabel,
        ])
        details.axis = .vertical
        details.alignment = .leading
        details.spacing = 6

        primaryButton.addAction(UIAction { [weak self] _ in self?.performPrimary() }, for: .primaryActionTriggered)
        secondaryButton.addAction(
            UIAction { [weak self] _ in self?.performSecondary() },
            for: .primaryActionTriggered,
        )
        let actions = UIStackView(arrangedSubviews: [primaryButton, secondaryButton, UIView()])
        actions.spacing = 24

        let column = UIStackView(arrangedSubviews: [details, actions])
        column.axis = .vertical
        column.alignment = .fill
        column.spacing = 18

        artworkView.contentMode = .scaleAspectFill
        artworkView.clipsToBounds = true
        artworkView.backgroundColor = UIColor(white: 0.12, alpha: 1)
        artworkView.layer.cornerRadius = LayoutMetrics.cardCornerRadius
        artworkView.layer.cornerCurve = .continuous
        artworkView.isHidden = prompt != .nextEpisode
        let content = UIStackView(arrangedSubviews: [artworkView, column])
        content.spacing = 28
        content.alignment = .center
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)

        let maxWidth: CGFloat = prompt == .nextEpisode ? 1100 : 800
        let fullWidth = card.widthAnchor.constraint(equalToConstant: maxWidth)
        fullWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -48),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 60),
            fullWidth,
            artworkView.widthAnchor.constraint(equalToConstant: Self.artworkWidth),
            artworkView.heightAnchor.constraint(equalTo: artworkView.widthAnchor, multiplier: 9 / 16),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 30),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -30),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 30),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -30),
        ])
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        countdownTimer?.invalidate()
        countdownTimer = nil
    }

    private static func eyebrow(_ text: String, symbol: String? = nil) -> NSAttributedString {
        let font = UIFont.systemFont(ofSize: 18, weight: .semibold)
        let result = NSMutableAttributedString()
        if let symbol, let image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(font: font),
        )?.withRenderingMode(.alwaysTemplate) {
            result.append(NSAttributedString(attachment: NSTextAttachment(image: image)))
            result.append(NSAttributedString(string: "  "))
        }
        result.append(NSAttributedString(string: text.uppercased(with: .current), attributes: [.kern: 1.2]))
        result.addAttribute(.font, value: font, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func button(_ title: String, symbol: String?) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.bordered()
        configuration.title = title
        configuration.image = symbol.flatMap { UIImage(systemName: $0) }
        configuration.imagePadding = 12
        configuration.cornerStyle = .capsule
        return configuration
    }

    // MARK: Updates

    override func updateProperties() {
        super.updateProperties()
        switch prompt {
        case .nextEpisode: updateNextEpisode()
        case .sleepTimer: updateSleepTimer()
        }
    }

    private func updateNextEpisode() {
        let presentation = session.nextEpisodePresentation
        eyebrowLabel.attributedText = Self.eyebrow(String(localized: "player.nextEpisode.upNext"))
        primaryButton.configuration = Self.button(String(localized: "player.nextEpisode.playNow"), symbol: "play.fill")
        secondaryButton.configuration = Self.button(String(localized: "player.nextEpisode.close"), symbol: nil)
        let media = presentation.nextMedia
        headlineLabel.text = media?.primaryLabel
        titleLabel.text = media?.spoilerSafeTitle(at: settings?.interface.spoilerProtection ?? .off)
        factsLabel.text = [media?.tertiaryLabel, media?.duration?.mediaDurationText()]
            .compactMap(\.self)
            .joined(separator: " · ")
        countdownLabel.text = presentation.remainingSeconds.map {
            String(localized: "player.nextEpisode.playingIn \($0)")
        }
        for label in [headlineLabel, titleLabel, factsLabel, countdownLabel] {
            label.isHidden = label.text?.isEmpty ?? true
        }
        loadArtwork(media)

        // Every new next item gets its own countdown, which ends with the prompt.
        if presentation.isPresented, countdownGeneration != presentation.generation {
            countdownGeneration = presentation.generation
            presentation.startCountdown { [session] in await session.startPlayback(using: $0) }
        }
    }

    private func updateSleepTimer() {
        eyebrowLabel.attributedText = Self.eyebrow(
            String(localized: "player.sleepTimer.title"),
            symbol: "moon.zzz.fill",
        )
        titleLabel.text = String(localized: "player.sleepTimer.prompt.title")
        primaryButton.configuration = Self.button(
            String(localized: "player.sleepTimer.prompt.continue"),
            symbol: "play.fill",
        )
        secondaryButton.configuration = Self.button(
            String(localized: "player.sleepTimer.prompt.pause"),
            symbol: "pause.fill",
        )
        headlineLabel.isHidden = true
        factsLabel.isHidden = true
        updateSleepCountdown()
        if countdownTimer == nil {
            countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateSleepCountdown() }
            }
        }
    }

    private func updateSleepCountdown() {
        guard let deadline = session.sleepTimer.promptDeadline else {
            countdownLabel.isHidden = true
            return
        }
        let remaining = max(Int(deadline.timeIntervalSinceNow.rounded(.up)), 0)
        countdownLabel.text = String(localized: "player.sleepTimer.prompt.pausingIn \(remaining)")
        countdownLabel.isHidden = false
    }

    private func loadArtwork(_ media: MediaItem?) {
        guard media?.id != artworkMediaID else { return }
        artworkMediaID = media?.id
        artworkTask?.cancel()
        artworkView.image = nil
        guard let media, let services = chrome.viewModel.artworkServices else { return }
        let model = MediaImageViewModel(services: services, artworkKind: .art, media: .playable(media))
        if let interface = settings?.interface {
            model.spoilerProtection = interface.spoilerProtection
        }
        let size = CGSize(width: Self.artworkWidth, height: Self.artworkWidth * 9 / 16)
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        artworkTask = Task { [weak self] in
            await model.load()
            guard let resource = model.resource,
                  let pixelSize = ArtworkPixelSize(displaySize: size, scale: scale),
                  let image = await ArtworkResourceView.uiImage(for: resource, pixelSize: pixelSize),
                  !Task.isCancelled, let self, artworkMediaID == media.id
            else { return }
            artworkView.image = image
        }
    }

    // MARK: Actions

    private func performPrimary() {
        switch prompt {
        case .nextEpisode:
            guard let next = session.nextEpisodePresentation.playNow() else { return }
            Task { [session] in await session.startPlayback(using: next) }
        case .sleepTimer:
            session.sleepTimer.continueAfterPrompt()
        }
    }

    private func performSecondary() {
        switch prompt {
        case .nextEpisode:
            session.nextEpisodePresentation.cancel()
            session.close()
        case .sleepTimer:
            session.sleepTimer.pauseNow()
        }
    }

    /// The countdown belongs to the shown prompt, so a prompt that goes away stops it.
    func stop() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        if prompt == .nextEpisode {
            session.nextEpisodePresentation.cancelCountdown()
        }
    }
}
