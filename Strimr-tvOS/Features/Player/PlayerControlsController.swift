import SwiftUI
import UIKit

enum PlayerControlsLayout {
    static let horizontalMargin: CGFloat = 80
    static let topMargin: CGFloat = 50
    static let bottomMargin: CGFloat = 48
}

/// The controls of the system player: the title over a thin timeline, round glass buttons on the right, and tabs
/// below that open Info, Chapters and the queue.
final class PlayerControlsController: UIViewController {
    private let chrome: PlayerChrome
    private let environment: EnvironmentValues

    private let gradient = CAGradientLayer()
    private let stack = UIStackView()
    private let titleRow = UIStackView()
    private let eyebrowRow = UIStackView()
    private let liveBadge = PaddedLabel()
    private let recordingBadge = UIImageView(image: UIImage(systemName: "record.circle.fill"))
    private let eyebrowLabel = UILabel()
    private let titleLabel = UILabel()
    private let buttonsRow = UIStackView()
    private let channelsButton = PlayerMenuButton(
        symbol: "list.bullet",
        accessibilityLabel: String(localized: "livetv.player.channels"),
    )
    private let recordButton = PlayerMenuButton(
        symbol: "record.circle",
        accessibilityLabel: String(localized: "livetv.record"),
    )
    private let subtitlesButton = PlayerMenuButton(
        symbol: "captions.bubble",
        accessibilityLabel: String(localized: "player.settings.subtitles"),
    )
    private let audioButton = PlayerMenuButton(
        symbol: "waveform",
        accessibilityLabel: String(localized: "player.settings.audio"),
    )
    private let moreButton = PlayerMenuButton(
        symbol: "ellipsis",
        accessibilityLabel: String(localized: "settings.title"),
    )
    let transportBar = PlayerTransportBar()
    private let goLiveButton = UIButton(configuration: .bordered())
    private let tabsRow = UIStackView()
    private var tabButtons: [PlayerInfoTab: UIButton] = [:]
    private let tabContainer = UIView()
    private var tabContent: UIViewController?
    private var shownTab: PlayerInfoTab?

    private(set) var selectedTab = PlayerInfoTab.info
    private var isExpanded = false
    private var isAnimatingTabs = false
    private var lastFocusedButton: UIView?
    private var handledButtonFocusRequest = 0
    private var focusTarget: (any UIFocusEnvironment)?
    private var focusFailureObserver: NSObjectProtocol?
    private let buttonsGuide = UIFocusGuide()
    private let belowButtonsGuide = UIFocusGuide()

    init(chrome: PlayerChrome, environment: EnvironmentValues) {
        self.chrome = chrome
        self.environment = environment
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var menuButtons: [PlayerMenuButton] {
        [channelsButton, recordButton, subtitlesButton, audioButton, moreButton]
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard focusFailureObserver == nil else { return }
        focusFailureObserver = NotificationCenter.default.addObserver(
            forName: UIFocusSystem.movementDidFailNotification,
            object: nil,
            queue: .main,
        ) { [weak self] notification in
            let context = notification.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
            MainActor.assumeIsolated {
                guard let self, let context else { return }
                self.focusMovementDidFail(context)
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        focusFailureObserver.map(NotificationCenter.default.removeObserver)
        focusFailureObserver = nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        gradient.colors = [UIColor.clear, UIColor.black.withAlphaComponent(0.45), UIColor.black.withAlphaComponent(0.7)]
            .map(\.cgColor)
        gradient.locations = [0, 0.55, 1]
        view.layer.addSublayer(gradient)

        liveBadge.font = .systemFont(ofSize: 18, weight: .bold)
        liveBadge.textColor = .white
        liveBadge.layer.cornerRadius = 16
        liveBadge.layer.cornerCurve = .continuous
        liveBadge.clipsToBounds = true
        recordingBadge.tintColor = UIColor(red: 1, green: 0.27, blue: 0.23, alpha: 1)
        recordingBadge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        eyebrowLabel.font = .systemFont(ofSize: 26, weight: .medium)
        eyebrowLabel.textColor = .white
        eyebrowRow.axis = .horizontal
        eyebrowRow.spacing = 14
        eyebrowRow.alignment = .center
        [liveBadge, recordingBadge, eyebrowLabel].forEach(eyebrowRow.addArrangedSubview)

        titleLabel.font = .systemFont(ofSize: 56, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.lineBreakMode = .byTruncatingTail
        let titleStack = UIStackView(arrangedSubviews: [eyebrowRow, titleLabel])
        titleStack.axis = .vertical
        titleStack.spacing = 10
        titleStack.alignment = .leading
        for label in [eyebrowLabel, titleLabel] {
            label.layer.shadowColor = UIColor.black.cgColor
            label.layer.shadowOpacity = 0.3
            label.layer.shadowRadius = 4
            label.layer.shadowOffset = CGSize(width: 0, height: 2)
        }
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        buttonsRow.axis = .horizontal
        buttonsRow.spacing = 24
        menuButtons.forEach(buttonsRow.addArrangedSubview)
        channelsButton.showsMenuAsPrimaryAction = false
        channelsButton.addAction(
            UIAction { [weak self] _ in self?.chrome.showLiveChannels() },
            for: .primaryActionTriggered,
        )
        recordButton.setMenu { [weak self] in self?.chrome.sections(for: .record) ?? [] }
        subtitlesButton.setMenu { [weak self] in self?.chrome.sections(for: .subtitles) ?? [] }
        audioButton.setMenu { [weak self] in self?.chrome.sections(for: .audio) ?? [] }
        moreButton.setMenu { [weak self] in self?.chrome.sections(for: .more) ?? [] }
        for button in menuButtons {
            button.onMenuPresentationChange = { [weak self] in self?.chrome.setMenuPresented($0) }
        }

        titleRow.axis = .horizontal
        titleRow.alignment = .bottom
        titleRow.spacing = 32
        let spacer = UIView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        [titleStack, spacer, buttonsRow].forEach(titleRow.addArrangedSubview)

        var goLive = UIButton.Configuration.bordered()
        goLive.title = String(localized: "livetv.player.goLive")
        goLive.image = UIImage(systemName: "dot.radiowaves.left.and.right")
        goLive.imagePadding = 12
        goLive.cornerStyle = .capsule
        goLiveButton.configuration = goLive
        goLiveButton.addAction(UIAction { [weak self] _ in self?.chrome.goLive() }, for: .primaryActionTriggered)
        let goLiveRow = UIStackView(arrangedSubviews: [goLiveButton, UIView()])
        goLiveRow.axis = .horizontal

        tabsRow.axis = .horizontal
        tabsRow.spacing = 16
        tabsRow.alignment = .center

        tabContainer.translatesAutoresizingMaskIntoConstraints = false
        tabContainer.heightAnchor.constraint(equalToConstant: PlayerInfoTabController.height).isActive = true

        stack.axis = .vertical
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        [titleRow, transportBar, goLiveRow, tabsRow, tabContainer].forEach(stack.addArrangedSubview)
        stack.setCustomSpacing(22, after: titleRow)
        stack.setCustomSpacing(10, after: transportBar)
        stack.setCustomSpacing(20, after: goLiveRow)
        stack.setCustomSpacing(28, after: tabsRow)
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(
                equalTo: view.leadingAnchor,
                constant: PlayerControlsLayout.horizontalMargin,
            ),
            stack.trailingAnchor.constraint(
                equalTo: view.trailingAnchor,
                constant: -PlayerControlsLayout.horizontalMargin,
            ),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -PlayerControlsLayout.bottomMargin),
        ])
        tabContainer.isHidden = true
        configureFocusGuides()
    }

    /// The buttons sit right of the title, away from the rows below them, and tvOS doesn't move focus diagonally.
    private func configureFocusGuides() {
        view.addLayoutGuide(buttonsGuide)
        view.addLayoutGuide(belowButtonsGuide)
        NSLayoutConstraint.activate([
            buttonsGuide.leadingAnchor.constraint(equalTo: titleRow.leadingAnchor),
            buttonsGuide.trailingAnchor.constraint(equalTo: buttonsRow.leadingAnchor),
            buttonsGuide.topAnchor.constraint(equalTo: titleRow.topAnchor),
            buttonsGuide.bottomAnchor.constraint(equalTo: titleRow.bottomAnchor),
            belowButtonsGuide.leadingAnchor.constraint(equalTo: buttonsRow.leadingAnchor),
            belowButtonsGuide.trailingAnchor.constraint(equalTo: buttonsRow.trailingAnchor),
            belowButtonsGuide.topAnchor.constraint(equalTo: titleRow.bottomAnchor),
            belowButtonsGuide.bottomAnchor.constraint(equalTo: tabsRow.bottomAnchor),
        ])
    }

    private func updateFocusGuides() {
        let buttons = menuButtons.filter { !$0.isHidden }
        let button = lastFocusedButton.flatMap { last in buttons.first { $0 === last } } ?? buttons.first
        buttonsGuide.preferredFocusEnvironments = button.map { [$0] } ?? []
        buttonsGuide.isEnabled = button != nil && !titleRow.isHidden

        let below: UIView? = if goLiveButton.superview?.isHidden == false {
            goLiveButton
        } else if !tabsRow.isHidden {
            tabButtons[selectedTab] ?? tabButtons[.info]
        } else {
            nil
        }
        belowButtonsGuide.preferredFocusEnvironments = below.map { [$0] } ?? []
        belowButtonsGuide.isEnabled = below != nil && chrome.viewModel.isLivePlayback && !chrome.isShowingTabs
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let height = max(520, view.bounds.height - stack.frame.minY + 180)
        gradient.frame = CGRect(x: 0, y: view.bounds.height - height, width: view.bounds.width, height: height)
    }

    // MARK: Updates

    override func updateProperties() {
        super.updateProperties()
        let viewModel = chrome.viewModel
        let session = chrome.session
        let media = viewModel.media
        let live = viewModel.isLivePlayback

        titleLabel.text = title(for: media)
        eyebrowLabel.text = eyebrowParts(media: media).joined(separator: " · ")
        eyebrowLabel.isHidden = eyebrowLabel.text?.isEmpty ?? true
        updateLiveBadge(isLive: live)

        let recording = viewModel.liveRecordingState
        channelsButton.isHidden = !live
        let recordActions = recording?.actions ?? []
        recordButton.isHidden = !live || recordActions.isEmpty
        let canStop = recordActions.contains(where: \.isStop)
        recordButton.setSymbol(canStop ? "record.circle.fill" : "record.circle")
        recordButton.accessibilityLabel = String(localized: canStop ? "livetv.stopRecord" : "livetv.record")
        subtitlesButton.showsIndicator = chrome.playerController.subtitleDelayMilliseconds != 0

        let isAtLiveEdge = LiveTVLiveBadge.isLive(
            behindLiveSeconds: chrome.playerController.behindLiveSeconds,
            isAtLiveEdge: chrome.playerController.isAtLiveEdge,
        )
        goLiveButton.superview?.isHidden = !live || isAtLiveEdge || chrome.isShowingTabs
        transportBar.isHidden = live
        transportBar.apply(PlayerTransportState(
            position: chrome.timelinePosition,
            duration: viewModel.duration,
            upperBound: chrome.timelineUpperBound,
            bufferedEnd: viewModel.duration.map { min(viewModel.position + viewModel.bufferedAhead, $0) }
                ?? viewModel.position + viewModel.bufferedAhead,
            chapters: chrome.settings.showChaptersOnTimeline ? viewModel.chapters : [],
            skipSegments: chrome.timelineSkipSegments,
            scrubOrigin: chrome.scrubOrigin,
            isPaused: viewModel.isPaused,
            jumpDirection: chrome.jumpDirection,
            autoScroll: chrome.autoScroll,
            showsEndsAtTime: chrome.settings.showEndsAtTime,
            playbackRate: session.playbackRate,
            preview: chrome.playerController.scrubPreview?.image,
            seekBackwardSymbol: Self.seekSymbol(prefix: "gobackward", seconds: chrome.settings.seekBackwardSeconds),
            seekForwardSymbol: Self.seekSymbol(prefix: "goforward", seconds: chrome.settings.seekForwardSeconds),
        ))

        let isScrubbing = chrome.isScrubbing
        if !isAnimatingTabs {
            titleRow.alpha = isScrubbing || isExpanded ? 0 : 1
        }
        updateTabs(isScrubbing: isScrubbing)
        updateFocusGuides()

        if chrome.buttonFocusRequest != handledButtonFocusRequest {
            handledButtonFocusRequest = chrome.buttonFocusRequest
            if let lastFocusedButton, !lastFocusedButton.isHidden {
                moveFocus(to: lastFocusedButton)
            }
        }
    }

    private func updateLiveBadge(isLive live: Bool) {
        guard live else {
            liveBadge.isHidden = true
            recordingBadge.isHidden = true
            return
        }
        let behind = chrome.playerController.behindLiveSeconds
        let isAtEdge = LiveTVLiveBadge.isLive(
            behindLiveSeconds: behind,
            isAtLiveEdge: chrome.playerController.isAtLiveEdge,
        )
        liveBadge.isHidden = false
        liveBadge.text = isAtEdge
            ? String(localized: "livetv.player.live").uppercased()
            : String(localized: "livetv.player.behindShort \(max(1, Int((behind / 60).rounded())))")
        liveBadge.backgroundColor = isAtEdge
            ? UIColor(red: 1, green: 0.27, blue: 0.23, alpha: 1)
            : UIColor.white.withAlphaComponent(0.14)
        recordingBadge.isHidden = chrome.viewModel.liveRecordingState?.isRecording != true
    }

    /// Episodes show their show and number above the episode title, as the system does; movies only their badges.
    private func title(for media: MediaItem?) -> String? {
        guard let media else { return nil }
        if media.type == .episode, !media.title.trimmingCharacters(in: .whitespaces).isEmpty {
            return media.title
        }
        return media.primaryLabel
    }

    private func eyebrowParts(media: MediaItem?) -> [String] {
        var parts: [String] = []
        if let media, media.type == .episode {
            parts.append(media.primaryLabel)
            if let number = media.tertiaryLabel {
                parts.append(number)
            }
        }
        parts += PlayerControlBadge.playback(
            resolution: media?.playbackResolutionLabel,
            format: chrome.playerController.videoFormatBadge,
        ).map(\.title)
        if chrome.session.isSharePlay {
            parts.append(String(localized: "sharePlay.badge"))
        }
        return parts
    }

    /// SF Symbols only number some intervals; the others fall back on the plain arrow.
    private static func seekSymbol(prefix: String, seconds: Int) -> String {
        [5, 10, 15, 30, 45, 60].contains(seconds) ? "\(prefix).\(seconds)" : prefix
    }

    // MARK: Tabs

    private func updateTabs(isScrubbing: Bool) {
        let tabs = chrome.tabs
        if tabs != tabsRow.arrangedSubviews.compactMap({ view in tabButtons.first { $0.value === view }?.key }) {
            tabsRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
            tabButtons = [:]
            for tab in tabs {
                let button = PlayerTabButton(title: tab.title)
                tabButtons[tab] = button
                tabsRow.addArrangedSubview(button)
            }
            tabsRow.addArrangedSubview(UIView())
        }
        tabsRow.isHidden = tabs.isEmpty
        tabsRow.alpha = isScrubbing ? 0 : 1
        tabsRow.isUserInteractionEnabled = !isScrubbing

        let expand = chrome.isShowingTabs
        if !tabs.contains(selectedTab) {
            selectedTab = .info
        }
        for (tab, button) in tabButtons {
            (button as? PlayerTabButton)?.isChosen = expand && tab == selectedTab
        }
        if expand {
            showTabContent(selectedTab)
        }
        guard expand != isExpanded else { return }
        isExpanded = expand
        if !expand, hasFocus {
            DispatchQueue.main.async { [weak self] in self?.focusDefault() }
        }
        animateTabs(expand: expand)
    }

    /// The title row gives way and the content rises from below, while the timeline and the tabs move up.
    private func animateTabs(expand: Bool) {
        let content = tabContainer
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let offset = CGAffineTransform(translationX: 0, y: reduceMotion ? 0 : 60)
        if expand {
            content.alpha = 0
            content.transform = offset
        }
        isAnimatingTabs = true
        view.layoutIfNeeded()
        UIView.animate(reduceMotion ? Motion.crossfade : Motion.panel) {
            self.titleRow.isHidden = expand
            self.titleRow.alpha = expand || self.chrome.isScrubbing ? 0 : 1
            content.isHidden = !expand
            content.alpha = expand ? 1 : 0
            content.transform = expand ? .identity : offset
            self.view.layoutIfNeeded()
        } completion: { [weak self] in
            guard let self, isExpanded == expand else { return }
            isAnimatingTabs = false
            content.transform = .identity
            if !expand {
                removeTabContent()
            }
        }
    }

    private func showTabContent(_ tab: PlayerInfoTab) {
        guard shownTab != tab || tabContent == nil else { return }
        removeTabContent()
        shownTab = tab
        let content: UIViewController = switch tab {
        case .info: PlayerInfoTabController(chrome: chrome, environment: environment)
        case .chapters: PlayerCardRowController(chrome: chrome, environment: environment, kind: .chapters)
        case .queue: PlayerCardRowController(chrome: chrome, environment: environment, kind: .queue)
        }
        addChild(content)
        content.view.translatesAutoresizingMaskIntoConstraints = false
        tabContainer.addSubview(content.view)
        NSLayoutConstraint.activate([
            content.view.leadingAnchor.constraint(equalTo: tabContainer.leadingAnchor),
            content.view.trailingAnchor.constraint(equalTo: tabContainer.trailingAnchor),
            content.view.topAnchor.constraint(equalTo: tabContainer.topAnchor),
            content.view.bottomAnchor.constraint(equalTo: tabContainer.bottomAnchor),
        ])
        content.didMove(toParent: self)
        tabContent = content
    }

    private func removeTabContent() {
        guard let tabContent else { return }
        tabContent.willMove(toParent: nil)
        tabContent.view.removeFromSuperview()
        tabContent.removeFromParent()
        self.tabContent = nil
        shownTab = nil
    }

    // MARK: Focus

    /// The button the controls open on: the timeline, or for Live TV the channels.
    private var defaultFocus: UIView {
        if chrome.isShowingTabs, let button = tabButtons[selectedTab] {
            return button
        }
        if chrome.viewModel.isLivePlayback {
            return goLiveButton.superview?.isHidden == false ? goLiveButton : channelsButton
        }
        return transportBar
    }

    private lazy var focusCoordinator = FocusCoordinator(self)

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let target = focusCoordinator.target {
            return [target]
        }
        if let focusTarget {
            return [focusTarget]
        }
        return [defaultFocus]
    }

    func focusDefault() {
        moveFocus(to: defaultFocus)
    }

    private var hasFocus: Bool {
        var environment: (any UIFocusEnvironment)? = UIFocusSystem.focusSystem(for: self)?.focusedItem
        while let current = environment {
            if current === self {
                return true
            }
            environment = current.parentFocusEnvironment
        }
        return false
    }

    private func moveFocus(to target: any UIFocusEnvironment) {
        focusTarget = target
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        DispatchQueue.main.async { [weak self] in
            self?.focusTarget = nil
        }
    }

    private func isLeavingTabsUpward(_ context: UIFocusUpdateContext) -> Bool {
        guard chrome.isShowingTabs, context.focusHeading.contains(.up),
              let previous = context.previouslyFocusedView else { return false }
        return tabButtons.values.contains { $0 === previous }
    }

    /// Going up from the open tabs closes them. Below, the content may sit off to the side, such as the info tab's
    /// summary.
    private func focusMovementDidFail(_ context: UIFocusUpdateContext) {
        if isLeavingTabsUpward(context) {
            chrome.setTabsPresented(false)
        } else if chrome.isShowingTabs, context.focusHeading.contains(.down), let content = tabContent,
                  Self.containsFocusableView(content.view),
                  let previous = context.previouslyFocusedView, tabButtons.values.contains(where: { $0 === previous })
        {
            moveFocus(to: content)
        } else if chrome.isShowingTabs, context.focusHeading.contains(.up), let content = tabContent,
                  let previous = context.previouslyFocusedView, previous.isDescendant(of: content.view),
                  let tab = tabButtons[selectedTab]
        {
            moveFocus(to: tab)
        }
    }

    private static func containsFocusableView(_ view: UIView) -> Bool {
        guard !view.isHidden, view.alpha > 0 else { return false }
        return view.canBecomeFocused || view.subviews.contains(where: containsFocusableView)
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        if isLeavingTabsUpward(context) {
            chrome.setTabsPresented(false)
            return false
        }
        // Up from the content goes back to its own tab, never to the timeline or the tab that happens to be above.
        if let content = tabContent, context.focusHeading.contains(.up),
           context.previouslyFocusedView?.isDescendant(of: content.view) == true,
           let next = context.nextFocusedView, !next.isDescendant(of: content.view),
           let tab = tabButtons[selectedTab], next !== tab
        {
            DispatchQueue.main.async { [weak self] in self?.moveFocus(to: tab) }
            return false
        }
        // Entering the tab content through its controller lands on its preferred card, such as the current chapter.
        if let content = tabContent, context.focusHeading.contains(.down),
           let previous = context.previouslyFocusedView, !previous.isDescendant(of: content.view),
           context.nextFocusedView?.isDescendant(of: content.view) == true
        {
            DispatchQueue.main.async { [weak self] in self?.moveFocus(to: content) }
            return false
        }
        return focusCoordinator.allows(context) && super.shouldUpdateFocus(in: context)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard let next = context.nextFocusedView, next.isDescendant(of: view) else { return }
        if menuButtons.contains(where: { $0 === next }) || next === goLiveButton {
            lastFocusedButton = next
            updateFocusGuides()
        }
        if let tab = tabButtons.first(where: { $0.value === next })?.key {
            if chrome.isShowingTabs {
                selectedTab = tab
                showTabContent(tab)
                for (tab, button) in tabButtons {
                    (button as? PlayerTabButton)?.isChosen = tab == selectedTab
                }
            } else {
                // Coming down from the controls opens the tabs, always on Info.
                selectedTab = .info
                chrome.setTabsPresented(true)
                if tab != .info, let info = tabButtons[.info] {
                    DispatchQueue.main.async { [weak self] in self?.moveFocus(to: info) }
                }
            }
        }
        // On the device, hiding the controls can briefly put the focus back on the timeline.
        if chrome.controlsVisible {
            chrome.registerInteraction()
        }
    }
}

/// A tab of the player: plain text until it takes the focus or opens.
final class PlayerTabButton: UIButton {
    var isChosen = false {
        didSet {
            if oldValue != isChosen {
                setNeedsUpdateConfiguration()
            }
        }
    }

    init(title: String) {
        super.init(frame: .zero)
        var configuration = UIButton.Configuration.glass()
        configuration.title = title
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 28, bottom: 14, trailing: 28)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.systemFont(ofSize: 29, weight: .semibold)
            return attributes
        }
        self.configuration = configuration
        configurationUpdateHandler = { button in
            guard let button = button as? PlayerTabButton else { return }
            var configuration = button.isChosen && !button.isFocused
                ? UIButton.Configuration.prominentGlass()
                : UIButton.Configuration.glass()
            configuration.title = button.configuration?.title
            configuration.cornerStyle = .capsule
            configuration.contentInsets = button.configuration?.contentInsets ?? .zero
            configuration.titleTextAttributesTransformer = button.configuration?.titleTextAttributesTransformer
            configuration.baseForegroundColor = button.isFocused ? nil : .white
            button.tintColor = UIColor.white.withAlphaComponent(0.3)
            button.configuration = configuration
        }
        accessibilityTraits.insert(.button)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class PaddedLabel: UILabel {
    var insets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }
}

private extension PlayerInfoTab {
    var title: String {
        switch self {
        case .info: String(localized: "player.info.title")
        case .chapters: String(localized: "player.chapters.title")
        case .queue: String(localized: "player.queue.title")
        }
    }
}
