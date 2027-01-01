import SwiftUI
import UIKit

struct MediaDetailHeaderModel {
    var heroMedia: MediaItem
    var seriesLogoPath: String?
    var heroBadges: [String]?
    var showsEpisodes: Bool
    var showsSeasons: Bool
    var pageColors: ShowPageColors?
    var isActivatingSharePlay: Bool
    var environment: EnvironmentValues
    var cardMenu: MediaCardMenuController
    var manage: MediaManageController
    var onPlay: () -> Void
    var onExpandSummary: (MediaItem) -> Void
    var onPlayFromStart: () -> Void
    var onPlayCopy: (MediaCopy) -> Void
    var onShuffle: () -> Void
    var onSharePlay: () -> Void
    var onShowFileInfo: () -> Void
    var onSearchSubtitles: () -> Void
    var onSelectSeason: (MediaItem) -> Void
    var onFocusSeason: (MediaItem?) -> Void
}

private final class SeasonButton: UIButton {
    var menuProvider: (() -> UIMenu?)?

    override func contextMenuInteraction(
        _: UIContextMenuInteraction,
        configurationForMenuAtLocation _: CGPoint,
    ) -> UIContextMenuConfiguration? {
        guard let menu = menuProvider?() else { return nil }
        return UIContextMenuConfiguration(actionProvider: { _ in menu })
    }
}

/// Creates a button when it first shows, as each one takes over a millisecond on the TV.
private final class LazyButtonRow<Key: CaseIterable & Hashable>: UIStackView {
    private var buttons: [Key: UIButton] = [:]

    var showsNothing: Bool {
        buttons.values.allSatisfy(\.isHidden)
    }

    func show(_ key: Key, if isShown: Bool = true, make: () -> UIButton, update: (UIButton) -> Void) {
        buttons[key]?.isHidden = !isShown
        guard isShown else { return }
        let button = buttons[key] ?? make()
        if buttons[key] == nil {
            insertArrangedSubview(button, at: Key.allCases.prefix { $0 != key }.count { buttons[$0] != nil })
            buttons[key] = button
        }
        update(button)
    }
}

final class MediaDetailHeaderController: UIViewController, FocusRowsProviding {
    private enum Action: CaseIterable {
        case play, playFromStart, playCopy, watched, favorite, rate, more
    }

    private enum Pill: CaseIterable {
        case version, audio, subtitles, editions
    }

    private static let roundSize = HeroButtonStyle.height
    private static let mutedFill = HeroButtonStyle.mutedFill
    private static let mutedLabel = HeroButtonStyle.mutedLabel

    var model: MediaDetailHeaderModel? {
        didSet { setNeedsUpdateProperties() }
    }

    private let viewModel: MediaDetailViewModel
    private let hero = MediaHeroTextView()
    private let playButton = UIButton(configuration: HeroButtonStyle.play)
    private let trackError = UILabel()
    private let seasonStatus = UILabel()
    private let seasonScroll = UIScrollView()
    private let seasonRow = UIStackView()
    private let actionRow = LazyButtonRow<Action>()
    private let pillRow = LazyButtonRow<Pill>()
    private var seasonButtons: [(season: MediaItem, button: SeasonButton)] = []
    private var shownPlayProgress: Double?
    private weak var focusBeforeLeavingPage: UIView?
    private var focusTarget: UIView?
    private let playColors = PlayButtonColorLoader()
    private var shownPalette: BackdropPalette?
    private var playColorFade: Task<Void, Never>?

    init(viewModel: MediaDetailViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [focusTarget ?? playButton]
    }

    var focusRows: [FocusRow] {
        let selected = seasonButtons.first { $0.season.id == viewModel.selectedSeasonId }?.button
        return [
            FocusRow(hero), FocusRow(actionRow, entry: .first), FocusRow(pillRow),
            FocusRow(seasonScroll, entry: .selected(selected)),
        ]
    }

    private static func playImage(progress: Double?) -> UIImage? {
        let glyph = UIImage(systemName: "play.fill")
        guard let progress else { return glyph }
        return .progressRing(
            progress,
            diameter: 36,
            lineWidth: 3,
            symbol: glyph?.applyingSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)),
        )
    }

    private static func seasonImage(progress: EpisodeProgress?) -> UIImage? {
        guard let progress else { return nil }
        guard !progress.isComplete else { return UIImage(systemName: "checkmark.circle.fill") }
        return .progressRing(progress.fraction, diameter: 20, lineWidth: 3)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        hero.textShare = MediaHeroTextView.pageTextShare
        view.backgroundColor = .clear
        for row in [actionRow, pillRow, seasonRow] as [UIStackView] {
            row.spacing = 16
            row.alignment = .center
        }
        let spacer = UIView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        pillRow.addArrangedSubview(spacer)
        seasonRow.translatesAutoresizingMaskIntoConstraints = false
        seasonScroll.clipsToBounds = false
        seasonScroll.addSubview(seasonRow)
        trackError.textColor = .systemRed
        seasonStatus.textColor = .secondaryLabel

        let stack = UIStackView(arrangedSubviews: [
            hero, actionRow, pillRow, trackError, seasonStatus, seasonScroll,
        ])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = DetailHeaderLayout.spacing
        stack.setCustomSpacing(DetailHeaderLayout.actionsSpacing, after: hero)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -DetailHeaderLayout.bottomSpacing),
            hero.widthAnchor.constraint(equalTo: stack.widthAnchor),
            playButton.heightAnchor.constraint(equalToConstant: Self.roundSize),
            seasonScroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            pillRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            seasonScroll.heightAnchor.constraint(equalTo: seasonRow.heightAnchor),
            seasonRow.leadingAnchor.constraint(equalTo: seasonScroll.contentLayoutGuide.leadingAnchor),
            seasonRow.trailingAnchor.constraint(equalTo: seasonScroll.contentLayoutGuide.trailingAnchor),
            seasonRow.topAnchor.constraint(equalTo: seasonScroll.contentLayoutGuide.topAnchor),
            seasonRow.bottomAnchor.constraint(equalTo: seasonScroll.contentLayoutGuide.bottomAnchor),
        ])

        playButton.addAction(UIAction { [weak self] _ in self?.model?.onPlay() }, for: .primaryActionTriggered)
        actionRow.show(.play, make: { playButton }, update: { _ in })
    }

    private func roundButton(
        symbol: String? = nil, label: String? = nil, action: @escaping (MediaDetailHeaderController) -> Void,
    ) -> UIButton {
        let button = HeroButtonStyle.round()
        if let symbol {
            button.configuration?.image = UIImage(systemName: symbol)
        }
        button.accessibilityLabel = label
        button.addAction(UIAction { [weak self] _ in self.map(action) }, for: .primaryActionTriggered)
        return button
    }

    private func playCopyButton() -> UIButton {
        let button = UIButton(configuration: HeroButtonStyle.muted(symbol: "play.fill"))
        button.heightAnchor.constraint(equalToConstant: Self.roundSize).isActive = true
        button.addAction(UIAction { [weak self] _ in
            guard let self, let copy = reachableCopy else { return }
            model?.onPlayCopy(copy)
        }, for: .primaryActionTriggered)
        return button
    }

    private func moreButton() -> UIButton {
        let button = HeroButtonStyle.round()
        button.configuration?.image = UIImage(systemName: "ellipsis")
        button.accessibilityLabel = String(localized: "common.actions.more")
        button.showsMenuAsPrimaryAction = true
        button.menu = deferredMenu { $0.moreMenuElements() }
        return button
    }

    private func pill(symbol: String, label: String.LocalizationValue, menu: UIMenu) -> UIButton {
        let pill = HeroButtonStyle.picker(symbol: symbol)
        pill.accessibilityLabel = String(localized: label)
        pill.menu = menu
        return pill
    }

    private func editionsPill() -> UIButton {
        let pill = HeroButtonStyle.picker(symbol: "rectangle.stack")
        pill.addAction(UIAction { [weak self] _ in
            guard let viewModel = self?.viewModel, viewModel.otherEditions.count == 1,
                  let edition = viewModel.otherEditions.first else { return }
            viewModel.selectEdition(edition)
        }, for: .primaryActionTriggered)
        return pill
    }

    private func deferredMenu(_ elements: @escaping (MediaDetailHeaderController) -> [UIMenuElement]) -> UIMenu {
        UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self.map(elements) ?? [])
        }])
    }

    private var libraryStore: LibraryStore? {
        model?.environment[LibraryStore.self]
    }

    private var reachableCopy: MediaCopy? {
        guard let copy = viewModel.reachableCopyReplacingUnavailableServer,
              model?.environment[ServerRegistry.self]?.services(for: copy.server) != nil else { return nil }
        return copy
    }

    private func toggleWatched() {
        Task { [viewModel] in
            if viewModel.shouldShowBothWatchActions {
                await viewModel.markWatched()
            } else {
                await viewModel.toggleWatchStatus()
            }
        }
    }

    private func updatePlayColor(_ model: MediaDetailHeaderModel) {
        let isRightToLeft = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        guard let pageColors = model.pageColors else {
            playColors.load(
                for: viewModel.media.mediaItem, environment: model.environment, isRightToLeft: isRightToLeft,
            ) { [weak self] in
                self?.setNeedsUpdateProperties()
            }
            if let color = playColors.color {
                playButton.configuration?.baseBackgroundColor = color
            }
            return
        }
        guard let palette = pageColors.palette, palette != shownPalette else { return }
        let isFirst = shownPalette == nil
        shownPalette = palette
        let color = HeroButtonStyle.playColor(from: palette.colors.map { UIColor($0) }, isRightToLeft: isRightToLeft)
        fadePlayButton(to: color, duration: isFirst ? 0 : pageColors.fade)
    }

    /// In steps of the colour alone: a transition of the whole button would drag a new title along.
    private func fadePlayButton(to color: UIColor, duration: TimeInterval) {
        playColorFade?.cancel()
        guard duration > 0, let old = playButton.configuration?.baseBackgroundColor else {
            playButton.configuration?.baseBackgroundColor = color
            return
        }
        let steps = Int(duration * 20)
        playColorFade = Task { [weak self] in
            for step in 1 ... steps {
                try? await Task.sleep(for: .seconds(duration / Double(steps)))
                guard !Task.isCancelled else { return }
                let share = CGFloat(step) / CGFloat(steps)
                self?.playButton.configuration?.baseBackgroundColor = old.mixed(
                    with: color, share: share * share * (3 - 2 * share),
                )
            }
        }
    }

    override func updateProperties() {
        super.updateProperties()
        guard let model else { return }
        updateHero(model)
        updateActions(model)
        updatePills()
        updateSeasons(model)
    }

    private func updateHero(_ model: MediaDetailHeaderModel) {
        let media = model.heroMedia
        let interface = model.environment[SettingsManager.self]?.interface
        hero.onExpandSummary = model.onExpandSummary
        hero.show(
            MediaHeroTextContent(
                media: media,
                logoPath: media.preferredLogoPath ?? model.seriesLogoPath,
                badges: model.heroBadges ?? media.playbackResolutionLabel.map { [$0] } ?? [],
                reservesLines: model.showsEpisodes,
                namesStandardEdition: !viewModel.otherEditions.isEmpty && media.id == viewModel.media.id,
                userRating: viewModel.userRating(for: media),
                detail: .page,
                spoilerProtection: interface?.spoilerProtection ?? .off,
                showsTitleLogo: interface?.showsTitleLogo ?? true,
            ),
            services: model.environment[ServerRegistry.self]?.services(
                for: .playable(media), scoped: model.environment[MediaServices.self],
            ),
        )
    }

    private func updateActions(_ model: MediaDetailHeaderModel) {
        var title = viewModel.primaryActionCompactTitle
        if let remaining = viewModel.primaryActionRemainingTime {
            title += " · \(remaining)"
        }
        playButton.configuration?.title = title
        let progress = viewModel.primaryActionProgress
        if progress != shownPlayProgress {
            shownPlayProgress = progress
            playButton.configuration?.image = Self.playImage(progress: progress)
        }
        updatePlayColor(model)

        actionRow.show(.playFromStart, if: viewModel.shouldShowPlayFromStartButton) {
            roundButton(
                symbol: "arrow.counterclockwise", label: String(localized: "media.detail.playFromStart"),
            ) { $0.model?.onPlayFromStart() }
        } update: { _ in }

        let copy = reachableCopy
        actionRow.show(.playCopy, if: copy != nil, make: playCopyButton) { button in
            button.configuration?.title = copy
                .map { String(localized: "media.availableOn.play \($0.serverName)") }
        }

        actionRow.show(.watched) {
            roundButton { $0.toggleWatched() }
        } update: { button in
            button.configuration?.image = UIImage(systemName: viewModel.watchActionIcon)
            button.configuration?.showsActivityIndicator = viewModel.isUpdatingWatchStatus
            button.isEnabled = !viewModel.isLoading && !viewModel.isUpdatingWatchStatus
            button.accessibilityLabel = viewModel.shouldShowBothWatchActions
                ? String(localized: "media.detail.watchAction.markWatched")
                : viewModel.watchActionTitle
        }

        let offersFavorites = model.environment[SettingsManager.self]?.interface.offersFavorites ?? true
        actionRow.show(.favorite, if: viewModel.shouldShowFavoriteButton && offersFavorites) {
            roundButton { controller in
                Task { [viewModel = controller.viewModel] in await viewModel.toggleFavoriteStatus() }
            }
        } update: { button in
            let isBusy = viewModel.isLoadingFavoriteStatus || viewModel.isUpdatingFavoriteStatus
            button.configuration?.image = UIImage(systemName: viewModel.favoriteActionIcon)
            button.configuration?.showsActivityIndicator = isBusy
            button.isEnabled = !viewModel.isLoading && !isBusy
            button.accessibilityLabel = viewModel.favoriteActionTitle
        }

        actionRow.show(.rate, if: viewModel.canRate) {
            roundButton(label: String(localized: "media.detail.action.rate")) { $0.viewModel.beginRating() }
        } update: { button in
            button.configuration?.image = UIImage(systemName: viewModel.userRating == nil ? "star" : "star.fill")
            button.isEnabled = !viewModel.isLoading
            button.accessibilityValue = UserRating.accessibilityValue(viewModel.userRating?.value ?? 0)
        }

        actionRow.show(.more, make: moreButton) { button in
            button.configuration?.showsActivityIndicator = model.isActivatingSharePlay
                || viewModel.isUpdatingWatchStatus
                || viewModel.isUpdatingWatchlistStatus
                || model.manage.isPerforming
        }
    }

    private func updatePills() {
        let isEnabled = !viewModel.isUpdatingTracks
        pillRow.show(.version, if: viewModel.showsVersionSelection) {
            pill(symbol: "film.stack", label: "media.versions.title", menu: deferredMenu {
                $0.viewModel.versionMenuElements(libraryStore: $0.libraryStore)
            })
        } update: { pill in
            let badges = viewModel.selectedVersionBadges
            pill.configuration?.title = badges.isEmpty
                ? viewModel.selectedVersionShortLabel
                : badges.joined(separator: " · ")
            pill.isEnabled = isEnabled
        }
        let audioTitle = viewModel.selectedAudioTrackShortTitle
        pillRow.show(.audio, if: viewModel.audioTracks.count > 1 && audioTitle != nil) {
            pill(symbol: "speaker.wave.2.fill", label: "player.settings.audio", menu: deferredMenu {
                $0.viewModel.audioMenuElements()
            })
        } update: { pill in
            pill.configuration?.title = audioTitle
            pill.isEnabled = isEnabled
        }
        pillRow.show(.subtitles, if: !viewModel.subtitleTracks.isEmpty || viewModel.canSearchSubtitles) {
            pill(symbol: "captions.bubble.fill", label: "player.settings.subtitles", menu: deferredMenu {
                $0.viewModel.subtitleMenuElements(onSearch: $0.model?.onSearchSubtitles)
            })
        } update: { pill in
            pill.configuration?.title = viewModel.selectedSubtitleTrackShortTitle
            pill.isEnabled = isEnabled
        }
        pillRow.show(.editions, if: !viewModel.otherEditions.isEmpty, make: editionsPill) { pill in
            updateEditions(pill)
            pill.isEnabled = isEnabled
        }
        pillRow.isHidden = pillRow.showsNothing
        trackError.text = viewModel.trackSelectionErrorMessage
        trackError.isHidden = viewModel.trackSelectionErrorMessage == nil
    }

    /// Each edition is a separate item with its own progress, so this opens its page instead of switching what plays.
    private func updateEditions(_ pill: UIButton) {
        let editions = viewModel.otherEditions
        let opensMenu = editions.count > 1
        pill.showsMenuAsPrimaryAction = opensMenu
        pill.configuration?.indicator = opensMenu ? .popup : .none
        if opensMenu {
            pill.configuration?.title = String(localized: "media.editions.otherCount \(editions.count)")
            pill.menu = deferredMenu { controller in
                let viewModel = controller.viewModel
                return viewModel.otherEditions.map { edition in
                    UIAction(title: edition.editionLabel, subtitle: edition.remainingTimeText) { _ in
                        viewModel.selectEdition(edition)
                    }
                }
            }
        } else {
            pill.configuration?.title = editions.first.map {
                String(localized: "media.editions.otherOne \($0.editionLabel)")
            }
            pill.menu = nil
        }
    }

    private func seasonMenu(for season: MediaItem) -> UIMenu? {
        guard let model else { return nil }
        let media = MediaDisplayItem.playable(season)
        var environment = MediaCardMenuEnvironment(model.environment)
        environment.hidesGoToSeries = true
        let services = model.environment[ServerRegistry.self]?.services(
            for: media, scoped: model.environment[MediaServices.self],
        )
        return model.cardMenu.menu(for: media, services: services, in: environment)
    }

    private func updateSeasons(_ model: MediaDetailHeaderModel) {
        let seasons = model.showsSeasons ? viewModel.seasons : []
        if let error = viewModel.seasonsErrorMessage {
            seasonStatus.text = error
        } else if seasons.isEmpty, viewModel.isLoadingSeasons || viewModel.isLoading {
            seasonStatus.text = String(localized: "media.detail.loadingSeasons")
        } else if seasons.isEmpty {
            seasonStatus.text = String(localized: "media.detail.noSeasons")
        } else {
            seasonStatus.text = nil
        }
        seasonStatus.isHidden = !model.showsSeasons || seasonStatus.text == nil
        seasonScroll.isHidden = !model.showsSeasons || seasonStatus.text != nil

        if seasons.map(\.id) != seasonButtons.map(\.season.id) {
            seasonButtons.forEach { $0.button.removeFromSuperview() }
            seasonButtons = seasons.map { season in
                let button = SeasonButton(configuration: .bordered())
                button.isContextMenuInteractionEnabled = true
                button.addAction(UIAction { [weak self] _ in
                    self?.model?.onSelectSeason(season)
                }, for: .primaryActionTriggered)
                seasonRow.addArrangedSubview(button)
                return (season, button)
            }
        }
        let showsProgress = model.environment[SettingsManager.self]?.interface.showsWatchStatusBadges ?? false
        for (index, season) in seasons.enumerated() {
            let button = seasonButtons[index].button
            seasonButtons[index].season = season
            button.menuProvider = { [weak self] in self?.seasonMenu(for: season) }
            let progress = showsProgress ? season.startedSeasonProgress : nil
            var configuration = UIButton.Configuration.bordered()
            configuration.cornerStyle = .capsule
            configuration.buttonSize = .small
            configuration.title = season.title
            configuration.image = Self.seasonImage(progress: progress)
            configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(scale: .small)
            configuration.imagePadding = 10
            let isSelected = season.id == viewModel.selectedSeasonId
            if !isSelected {
                configuration.baseBackgroundColor = Self.mutedFill
                configuration.baseForegroundColor = Self.mutedLabel
            }
            button.configuration = configuration
            button.accessibilityTraits = isSelected ? [.button, .selected] : .button
            button.accessibilityValue = progress.map {
                String(localized: "media.detail.seasonProgress \($0.watched) \($0.total)")
            }
        }
    }

    private func moreMenuElements() -> [UIMenuElement] {
        guard let model else { return [] }
        let viewModel = viewModel
        var play: [UIMenuElement] = []
        var personal: [UIMenuElement] = []
        if model.showsEpisodes {
            play.append(UIAction(
                title: String(localized: "common.actions.shuffle"),
                image: UIImage(systemName: "shuffle"),
            ) { _ in model.onShuffle() })
        }
        if viewModel.canSharePlay {
            play.append(UIAction(
                title: String(localized: "sharePlay.action"),
                image: UIImage(systemName: "shareplay"),
                attributes: model.isActivatingSharePlay ? .disabled : [],
            ) { _ in model.onSharePlay() })
        }
        if viewModel.shouldShowBothWatchActions {
            personal.append(UIAction(
                title: String(localized: "media.detail.watchAction.markUnwatched"),
                image: UIImage(systemName: "checkmark.circle.fill"),
                attributes: viewModel.isLoading || viewModel.isUpdatingWatchStatus ? .disabled : [],
            ) { _ in
                Task { await viewModel.markUnwatched() }
            })
        }
        for option in viewModel.watchlistOptions {
            personal.append(UIAction(
                title: option.title,
                image: UIImage(systemName: option.systemImage),
                attributes: viewModel.isLoading || option.isUpdating ? .disabled : [],
            ) { _ in
                Task { await viewModel.toggleWatchlist(option) }
            })
        }
        if AddToPlaylistViewModel.canAdd(viewModel.media.mediaItem),
           let services = model.environment[MediaServices.self]
        {
            personal.append(AddToPlaylistMenu.make(for: viewModel.media.mediaItem, services: services) {
                [weak self] alert in self?.present(alert, animated: true)
            })
        }
        var management: [UIMenuElement] = []
        if viewModel.canShowFileInfo {
            management.append(UIAction(
                title: String(localized: "media.fileInfo.title"),
                image: UIImage(systemName: "doc.text.magnifyingglass"),
            ) { _ in model.onShowFileInfo() })
        }
        if viewModel.canManageMedia,
           let manage = model.manage.menu(for: viewModel.media.mediaItem, quickActions: viewModel.quickActions)
        {
            management.append(manage)
        }
        let copies = viewModel.listsCopiesWithVersions ? [] : viewModel.copyMenuElements(libraryStore: libraryStore)
        return MediaMenuSection.menu([.play: play, .personal: personal, .tracks: copies, .manage: management])
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        restoreFocusAfterLeavingPage(context)
        let next = seasonButtons.first { $0.button === context.nextFocusedView }
        let previous = seasonButtons.first { $0.button === context.previouslyFocusedView }
        if let next {
            model?.onFocusSeason(next.season)
        } else if previous != nil {
            model?.onFocusSeason(nil)
        }
    }

    /// SwiftUI moves focus to the first view in reading order when an overlay such as the player goes away.
    private func restoreFocusAfterLeavingPage(_ context: UIFocusUpdateContext) {
        let page: UIView = view.enclosingCollectionView ?? view
        let wasOnPage = context.previouslyFocusedView?.isDescendant(of: page) ?? false
        let isInHeader = context.nextFocusedView?.isDescendant(of: view) ?? false
        if let previous = context.previouslyFocusedView, previous.isDescendant(of: view), !isInHeader,
           !(context.nextFocusedView?.isDescendant(of: page) ?? false)
        {
            focusBeforeLeavingPage = previous
            return
        }
        guard isInHeader, !wasOnPage, let target = focusBeforeLeavingPage else { return }
        focusBeforeLeavingPage = nil
        guard target !== context.nextFocusedView, target.window != nil, target.canBecomeFocused else { return }
        moveFocus(to: target)
    }

    private func moveFocus(to target: UIView) {
        focusTarget = target
        DispatchQueue.main.async { [weak self] in
            self?.setNeedsFocusUpdate()
            self?.updateFocusIfNeeded()
            self?.focusTarget = nil
        }
    }
}

private extension UIView {
    var enclosingCollectionView: UICollectionView? {
        sequence(first: self) { $0.superview }.lazy.compactMap { $0 as? UICollectionView }.first
    }
}

private extension UIColor {
    func mixed(with other: UIColor, share: CGFloat) -> UIColor {
        var from: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0), to = from
        getRed(&from.0, green: &from.1, blue: &from.2, alpha: &from.3)
        other.getRed(&to.0, green: &to.1, blue: &to.2, alpha: &to.3)
        return UIColor(
            red: from.0 + (to.0 - from.0) * share, green: from.1 + (to.1 - from.1) * share,
            blue: from.2 + (to.2 - from.2) * share, alpha: from.3 + (to.3 - from.3) * share,
        )
    }
}
