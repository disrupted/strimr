import AetherEngine
import SwiftUI
import UIKit

/// The video player, presented over the app. It owns the remote: every press that the focused control leaves
/// unhandled ends here, so Back always closes the topmost layer and never leaves the app.
final class PlayerViewController: UIViewController, DismissReporting {
    var onDismiss: (() -> Void)?

    private let chrome: PlayerChrome
    private let environment: EnvironmentValues
    private let services: MediaServices
    private let videoContainer = UIView()
    private let videoView = AetherPlayerView()
    private let focusAnchor = PlayerFocusAnchorView()
    private let skipButton = UIButton(configuration: .filled())
    private lazy var videoLayer = host(PlayerVideoOverlayLayer(chrome: chrome))
    private lazy var statisticsLayer = host(PlayerStatisticsLayer(chrome: chrome))
    private lazy var controls = PlayerControlsController(chrome: chrome, environment: hostedEnvironment)
    private lazy var promptLayer = host(PlayerPromptLayer(chrome: chrome))

    private let themeMusicID = UUID()
    private var hasStarted = false
    private var focusContext = FocusContext.controls
    private var presentedAlert: PresentedAlert?
    private var subtitleSearch: UIViewController?
    private var appearancePanel: PanelController?
    private var adjustmentBar: PlayerAdjustmentBarController?
    private var promptController: (any PlayerPromptScreen)?
    private static let nextEpisodeFade: TimeInterval = 0.6
    private var channelPanel: PanelController?
    private let pauseScreenView = PlayerPauseScreenView()
    private var adjustmentBarTop: NSLayoutConstraint?
    private var adjustmentBarBottom: NSLayoutConstraint?
    private var hiddenTouchHandled = false
    private var pressedDuringTouch = false
    private let tapRecognizer = UITapGestureRecognizer()
    private let pressObserver = UITapGestureRecognizer()
    private var wasMenuPresented = false
    private var isBackPressActive = false
    private var notificationObservers: [NSObjectProtocol] = []

    private enum FocusContext: Equatable {
        case controls
        case skip
        case anchor
        case prompt
    }

    private enum PresentedAlert: Equatable {
        case session(PlayerSessionAlert)
        case launchNotice(String)
    }

    init(chrome: PlayerChrome, services: MediaServices, environment: EnvironmentValues) {
        self.chrome = chrome
        self.services = services
        self.environment = environment
        super.init(nibName: nil, bundle: nil)
        // SwiftUI views under the player still update their focus state, which crashes once they leave the window.
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var hostedEnvironment: EnvironmentValues {
        var environment = environment
        environment[MediaServices.self] = services
        return environment
    }

    private func host(_ content: some View) -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: AnyView(content.environment(\.self, hostedEnvironment)))
        controller.view.backgroundColor = .clear
        controller.sizingOptions = []
        return controller
    }

    /// The system's Back gesture dismisses a presentation outright, during the Back press; the player closes its own
    /// layers first instead.
    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        guard isBackPressActive, presentedViewController == nil else {
            super.dismiss(animated: flag, completion: completion)
            return
        }
        isBackPressActive = false
        chrome.handleBack()
    }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        videoContainer.clipsToBounds = true
        videoContainer.addSubview(videoView)
        view.addSubview(videoContainer)
        chrome.playerController.bind(view: videoView)

        embed(videoLayer)
        videoLayer.view.isUserInteractionEnabled = false
        pauseScreenView.alpha = 0
        view.addSubview(pauseScreenView)
        embed(statisticsLayer)
        statisticsLayer.view.isUserInteractionEnabled = false
        view.addSubview(focusAnchor)
        // Focus updates can run before updateProperties, and must already see the anchor the context prefers.
        focusAnchor.isFocusEnabled = { [weak self] in self?.currentFocusContext == .anchor }
        embed(controls)
        configureSkipButton()
        embed(promptLayer)
        configureTransportBar()

        let touch = UIPanGestureRecognizer(target: self, action: #selector(handleHiddenTouch(_:)))
        touch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        touch.allowedPressTypes = []
        touch.cancelsTouchesInView = false
        focusAnchor.addGestureRecognizer(touch)
        configureTapRecognizer()

        chrome.isVoiceOverEnabled = UIAccessibility.isVoiceOverRunning
        let center = NotificationCenter.default
        notificationObservers = [
            center.addObserver(
                forName: UIAccessibility.voiceOverStatusDidChangeNotification,
                object: nil,
                queue: .main,
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.chrome.isVoiceOverEnabled = UIAccessibility.isVoiceOverRunning }
            },
            center
                .addObserver(
                    forName: UIScene.didEnterBackgroundNotification,
                    object: nil,
                    queue: .main,
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.chrome.session.handleScenePhase(.background) }
                },
            center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.chrome.session.handleScenePhase(.active) }
            },
        ]
    }

    private func embed(_ child: UIViewController) {
        addChild(child)
        view.addSubview(child.view)
        child.didMove(toParent: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        ThemeMusicPlayer.shared.beginPlayback(themeMusicID)
        if !hasStarted {
            hasStarted = true
            chrome.start()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed else { return }
        notificationObservers.forEach(NotificationCenter.default.removeObserver)
        notificationObservers = []
        chrome.stop()
        chrome.playerController.unbind(view: videoView)
        ThemeMusicPlayer.shared.endPlayback(themeMusicID)
        onDismiss?()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        videoContainer.frame = bounds
        videoView.bounds = CGRect(origin: .zero, size: bounds.size)
        videoView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        for layer in [
            videoLayer.view, pauseScreenView, statisticsLayer.view, focusAnchor, controls.view, promptLayer.view,
        ] {
            layer?.frame = bounds
        }
        if chrome.videoAreaSize != bounds.size {
            chrome.videoAreaSize = bounds.size
        }
    }

    // MARK: Updates

    override func updateProperties() {
        super.updateProperties()
        let scale = CGFloat(chrome.videoZoomScale)
        if videoView.transform.a != scale {
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.3) {
                self.videoView.transform = CGAffineTransform(scaleX: scale, y: scale)
            }
        }

        let context = currentFocusContext
        let controlsVisible = chrome.controlsVisible
        controls.view.isUserInteractionEnabled = context == .controls
        let controlsAlpha: CGFloat = controlsVisible ? 1 : 0
        if controls.view.alpha != controlsAlpha {
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) {
                self.controls.view.alpha = controlsAlpha
            }
        }
        promptLayer.view.isUserInteractionEnabled = context == .prompt

        let marker = chrome.viewModel.activeSkipMarker
        skipButton.configuration?.title = marker?.skipTitle
        let showsSkip = context == .skip
        if skipButton.isHidden == showsSkip {
            skipButton.isHidden = !showsSkip
        }

        let isMenuPresented = chrome.isMenuPresented
        let menuClosed = wasMenuPresented && !isMenuPresented
        wasMenuPresented = isMenuPresented
        if context != focusContext || (menuClosed && context != .controls) {
            focusContext = context
            DispatchQueue.main.async { [weak self] in
                self?.setNeedsFocusUpdate()
                self?.updateFocusIfNeeded()
            }
        }

        updatePauseScreen()
        updateAdjustmentBar()
        updatePrompt()
        updateLiveChannels()
        updateAlert()
        updateSubtitleSearch()
        updateAppearancePanel()
    }

    private var currentFocusContext: FocusContext {
        let session = chrome.session
        if chrome.adjustmentBar != nil || session.nextEpisodePresentation.isPresented
            || session.sleepTimer.isPromptPresented
        {
            return .prompt
        }
        if chrome.controlsVisible {
            return .controls
        }
        if chrome.viewModel.activeSkipMarker?.skipTitle != nil {
            return .skip
        }
        return .anchor
    }

    // MARK: Focus

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        switch currentFocusContext {
        case .controls: [controls]
        case .skip: [skipButton]
        case .anchor: [focusAnchor]
        case .prompt: [
                promptController.flatMap { $0.prompt == wantedPrompt ? $0 : nil }
                    ?? adjustmentBar.flatMap { $0.bar == chrome.adjustmentBar ? $0 : nil }
                    ?? promptLayer,
            ]
        }
    }

    // MARK: Input

    private var acceptsHiddenControlsInput: Bool {
        focusAnchor.isFocused || skipButton.isFocused
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let isHidden = acceptsHiddenControlsInput
        var unhandled = Set<UIPress>()
        for press in presses {
            switch press.type {
            case .menu:
                isBackPressActive = true
            case .playPause:
                break
            case .select:
                if !focusAnchor.isFocused {
                    unhandled.insert(press)
                }
            case .leftArrow, .rightArrow:
                guard isHidden else {
                    unhandled.insert(press)
                    continue
                }
                let forward = press.type == .rightArrow
                if chrome.beginArrowPress(forward: forward) {
                    chrome.quickSeek(forward: forward)
                }
            case .upArrow, .downArrow:
                guard isHidden else {
                    unhandled.insert(press)
                    continue
                }
                chrome.handleHiddenControlsMove(up: press.type == .upArrow)
            default:
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty {
            super.pressesBegan(unhandled, with: event)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let isHidden = acceptsHiddenControlsInput
        var unhandled = Set<UIPress>()
        for press in presses {
            switch press.type {
            case .menu:
                if isBackPressActive {
                    isBackPressActive = false
                    chrome.handleBack()
                }
            case .playPause:
                chrome.togglePlayPause()
            case .select:
                if focusAnchor.isFocused {
                    chrome.handleHiddenControlsClick()
                } else {
                    unhandled.insert(press)
                }
            case .leftArrow, .rightArrow:
                chrome.endArrowPress()
                if !isHidden {
                    unhandled.insert(press)
                }
            case .upArrow, .downArrow:
                if !isHidden {
                    unhandled.insert(press)
                }
            default:
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty {
            super.pressesEnded(unhandled, with: event)
        }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .menu }) {
            isBackPressActive = false
        }
        if presses.contains(where: { $0.type == .leftArrow || $0.type == .rightArrow }) {
            chrome.endArrowPress()
        }
        super.pressesCancelled(presses, with: event)
    }

    /// A thumb resting on the touch surface also moves a little, so only a deliberate swipe counts.
    @objc private func handleHiddenTouch(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .changed:
            guard !hiddenTouchHandled, focusAnchor.isFocused else { return }
            let translation = recognizer.translation(in: view)
            guard hypot(translation.x, translation.y) >= Self.swipeDistance else { return }
            hiddenTouchHandled = true
            chrome.handleHiddenControlsMove(up: translation.y < abs(translation.x))
        default:
            hiddenTouchHandled = false
        }
    }

    private static let swipeDistance: CGFloat = 0.12 * 1920

    private func configureTapRecognizer() {
        tapRecognizer.addTarget(self, action: #selector(handleTap))
        tapRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        tapRecognizer.allowedPressTypes = []
        tapRecognizer.cancelsTouchesInView = false
        tapRecognizer.delegate = self
        view.addGestureRecognizer(tapRecognizer)

        // A click also touches the surface; this only notes the press so the tap can ignore it.
        pressObserver.allowedTouchTypes = []
        pressObserver.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        pressObserver.cancelsTouchesInView = false
        pressObserver.delegate = self
        view.addGestureRecognizer(pressObserver)
    }

    @objc private func handleTap() {
        guard !pressedDuringTouch, presentedViewController == nil else { return }
        switch currentFocusContext {
        case .controls, .skip, .anchor: chrome.toggleControlsFromTap()
        case .prompt: break
        }
    }

    private func configureTransportBar() {
        let bar = controls.transportBar
        bar.onArrowPress = { [weak self] forward in
            guard let self, chrome.beginArrowPress(forward: forward) else { return }
            if chrome.canScrub {
                chrome.scrubStep(forward: forward)
            } else {
                chrome.jump(forward: forward)
            }
        }
        bar.onArrowRelease = { [weak self] in self?.chrome.endArrowPress() }
        bar.onSelect = { [weak self] in
            guard let self else { return }
            if chrome.isScrubActive {
                chrome.commitScrub(resuming: true)
            } else {
                chrome.togglePlayPause()
            }
        }
        // Swipes only scrub while paused, as in the system player; during playback they keep the controls up.
        bar.onPan = { [weak self] fraction in
            guard let self else { return }
            if chrome.canScrub {
                chrome.scrubPan(fraction: fraction)
            } else if abs(fraction) * 1920 >= Self.swipeDistance {
                chrome.registerInteraction()
            }
        }
        bar.onPanEnded = { [weak self] in self?.chrome.endScrubPan() }
        bar.onFocusChange = { [weak self] isFocused in
            if !isFocused {
                self?.chrome.commitScrub(resuming: false)
            }
        }
        bar.onStep = { [weak self] forward in self?.chrome.jump(forward: forward) }
    }

    private func configureSkipButton() {
        var configuration = UIButton.Configuration.filled()
        configuration.baseBackgroundColor = .white
        configuration.baseForegroundColor = .black
        configuration.cornerStyle = .capsule
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.systemFont(ofSize: 26, weight: .semibold)
            return attributes
        }
        skipButton.configuration = configuration
        skipButton.isHidden = true
        skipButton.addAction(UIAction { [weak self] _ in
            guard let self, let marker = chrome.viewModel.activeSkipMarker else { return }
            chrome.skipMarker(to: marker)
        }, for: .primaryActionTriggered)
        skipButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(skipButton)
        NSLayoutConstraint.activate([
            skipButton.trailingAnchor.constraint(
                equalTo: view.trailingAnchor,
                constant: -PlayerControlsLayout.horizontalMargin,
            ),
            skipButton.bottomAnchor.constraint(
                equalTo: view.bottomAnchor,
                constant: -PlayerControlsLayout.bottomMargin,
            ),
        ])
    }

    // MARK: Alerts

    private var wantedAlert: PresentedAlert? {
        if let alert = chrome.session.alert {
            return .session(alert)
        }
        if let notice = chrome.viewModel.launchNotice {
            return .launchNotice(notice)
        }
        return nil
    }

    private func updateAlert() {
        let wanted = wantedAlert
        guard wanted != presentedAlert else { return }
        if presentedAlert != nil, let alert = presentedViewController as? UIAlertController {
            presentedAlert = nil
            alert.dismiss(animated: true) { [weak self] in self?.setNeedsUpdateProperties() }
            return
        }
        guard let wanted, presentedViewController == nil else { return }
        presentedAlert = wanted
        present(makeAlert(wanted), animated: true)
    }

    private func makeAlert(_ alert: PresentedAlert) -> UIAlertController {
        let session = chrome.session
        let controller: UIAlertController
        switch alert {
        case let .session(.termination(message)):
            controller = UIAlertController(
                title: String(localized: "player.termination.title"),
                message: message,
                preferredStyle: .alert,
            )
            controller
                .addAction(UIAlertAction(title: String(localized: "player.termination.dismiss"), style: .default) {
                    [weak self] _ in
                    self?.alertDidClose()
                    session.close()
                })
        case let .session(.subtitleSearchFailed(message)):
            let title = String(localized: "subtitles.search.activation.error")
            controller = UIAlertController(
                title: title,
                message: message == title ? nil : message,
                preferredStyle: .alert,
            )
            controller.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .cancel) {
                [weak self] _ in self?.alertDidClose()
            })
        case let .session(.serverRecovery(error)):
            controller = UIAlertController(
                title: String(localized: "player.serverRecovery.title"),
                message: error.playerRecoveryMessage,
                preferredStyle: .alert,
            )
            controller.addAction(UIAlertAction(title: String(localized: "common.actions.retry"), style: .default) {
                [weak self] _ in
                self?.presentedAlert = nil
                Task { await session.retryServerAccessRecovery() }
            })
            controller.addAction(UIAlertAction(
                title: String(localized: "player.serverRecovery.exitPlayer"),
                style: .default,
            ) { [weak self] _ in
                self?.alertDidClose()
                session.exitAfterServerAccessFailure(error)
            })
        case let .session(.qualityNotice(message)):
            controller = UIAlertController(
                title: String(localized: "player.settings.quality"),
                message: message,
                preferredStyle: .alert,
            )
            controller.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .default) {
                [weak self] _ in self?.alertDidClose()
            })
        case let .launchNotice(notice):
            controller = UIAlertController(title: notice, message: nil, preferredStyle: .alert)
            controller.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .default) {
                [weak self] _ in
                self?.presentedAlert = nil
                self?.chrome.viewModel.launchNotice = nil
            })
        }
        return controller
    }

    private func alertDidClose() {
        presentedAlert = nil
        chrome.session.alert = nil
    }

    // MARK: Pause screen

    private func updatePauseScreen() {
        let viewModel = chrome.viewModel
        let content = chrome.pauseScreen.isPresented ? viewModel.media.map { media in
            PlayerPauseScreenView.Content(
                media: media,
                position: viewModel.position,
                duration: viewModel.duration,
                playbackRate: chrome.session.playbackRate,
                showsEndsAtTime: chrome.settings.showEndsAtTime,
                isLive: viewModel.isLivePlayback,
                hidesSummary: media.shouldHideSpoilerSummary(
                    at: environment[SettingsManager.self]?.interface.spoilerProtection ?? .off,
                ),
            )
        } : nil
        if let content {
            pauseScreenView.show(content)
        }
        let alpha: CGFloat = content == nil ? 0 : 1
        guard pauseScreenView.alpha != alpha else { return }
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.35) {
            self.pauseScreenView.alpha = alpha
        } completion: { [weak self] _ in
            guard let self, pauseScreenView.alpha == 0 else { return }
            pauseScreenView.show(nil)
        }
    }

    // MARK: Prompts

    private var wantedPrompt: PlayerPrompt? {
        let session = chrome.session
        if session.sleepTimer.isPromptPresented {
            return .sleepTimer
        }
        if session.nextEpisodePresentation.isPresented, chrome.viewModel.artworkServices != nil {
            return .nextEpisode(generation: session.nextEpisodePresentation.generation)
        }
        return nil
    }

    private func updatePrompt() {
        let wanted = wantedPrompt
        if let current = promptController, current.prompt != wanted {
            promptController = nil
            current.stop()
            current.willMove(toParent: nil)
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) {
                current.view.alpha = 0
            } completion: { _ in
                current.view.removeFromSuperview()
                current.removeFromParent()
            }
        }
        guard let wanted, promptController == nil else { return }
        let (prompt, fade): (any PlayerPromptScreen, TimeInterval) = switch wanted {
        case .nextEpisode:
            (NextEpisodeController(chrome: chrome, prompt: wanted, environment: environment), Self.nextEpisodeFade)
        case .sleepTimer:
            (SleepTimerPromptController(chrome: chrome), 0.25)
        }
        addChild(prompt)
        prompt.view.frame = view.bounds
        prompt.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        prompt.view.alpha = 0
        view.addSubview(prompt.view)
        prompt.didMove(toParent: self)
        promptController = prompt
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : fade) {
            prompt.view.alpha = 1
        }
    }

    // MARK: Live TV channels

    private func updateLiveChannels() {
        let isOpen = chrome.isShowingLiveChannels
        if !isOpen, let channelPanel {
            self.channelPanel = nil
            channelPanel.dismiss(animated: true)
            return
        }
        guard isOpen, channelPanel == nil else { return }
        let panel = LiveTVChannelPanel.make(viewModel: chrome.viewModel) { [weak self] index in
            self?.chrome.selectLiveChannel(at: index)
        }
        panel.onDismiss = { [weak self] in
            guard let self, channelPanel === panel else { return }
            channelPanel = nil
            chrome.liveChannelsDidClose()
        }
        channelPanel = panel
        presentFromFront(panel) { [weak self] in self?.chrome.isShowingLiveChannels == true }
    }

    // MARK: Adjustment bar

    private func updateAdjustmentBar() {
        let wanted = chrome.adjustmentBar
        if let current = adjustmentBar, current.bar != wanted {
            adjustmentBar = nil
            adjustmentBarTop = nil
            adjustmentBarBottom = nil
            current.willMove(toParent: nil)
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) {
                current.view.alpha = 0
            } completion: { _ in
                current.view.removeFromSuperview()
                current.removeFromParent()
            }
        }
        if let wanted, adjustmentBar == nil {
            let bar = PlayerAdjustmentBarController(chrome: chrome, bar: wanted)
            addChild(bar)
            bar.view.translatesAutoresizingMaskIntoConstraints = false
            bar.view.alpha = 0
            view.addSubview(bar.view)
            bar.view.centerXAnchor.constraint(equalTo: view.centerXAnchor).isActive = true
            adjustmentBarTop = bar.view.topAnchor.constraint(equalTo: view.topAnchor)
            adjustmentBarBottom = bar.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            bar.didMove(toParent: self)
            adjustmentBar = bar
            layoutAdjustmentBar()
            view.layoutIfNeeded()
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) {
                bar.view.alpha = 1
            }
            return
        }
        guard adjustmentBar != nil,
              adjustmentBarTop?.constant != adjustmentBarInset || adjustmentBarTop?.isActive != isAdjustmentBarAtTop
        else { return }
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) {
            self.layoutAdjustmentBar()
            self.view.layoutIfNeeded()
        }
    }

    /// At the top so the bar doesn't cover subtitles, unless they're drawn at the top.
    private func layoutAdjustmentBar() {
        guard let adjustmentBarTop, let adjustmentBarBottom else { return }
        let atTop = isAdjustmentBarAtTop
        adjustmentBarTop.constant = adjustmentBarInset
        adjustmentBarBottom.constant = -adjustmentBarInset
        adjustmentBarTop.isActive = atTop
        adjustmentBarBottom.isActive = !atTop
    }

    private var isAdjustmentBarAtTop: Bool {
        chrome.settings.subtitleVerticalPosition != .top
    }

    private var adjustmentBarInset: CGFloat {
        let isAboveControls = !isAdjustmentBarAtTop && chrome.controlsVisible && adjustmentBar?.bar != .zoom
        return isAboveControls ? PlayerControlsMetrics.adjustmentBarBottomInset : 40
    }

    // MARK: Subtitle search

    private func updateSubtitleSearch() {
        guard chrome.isSearchingSubtitles, subtitleSearch == nil else { return }
        let viewModel = chrome.viewModel
        guard let services = viewModel.subtitleSearchServices else {
            chrome.subtitleSearchDidClose()
            return
        }
        let panel = SubtitleSearchPanel.make(
            request: SubtitleSearchRequest(itemID: viewModel.currentRatingKey, services: services),
            titlePlaceholder: viewModel.subtitleSearchTitlePlaceholder,
            settings: environment[SettingsManager.self],
            onAttached: { [session = chrome.session] in await session.handleAttachedSubtitle($0) },
        )
        panel.onDismiss = { [weak self] in
            self?.subtitleSearch = nil
            self?.chrome.subtitleSearchDidClose()
        }
        subtitleSearch = panel
        presentFromFront(panel) { [weak self] in self?.chrome.isSearchingSubtitles == true }
    }

    private func updateAppearancePanel() {
        let isOpen = chrome.settingsPanel == .subtitleAppearance
        if !isOpen, let appearancePanel {
            self.appearancePanel = nil
            appearancePanel.dismiss(animated: true)
            return
        }
        guard isOpen, appearancePanel == nil, let settings = environment[SettingsManager.self] else { return }
        let panel = SubtitleAppearancePanel.make(
            settings: settings,
            availability: chrome.subtitleAppearanceAvailability,
        )
        panel.onDismiss = { [weak self] in
            guard let self, appearancePanel === panel else { return }
            appearancePanel = nil
            chrome.closeSettingsPanel()
        }
        appearancePanel = panel
        presentFromFront(panel) { [weak self] in self?.chrome.settingsPanel == .subtitleAppearance }
    }
}

extension PlayerViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive _: UITouch) -> Bool {
        if recognizer === tapRecognizer {
            pressedDuringTouch = false
        }
        return true
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive _: UIPress) -> Bool {
        if recognizer === pressObserver {
            pressedDuringTouch = true
            return false
        }
        return true
    }

    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer,
    ) -> Bool {
        true
    }
}

/// Holds the focus while the controls are hidden, so the player keeps receiving the remote's presses.
final class PlayerFocusAnchorView: UIView {
    var isFocusEnabled: () -> Bool = { false }

    override var canBecomeFocused: Bool {
        isFocusEnabled()
    }
}
