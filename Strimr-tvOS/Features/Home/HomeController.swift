import SwiftUI
import UIKit

struct HomeScreenModel {
    var rails: [CardRail]
    var isLoading: Bool
    var message: CardRailMessage?
    /// False while the screen is covered, in the background, or the user asked for less motion.
    var autoAdvances: Bool
    var menu: MediaCardMenuController
    var environment = EnvironmentValues()
    var onPlay: (MediaItem) -> Void
    var onShowDetails: (MediaItem) -> Void
    var onSelect: (MediaDisplayItem) -> Void
}

/// The home screen: a hero that showcases featured titles, or follows the focused card, pinned above the rows.
final class HomeController: UIViewController, UIPageControlTimerProgressDelegate {
    private static let autoAdvanceInterval: TimeInterval = 8
    private static let showcaseRowsTop: CGFloat = 0.85
    private static let actionsHeight: CGFloat = 150
    private static let textWidth: CGFloat = 0.6
    private static let showcaseTextGap: CGFloat = 130
    private static let modeDuration: TimeInterval = 0.45
    private static let pagingPause: TimeInterval = 0.3
    private static let topFade: CGFloat = 48

    var model: HomeScreenModel? {
        didSet {
            updateRails()
            setNeedsUpdateProperties()
        }
    }

    private let hero: HomeHeroState
    private let rails = CardRailsController()
    private let showcaseText = MediaHeroTextView()
    private let browsingText = MediaHeroTextView()
    private let playButton = UIButton(configuration: HeroButtonStyle.play)
    private let detailsButton = UIButton(configuration: HeroButtonStyle.muted(symbol: "info.circle"))
    private lazy var actions = UIStackView(arrangedSubviews: [playButton, detailsButton])
    private let actionsMask = UIView()
    private let pageControl = UIPageControl()
    private let messageLabel = UILabel()
    private let entryGuide = UIFocusGuide()
    private let returnGuide = UIFocusGuide()
    private let pageBackGuide = UIFocusGuide()
    private let pageForwardGuide = UIFocusGuide()
    private let playColors = PlayButtonColorLoader()
    private lazy var railsTop = rails.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
    private lazy var railsHeight = rails.view.heightAnchor.constraint(equalToConstant: 0)

    private var playables: [MediaItem] = []
    private var isShowcase: Bool?
    private var isFocusInActions = false
    private var lastPageRequestAt = Date.distantPast
    private var buttonFocusedAt = Date.distantPast
    private var prefetchedSlide: MediaIdentity?

    init(hero: HomeHeroState) {
        self.hero = hero
        super.init(nibName: nil, bundle: nil)
        rails.snapsToRows = true
        rails.topFade = Self.topFade
        rails.insets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: LayoutMetrics.pageMargin)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let target = FocusBacktrack.target(in: self) {
            return [target]
        }
        return hero.showcasedSlide == nil ? [rails, playButton] : [playButton, rails]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let safeArea = view.safeAreaLayoutGuide

        for text in [showcaseText, browsingText] {
            text.isUserInteractionEnabled = false
            text.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(text)
        }
        browsingText.alpha = 0

        addChild(rails)
        rails.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rails.view)
        rails.didMove(toParent: self)

        actions.spacing = 24
        actions.alignment = .center
        // Hidden with a mask: a view with no alpha cannot take focus, and moving up from the first row has to
        // reach these buttons while they are hidden.
        actionsMask.backgroundColor = .black
        actions.mask = actionsMask
        messageLabel.font = .systemFont(ofSize: 24)
        pageControl.hidesForSinglePage = true
        pageControl.backgroundStyle = .minimal
        // Shows the page only; paging is a move on the hero buttons.
        pageControl.isUserInteractionEnabled = false
        for view in [actions, pageControl, messageLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            self.view.addSubview(view)
        }
        for guide in [entryGuide, returnGuide, pageBackGuide, pageForwardGuide] {
            view.addLayoutGuide(guide)
        }
        entryGuide.preferredFocusEnvironments = [playButton]
        returnGuide.preferredFocusEnvironments = [playButton]
        // Each sends focus to the other button, a move that `shouldUpdateFocus` turns into a page change.
        pageBackGuide.preferredFocusEnvironments = [detailsButton]
        pageForwardGuide.preferredFocusEnvironments = [playButton]

        let textGap = showcaseText.bottomAnchor.constraint(
            equalTo: actions.topAnchor, constant: -Self.showcaseTextGap,
        )
        textGap.priority = .defaultHigh
        NSLayoutConstraint.activate([
            rails.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rails.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            railsTop,
            railsHeight,

            actions.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            actions.topAnchor.constraint(equalTo: rails.view.topAnchor, constant: -Self.actionsHeight),
            playButton.heightAnchor.constraint(equalToConstant: HeroButtonStyle.height),
            detailsButton.heightAnchor.constraint(equalToConstant: HeroButtonStyle.height),
            pageControl.centerXAnchor.constraint(equalTo: safeArea.centerXAnchor),
            pageControl.topAnchor.constraint(equalTo: actions.bottomAnchor, constant: 24),

            showcaseText.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            showcaseText.widthAnchor.constraint(equalTo: safeArea.widthAnchor, multiplier: Self.textWidth),
            showcaseText.topAnchor.constraint(greaterThanOrEqualTo: safeArea.topAnchor),
            textGap,
            browsingText.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            browsingText.widthAnchor.constraint(equalTo: safeArea.widthAnchor, multiplier: Self.textWidth),
            browsingText.topAnchor.constraint(equalTo: safeArea.topAnchor),

            messageLabel.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            messageLabel.trailingAnchor.constraint(lessThanOrEqualTo: safeArea.trailingAnchor),
            messageLabel.topAnchor.constraint(equalTo: rails.view.topAnchor),

            entryGuide.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            entryGuide.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            entryGuide.topAnchor.constraint(equalTo: safeArea.topAnchor),
            entryGuide.bottomAnchor.constraint(equalTo: actions.topAnchor),
            returnGuide.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            returnGuide.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            returnGuide.topAnchor.constraint(equalTo: actions.bottomAnchor),
            returnGuide.bottomAnchor.constraint(equalTo: rails.view.topAnchor),
            pageBackGuide.widthAnchor.constraint(equalToConstant: 16),
            pageBackGuide.trailingAnchor.constraint(equalTo: actions.leadingAnchor),
            pageBackGuide.topAnchor.constraint(equalTo: actions.topAnchor),
            pageBackGuide.bottomAnchor.constraint(equalTo: actions.bottomAnchor),
            pageForwardGuide.leadingAnchor.constraint(equalTo: actions.trailingAnchor),
            pageForwardGuide.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pageForwardGuide.topAnchor.constraint(equalTo: actions.topAnchor),
            pageForwardGuide.bottomAnchor.constraint(equalTo: actions.bottomAnchor),
        ])

        detailsButton.configuration?.title = String(localized: "home.hero.moreInfo")
        playButton.addAction(UIAction { [weak self] _ in
            guard let self, let media = hero.currentSlide?.media else { return }
            model?.onPlay(media)
        }, for: .primaryActionTriggered)
        detailsButton.addAction(UIAction { [weak self] _ in
            guard let self, let media = hero.currentSlide?.media else { return }
            model?.onShowDetails(media)
        }, for: .primaryActionTriggered)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateMetrics()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Outset so the lift of the focused button is not cut off.
        actionsMask.frame = actions.bounds.insetBy(dx: -60, dy: -60)
    }

    // MARK: Layout

    private var interface: InterfaceSettings? {
        model?.environment[SettingsManager.self]?.interface
    }

    private func rowsTop(isShowcase: Bool) -> CGFloat {
        let height = view.bounds.height - view.safeAreaInsets.top - view.safeAreaInsets.bottom
        let posterScale = interface?.posterSize.scale ?? 1
        guard isShowcase else {
            return LayoutMetrics.heroRowsTop(
                screenHeight: height,
                posterScale: posterScale,
                heroSize: interface?.heroSize ?? .standard,
            )
        }
        // The focus engine ignores cards too far below the screen, so moving down from the hero would go nowhere.
        let firstLayout: MediaCarousel.Layout = model?.rails.first?.shape == .landscape ? .landscape : .portrait
        return height * Self.showcaseRowsTop - LayoutMetrics.cardGrowth(for: firstLayout, posterScale: posterScale)
    }

    private func updateMetrics() {
        let browsingTop = rowsTop(isShowcase: false)
        railsTop.constant = isShowcase == true ? rowsTop(isShowcase: true) : browsingTop
        railsHeight.constant = max(0, view.bounds.height - view.safeAreaInsets.top - browsingTop)
        browsingText.maxHeight = browsingTop - LayoutMetrics.heroRowsGap
    }

    // MARK: Content

    private func updateRails() {
        guard let model else { return }
        let interface = model.environment[SettingsManager.self]?.interface
        rails.environment = model.environment
        rails.menu = model.menu
        rails.onSelect = model.onSelect
        rails.update(
            rails: model.rails,
            isLoading: model.isLoading,
            showsLabels: interface?.showsCardLabels ?? true,
            posterScale: interface?.posterSize.scale ?? 1,
        )
        playables = model.rails.flatMap { $0.items.compactMap(\.playableItem) }
    }

    override func updateProperties() {
        super.updateProperties()
        guard let model else { return }
        let slide = hero.currentSlide
        let showcased = hero.showcasedSlide
        let wasShowcase = isShowcase

        if let showcased {
            show(
                showcased.media,
                in: showcaseText,
                eyebrow: showcased.eyebrow,
                progress: showcased.isResume ? showcased.media.viewProgressPercentage.map { $0 / 100 } : nil,
                animated: wasShowcase == true,
            )
            showcaseText.accessibilityLabel = showcased.accessibilityLabel
        } else if let media = HomeHeroState.browsingMedia(
            among: playables, focused: model.environment[MediaFocusModel.self]?.focusedMedia,
        ) {
            show(media, in: browsingText, animated: wasShowcase == false)
        }

        if let slide {
            playButton.configuration?.title = slide.isResume
                ? String(localized: "common.actions.resume")
                : String(localized: "common.actions.play")
            playColors.load(
                for: slide.media,
                environment: model.environment,
                isRightToLeft: view.effectiveUserInterfaceLayoutDirection == .rightToLeft,
            ) { [weak self] in
                self?.setNeedsUpdateProperties()
            }
            if let color = playColors.color {
                playButton.configuration?.baseBackgroundColor = color
            }
        }
        // A hidden stack view still lets its buttons take focus.
        for button in [playButton, detailsButton] {
            button.isHidden = slide == nil
        }
        updateEntryGuides()

        messageLabel.text = model.message?.text
        messageLabel.textColor = model.message?.isError == true ? .systemRed : UIColor(white: 1, alpha: 0.65)
        messageLabel.isHidden = model.message == nil

        setShowcase(showcased != nil, animated: wasShowcase != nil && view.window != nil)

        // Without a hero nothing above the rows takes focus, so the tab bar has to stay reachable.
        rails.hidesTabBar = slide != nil
        let pages = hero.slides.count > 1
        // A refused move opens the sidebar, so beside a sidebar the move back is left to it.
        pageBackGuide.isEnabled = pages && showcased != nil && interface?.tabBarPlacement != .sidebar
        pageForwardGuide.isEnabled = pages && showcased != nil
        // Setting either restarts the timer of the current page, even to the same value.
        if pageControl.numberOfPages != hero.slides.count {
            pageControl.numberOfPages = hero.slides.count
        }
        if pageControl.currentPage != hero.currentIndex {
            pageControl.currentPage = hero.currentIndex
        }
        // Paused while a button has focus, so the title does not change while someone reads it.
        setAutoAdvances(pages && showcased != nil && model.autoAdvances && !isFocusInActions)
        if let timer = pageControl.progress as? UIPageControlTimerProgress, !timer.isRunning {
            timer.resumeTimer()
        }
        prefetchNextBackdrop()
    }

    private func show(
        _ media: MediaItem,
        in text: MediaHeroTextView,
        eyebrow: String? = nil,
        progress: Double? = nil,
        animated: Bool,
    ) {
        guard let model else { return }
        text.show(
            MediaHeroTextContent(
                media: media,
                logoPath: media.preferredLogoPath,
                badges: media.playbackResolutionLabel.map { [$0] } ?? [],
                reservesLines: false,
                namesStandardEdition: false,
                userRating: nil,
                spoilerProtection: interface?.spoilerProtection ?? .off,
                showsTitleLogo: interface?.showsTitleLogo ?? true,
                eyebrow: eyebrow,
                resumeProgress: progress,
            ),
            services: model.environment[ServerRegistry.self]?.services(
                for: .playable(media), scoped: model.environment[MediaServices.self],
            ),
            animated: animated,
        )
    }

    private func setShowcase(_ isShowcase: Bool, animated: Bool) {
        guard isShowcase != self.isShowcase else { return }
        self.isShowcase = isShowcase
        actions.accessibilityElementsHidden = !isShowcase
        let changes = {
            self.updateMetrics()
            self.showcaseText.alpha = isShowcase ? 1 : 0
            self.showcaseText.transform = isShowcase ? .identity : CGAffineTransform(translationX: 0, y: -40)
            self.browsingText.alpha = isShowcase ? 0 : 1
            self.actionsMask.alpha = isShowcase ? 1 : 0
            self.pageControl.alpha = isShowcase ? 1 : 0
            self.view.layoutIfNeeded()
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            changes()
            return
        }
        UIView.animate(
            springDuration: Self.modeDuration,
            bounce: 0,
            options: [.beginFromCurrentState, .allowUserInteraction],
            animations: changes,
        )
    }

    // MARK: Paging

    private func showSlide(by offset: Int) {
        withAnimation(Motion.animation(Motion.crossfade, reduceMotion: UIAccessibility.isReduceMotionEnabled)) {
            hero.showSlide(at: hero.currentIndex + offset)
        }
        setNeedsUpdateProperties()
    }

    private func setMode(_ mode: HomeHeroMode) {
        withAnimation(Motion.animation(Motion.showcase, reduceMotion: UIAccessibility.isReduceMotionEnabled)) {
            hero.setMode(mode)
        }
    }

    /// Without a timer the page control shows plain dots, so a paused hero does not look about to advance.
    private func setAutoAdvances(_ isOn: Bool) {
        guard isOn != (pageControl.progress != nil) else { return }
        var timer: UIPageControlTimerProgress?
        if isOn {
            timer = UIPageControlTimerProgress(preferredDuration: Self.autoAdvanceInterval)
            timer?.resetsToInitialPageAfterEnd = true
            timer?.delegate = self
        }
        guard view.window != nil, !UIAccessibility.isReduceMotionEnabled else {
            pageControl.progress = timer
            return
        }
        // The control swaps its indicators without an animation of its own.
        UIView.transition(
            with: pageControl,
            duration: 0.25,
            options: [.transitionCrossDissolve, .allowAnimatedContent],
        ) {
            self.pageControl.progress = timer
        }
    }

    /// Refusing stops the timer; the next update resumes it on the page the hero state picked.
    func pageControlTimerProgress(_: UIPageControlTimerProgress, shouldAdvanceToPage _: Int) -> Bool {
        showSlide(by: 1)
        return false
    }

    private func prefetchNextBackdrop() {
        guard let model, let next = hero.nextSlide, next.id != prefetchedSlide else { return }
        prefetchedSlide = next.id
        guard let path = MediaHeroBackgroundView.artworkPath(
                  for: next.media, spoilerProtection: interface?.spoilerProtection ?? .off,
              ),
              let services = model.environment[ServerRegistry.self]?.services(for: next.media.identity.server)
        else { return }
        Task {
            guard let resource = try? await services.artwork.artwork(path: path, width: 3840, height: 2160)
            else { return }
            await ArtworkResourceView.preload(resource)
        }
    }

    // MARK: Focus

    /// Moving past the last button pages forward and past the first one pages back: the guides beside the buttons
    /// turn those moves into a jump to the other button, which is refused here.
    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        guard let offset = pageOffset(for: context) else {
            return FocusBacktrack.allows(context, in: self) && super.shouldUpdateFocus(in: context)
        }
        // A swipe sends a stream of moves: it pages once, and not at all when it began by moving between buttons.
        let now = Date()
        if now.timeIntervalSince(lastPageRequestAt) > Self.pagingPause,
           now.timeIntervalSince(buttonFocusedAt) > Self.pagingPause
        {
            showSlide(by: offset)
        }
        lastPageRequestAt = now
        return false
    }

    private func pageOffset(for context: UIFocusUpdateContext) -> Int? {
        guard hero.slides.count > 1 else { return nil }
        let isRightToLeft = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let forward: UIFocusHeading = isRightToLeft ? .left : .right
        let back: UIFocusHeading = isRightToLeft ? .right : .left
        let previous = context.previouslyFocusedView
        let next = context.nextFocusedView
        if previous === detailsButton, next === playButton, context.focusHeading.contains(forward) {
            return 1
        }
        if previous === playButton, next === detailsButton, context.focusHeading.contains(back) {
            return -1
        }
        return nil
    }

    /// Both lead to Play, which would trap focus on the buttons while they have it.
    private func updateEntryGuides() {
        let isEnabled = hero.currentSlide != nil && !isFocusInActions
        entryGuide.isEnabled = isEnabled
        returnGuide.isEnabled = isEnabled
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let isInActions = context.nextFocusedView?.isDescendant(of: actions) ?? false
        if isInActions != isFocusInActions {
            isFocusInActions = isInActions
            updateEntryGuides()
            setNeedsUpdateProperties()
        }
        if isInActions {
            buttonFocusedAt = Date()
            // The buttons fade out below; coming back up returns to the one the user left.
            if let button = context.nextFocusedView {
                returnGuide.preferredFocusEnvironments = [button]
            }
            setMode(.showcase)
        } else if context.nextFocusedView?.isDescendant(of: rails.view) == true {
            setMode(.browsing)
        }
    }
}
