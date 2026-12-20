import UIKit

/// The sync and zoom bars: they step one value over the playing picture, so each step shows its effect right away.
final class PlayerAdjustmentBarController: UIViewController {
    let bar: PlayerAdjustmentBar

    private let chrome: PlayerChrome
    private let symbolView = UIImageView()
    private let titleLabel = UILabel()
    private let resetButton = UIButton(configuration: .bordered())
    private let doneButton = UIButton(configuration: .bordered())
    private let valueLabel = UILabel()
    private let captionLabel = UILabel()
    private let headerGuide = UIFocusGuide()
    private var stepButtons: [(step: Step, button: PlayerStepButton)] = []

    private struct Step {
        let direction: Int
        let coarse: Bool
    }

    init(chrome: PlayerChrome, bar: PlayerAdjustmentBar) {
        self.chrome = chrome
        self.bar = bar
        super.init(nibName: nil, bundle: nil)
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        let preferred = stepButtons.first { $0.step.direction > 0 && !$0.step.coarse && $0.button.isEnabled }
            ?? stepButtons.first { $0.button.isEnabled }
        return [preferred?.button ?? doneButton]
    }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        let shape = UIView()
        shape.layer.cornerRadius = 28
        shape.layer.cornerCurve = .continuous
        shape.clipsToBounds = true
        shape.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(shape)
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowOpacity = 0.35
        view.layer.shadowRadius = 30
        view.layer.shadowOffset = CGSize(width: 0, height: 8)

        let surface: UIView
        if UIAccessibility.isReduceTransparencyEnabled {
            surface = UIView()
            surface.backgroundColor = UIColor.black.withAlphaComponent(0.88)
        } else {
            let glass = UIGlassEffect()
            glass.tintColor = UIColor.black.withAlphaComponent(0.5)
            surface = UIVisualEffectView(effect: glass)
        }
        surface.translatesAutoresizingMaskIntoConstraints = false
        shape.addSubview(surface)

        let headerRow = makeHeaderRow()
        let content = UIStackView(arrangedSubviews: [headerRow, makeStepperRow()])
        content.axis = .vertical
        content.spacing = 20
        content.translatesAutoresizingMaskIntoConstraints = false
        shape.addSubview(content)

        NSLayoutConstraint.activate([
            shape.topAnchor.constraint(equalTo: view.topAnchor),
            shape.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            shape.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            shape.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            surface.topAnchor.constraint(equalTo: shape.topAnchor),
            surface.bottomAnchor.constraint(equalTo: shape.bottomAnchor),
            surface.leadingAnchor.constraint(equalTo: shape.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: shape.trailingAnchor),
            content.topAnchor.constraint(equalTo: shape.topAnchor, constant: 24),
            content.bottomAnchor.constraint(equalTo: shape.bottomAnchor, constant: -24),
            content.leadingAnchor.constraint(equalTo: shape.leadingAnchor, constant: 36),
            content.trailingAnchor.constraint(equalTo: shape.trailingAnchor, constant: -36),
        ])

        // Up from the buttons on the left finds nothing above them, since tvOS doesn't move focus diagonally.
        view.addLayoutGuide(headerGuide)
        NSLayoutConstraint.activate([
            headerGuide.leadingAnchor.constraint(equalTo: headerRow.leadingAnchor),
            headerGuide.trailingAnchor.constraint(equalTo: resetButton.leadingAnchor),
            headerGuide.topAnchor.constraint(equalTo: headerRow.topAnchor),
            headerGuide.bottomAnchor.constraint(equalTo: headerRow.bottomAnchor),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        view.layer.shadowPath = UIBezierPath(roundedRect: view.bounds, cornerRadius: 28).cgPath
    }

    private func makeHeaderRow() -> UIView {
        let headerFont = Self.font(.callout, weight: .semibold)
        symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: headerFont)
        symbolView.tintColor = .label
        titleLabel.font = headerFont
        titleLabel.textColor = .label
        let label = UIStackView(arrangedSubviews: [symbolView, titleLabel])
        label.spacing = 12
        label.alignment = .center

        var reset = UIButton.Configuration.bordered()
        reset.image = UIImage(systemName: "arrow.counterclockwise")
        reset.cornerStyle = .capsule
        resetButton.configuration = reset
        resetButton.accessibilityLabel = String(localized: "player.settings.sync.reset")
        resetButton.addAction(UIAction { [weak self] _ in self?.reset() }, for: .primaryActionTriggered)

        var done = UIButton.Configuration.bordered()
        done.title = String(localized: "common.actions.done")
        done.cornerStyle = .capsule
        done.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = Self.font(.body, weight: .semibold)
            return attributes
        }
        doneButton.configuration = done
        doneButton.addAction(
            UIAction { [weak self] _ in self?.chrome.closeAdjustmentBar() },
            for: .primaryActionTriggered,
        )

        let spacer = UIView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = UIStackView(arrangedSubviews: [label, spacer, resetButton, doneButton])
        row.spacing = 32
        row.alignment = .center
        return row
    }

    private func makeStepperRow() -> UIView {
        let steps: [Step] = switch bar {
        case .offset: [
                Step(direction: -1, coarse: true),
                Step(direction: -1, coarse: false),
                Step(direction: 1, coarse: false),
                Step(direction: 1, coarse: true),
            ]
        case .zoom: [Step(direction: -1, coarse: false), Step(direction: 1, coarse: false)]
        }
        stepButtons = steps.map { step in
            let button = PlayerStepButton()
            button.onStep = { [weak self] in self?.perform(step) }
            return (step, button)
        }

        valueLabel.font = Self.monospacedDigits(Self.font(.title3, weight: .semibold))
        valueLabel.textAlignment = .center
        captionLabel.font = .preferredFont(forTextStyle: .caption1)
        captionLabel.textColor = .secondaryLabel
        captionLabel.textAlignment = .center
        captionLabel.adjustsFontSizeToFitWidth = true
        captionLabel.minimumScaleFactor = 0.7
        let value = UIStackView(arrangedSubviews: [valueLabel, captionLabel])
        value.axis = .vertical
        value.spacing = 2
        value.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true

        let buttons = stepButtons.map(\.button)
        let half = buttons.count / 2
        let row = UIStackView(arrangedSubviews: Array(buttons[..<half]) + [value] + Array(buttons[half...]))
        row.spacing = 20
        row.alignment = .center
        return row
    }

    // MARK: Updates

    override func updateProperties() {
        super.updateProperties()
        switch bar {
        case let .offset(kind): updateOffset(kind)
        case .zoom: updateZoom()
        }
        let canReset = resetButton.isEnabled
        headerGuide.preferredFocusEnvironments = [canReset ? resetButton : doneButton]
        resetButton.alpha = canReset ? 1 : 0.35
    }

    private func updateOffset(_ kind: PlaybackOffsetKind) {
        let controller = chrome.playerController
        let milliseconds = offsetMilliseconds(kind)
        let availability = offsetAvailability(kind)
        titleLabel.text = kind.title
        symbolView.image = UIImage(systemName: kind.systemImage)
        valueLabel.text = PlaybackOffsetFormatter.string(milliseconds: milliseconds)
        valueLabel.textColor = milliseconds == 0 ? .secondaryLabel : .label
        captionLabel.text = Self.caption(
            availability.message
                ?? (kind == .audio && controller.isApplyingAudioDelay
                    ? String(localized: "player.settings.sync.applying")
                    : kind.directionLabel(milliseconds: milliseconds)),
        )
        resetButton.isEnabled = availability.isAvailable && milliseconds != 0

        let offset = PlaybackOffset(milliseconds: milliseconds)
        for (step, button) in stepButtons {
            let stepMilliseconds = step.direction * kind.range.stepMilliseconds(coarse: step.coarse)
            button.title = PlaybackOffsetFormatter.stepLabel(milliseconds: stepMilliseconds, kind: kind)
            button.accessibilityLabel = kind.directionLabel(milliseconds: stepMilliseconds)
            button.accessibilityValue = PlaybackOffsetFormatter.string(milliseconds: stepMilliseconds)
            button.isEnabled = availability.isAvailable && kind.range.canStep(offset, direction: step.direction)
        }
    }

    private func updateZoom() {
        let zoom = chrome.playerController.videoZoom
        let fillScale = chrome.videoFillScale
        titleLabel.text = String(localized: "player.settings.display.zoom")
        symbolView.image = UIImage(systemName: zoom.feedbackSystemImage)
        valueLabel.text = zoom.feedbackTitle(fillScale: fillScale)
        valueLabel.textColor = .label
        // Fit and fill are named, so their scale goes underneath.
        captionLabel.text = Self.caption(
            zoom.persistedMode == nil ? nil : VideoZoom.percentText(scale: zoom.scale(fillScale: fillScale)),
        )
        resetButton.isEnabled = zoom != resetZoom

        for (step, button) in stepButtons {
            let next = zoom.stepped(by: step.direction, fillScale: fillScale)
            button.title = step.direction > 0 ? "+" : "−"
            button.accessibilityLabel = String(
                localized: step.direction > 0 ? "player.settings.display.zoomIn" : "player.settings.display.zoomOut",
            )
            button.accessibilityValue = next.feedbackTitle(fillScale: fillScale)
            button.isEnabled = next != zoom
        }
    }

    /// Kept in the layout when empty, so the buttons don't jump.
    private static func caption(_ text: String?) -> String {
        text ?? " "
    }

    // MARK: Actions

    private var resetZoom: VideoZoom {
        VideoZoom(chrome.settings.videoScaleMode)
    }

    private func offsetMilliseconds(_ kind: PlaybackOffsetKind) -> Int {
        switch kind {
        case .audio: chrome.playerController.audioDelayMilliseconds
        case .subtitles: chrome.playerController.subtitleDelayMilliseconds
        }
    }

    private func offsetAvailability(_ kind: PlaybackOffsetKind) -> PlaybackOffsetAvailability {
        switch kind {
        case .audio: chrome.playerController.audioDelayAvailability
        case .subtitles: chrome.playerController
            .subtitleDelayAvailability(burnsSubtitles: chrome.viewModel.burnsSubtitles)
        }
    }

    /// Reads the player rather than the shown value, since a held button keeps stepping between updates.
    private func perform(_ step: Step) {
        switch bar {
        case let .offset(kind):
            let current = PlaybackOffset(milliseconds: offsetMilliseconds(kind))
            let stepped = kind.range.stepped(current, by: step.direction, coarse: step.coarse)
            chrome.setPlaybackOffset(kind, milliseconds: stepped.milliseconds)
        case .zoom:
            let zoom = chrome.playerController.videoZoom
            chrome.previewVideoZoom(zoom.stepped(by: step.direction, fillScale: chrome.videoFillScale))
        }
    }

    private func reset() {
        switch bar {
        case let .offset(kind): chrome.setPlaybackOffset(kind, milliseconds: 0)
        case .zoom: chrome.previewVideoZoom(resetZoom)
        }
    }

    // MARK: Fonts

    private static func font(_ style: UIFont.TextStyle, weight: UIFont.Weight) -> UIFont {
        let size = UIFont.preferredFont(forTextStyle: style).pointSize
        return .systemFont(ofSize: size, weight: weight)
    }

    fileprivate static func monospacedDigits(_ font: UIFont) -> UIFont {
        .monospacedDigitSystemFont(ofSize: font.pointSize, weight: font.weight)
    }
}

private extension UIFont {
    var weight: UIFont.Weight {
        let traits = fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        return (traits?[.weight] as? CGFloat).map { UIFont.Weight($0) } ?? .regular
    }
}

/// Steps once on press, then repeats while the remote's select button is held, faster and faster.
private final class PlayerStepButton: UIButton {
    var onStep: (() -> Void)?
    private var repeatTask: Task<Void, Never>?

    var title: String? {
        get { configuration?.title }
        set {
            guard configuration?.title != newValue else { return }
            configuration?.title = newValue
        }
    }

    init() {
        super.init(frame: .zero)
        var configuration = UIButton.Configuration.bordered()
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 20, leading: 32, bottom: 20, trailing: 32)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = PlayerAdjustmentBarController.monospacedDigits(.preferredFont(forTextStyle: .headline))
            return attributes
        }
        self.configuration = configuration
        widthAnchor.constraint(greaterThanOrEqualToConstant: 136).isActive = true
        configurationUpdateHandler = { button in
            button.alpha = button.isEnabled ? 1 : 0.35
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isEnabled: Bool {
        didSet {
            if !isEnabled {
                stopRepeating()
            }
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .select }) {
            startRepeating()
        }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .select }) {
            stopRepeating()
        }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        stopRepeating()
        super.pressesCancelled(presses, with: event)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if context.previouslyFocusedItem === self {
            stopRepeating()
        }
    }

    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        onStep?()
        return true
    }

    private func startRepeating() {
        guard repeatTask == nil, isEnabled else { return }
        onStep?()
        repeatTask = Task { @MainActor [weak self] in
            var index = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: PlaybackOffsetRepeat.interval(beforeRepeat: index))
                guard !Task.isCancelled, let self, isEnabled else { return }
                onStep?()
                index += 1
            }
        }
    }

    private func stopRepeating() {
        repeatTask?.cancel()
        repeatTask = nil
    }
}
