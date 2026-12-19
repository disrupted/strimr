import SwiftUI
import UIKit

struct MediaDetailHeaderModel {
    var heroMedia: MediaItem
    var seriesLogoPath: String?
    var heroBadges: [String]?
    var showsEpisodes: Bool
    var showsSeasons: Bool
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
    var onAddToPlaylist: () -> Void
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

final class MediaDetailHeaderController: UIViewController {
    private static let heroWidth: CGFloat = 0.6
    private static let roundSize: CGFloat = 60
    private static let mutedFill = UIColor(white: 1, alpha: 0.07)
    private static let mutedLabel = UIColor(white: 1, alpha: 0.7)
    private static let pillMaxWidth: CGFloat = 760

    /// No glass at rest: on tvOS a button turns into Liquid Glass when it takes focus.
    private static var playConfiguration: UIButton.Configuration {
        var configuration = UIButton.Configuration.borderedProminent()
        configuration.baseBackgroundColor = playColor(from: [], isRightToLeft: false)
        configuration.baseForegroundColor = .white
        configuration.image = UIImage(systemName: "play.fill")
        configuration.imagePadding = 12
        return configuration
    }

    private static func playColor(from colors: [UIColor], isRightToLeft: Bool) -> UIColor {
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

    var model: MediaDetailHeaderModel? {
        didSet { setNeedsUpdateProperties() }
    }

    private let viewModel: MediaDetailViewModel
    private let hero = MediaDetailHeroView()
    private let playButton = UIButton(configuration: MediaDetailHeaderController.playConfiguration)
    private let playFromStartButton = MediaDetailHeaderController.roundButton()
    private let copyPlayButton = MediaDetailHeaderController.copyPlayButton()
    private let watchButton = MediaDetailHeaderController.roundButton()
    private let favoriteButton = MediaDetailHeaderController.roundButton()
    private let rateButton = MediaDetailHeaderController.roundButton()
    private let moreButton = MediaDetailHeaderController.roundButton()
    private let versionPill = MediaDetailHeaderController.pill(symbol: "film.stack")
    private let audioPill = MediaDetailHeaderController.pill(symbol: "speaker.wave.2.fill")
    private let subtitlePill = MediaDetailHeaderController.pill(symbol: "captions.bubble.fill")
    private let editionsPill = MediaDetailHeaderController.pill(symbol: "rectangle.stack")
    private let trackError = UILabel()
    private let seasonStatus = UILabel()
    private let seasonScroll = UIScrollView()
    private let seasonRow = UIStackView()
    private lazy var actionRow = UIStackView(arrangedSubviews: [
        playButton, playFromStartButton, copyPlayButton, watchButton, favoriteButton, rateButton, moreButton,
    ])
    private lazy var pillRow = UIStackView(arrangedSubviews: [versionPill, audioPill, subtitlePill, editionsPill])
    private var seasonButtons: [(season: MediaItem, button: SeasonButton)] = []
    private var shownPlayProgress: Double?
    private var playColor: UIColor?
    private var playColorKey: String?
    private weak var focusBeforeLeavingPage: UIView?
    private var focusTarget: UIView?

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

    private static func roundButton() -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.baseForegroundColor = mutedLabel
        configuration.cornerStyle = .capsule
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            pointSize: 22, weight: .semibold,
        )
        let button = UIButton(configuration: configuration)
        button.widthAnchor.constraint(equalToConstant: roundSize).isActive = true
        button.heightAnchor.constraint(equalToConstant: roundSize).isActive = true
        return button
    }

    private static func copyPlayButton() -> UIButton {
        var configuration = UIButton.Configuration.bordered()
        configuration.baseBackgroundColor = mutedFill
        configuration.image = UIImage(systemName: "play.fill")
        configuration.imagePadding = 12
        let button = UIButton(configuration: configuration)
        button.heightAnchor.constraint(equalToConstant: roundSize).isActive = true
        return button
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

    private static func pill(symbol: String) -> UIButton {
        var configuration = UIButton.Configuration.bordered()
        configuration.baseBackgroundColor = mutedFill
        configuration.buttonSize = .mini
        configuration.cornerStyle = .capsule
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(scale: .small)
        configuration.imagePadding = 8
        configuration.indicator = .popup
        configuration.titleLineBreakMode = .byTruncatingTail
        let button = UIButton(configuration: configuration)
        button.showsMenuAsPrimaryAction = true
        button.widthAnchor.constraint(lessThanOrEqualToConstant: pillMaxWidth).isActive = true
        return button
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        for row in [actionRow, pillRow, seasonRow] {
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
        stack.spacing = 32
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -28),
            hero.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: Self.heroWidth),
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
        playFromStartButton.addAction(
            UIAction { [weak self] _ in self?.model?.onPlayFromStart() }, for: .primaryActionTriggered,
        )
        playFromStartButton.configuration?.image = UIImage(systemName: "arrow.counterclockwise")
        playFromStartButton.accessibilityLabel = String(localized: "media.detail.playFromStart")
        copyPlayButton.addAction(UIAction { [weak self] _ in
            guard let self, let copy = reachableCopy else { return }
            model?.onPlayCopy(copy)
        }, for: .primaryActionTriggered)
        watchButton.addAction(UIAction { [weak self] _ in self?.toggleWatched() }, for: .primaryActionTriggered)
        favoriteButton.addAction(UIAction { [weak self] _ in
            guard let viewModel = self?.viewModel else { return }
            Task { await viewModel.toggleFavoriteStatus() }
        }, for: .primaryActionTriggered)
        rateButton.addAction(UIAction { [weak self] _ in self?.viewModel.beginRating() }, for: .primaryActionTriggered)
        rateButton.accessibilityLabel = String(localized: "media.detail.action.rate")
        moreButton.configuration?.image = UIImage(systemName: "ellipsis")
        moreButton.accessibilityLabel = String(localized: "common.actions.more")
        moreButton.showsMenuAsPrimaryAction = true
        moreButton.menu = deferredMenu { $0.moreMenuElements() }
        versionPill.menu = deferredMenu { $0.viewModel.versionMenuElements(libraryStore: $0.libraryStore) }
        audioPill.menu = deferredMenu { $0.viewModel.audioMenuElements() }
        subtitlePill.menu = deferredMenu {
            $0.viewModel.subtitleMenuElements(onSearch: $0.model?.onSearchSubtitles)
        }
        editionsPill.addAction(UIAction { [weak self] _ in
            guard let viewModel = self?.viewModel, viewModel.otherEditions.count == 1,
                  let edition = viewModel.otherEditions.first else { return }
            viewModel.selectEdition(edition)
        }, for: .primaryActionTriggered)
        versionPill.accessibilityLabel = String(localized: "media.versions.title")
        audioPill.accessibilityLabel = String(localized: "player.settings.audio")
        subtitlePill.accessibilityLabel = String(localized: "player.settings.subtitles")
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
            MediaDetailHeroContent(
                media: media,
                logoPath: media.preferredLogoPath ?? model.seriesLogoPath,
                badges: model.heroBadges ?? media.playbackResolutionLabel.map { [$0] } ?? [],
                reservesLines: model.showsEpisodes,
                namesStandardEdition: !viewModel.otherEditions.isEmpty && media.id == viewModel.media.id,
                userRating: viewModel.userRating(for: media),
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
        loadPlayColorIfNeeded()
        if let playColor {
            playButton.configuration?.baseBackgroundColor = playColor
        }

        playFromStartButton.isHidden = !viewModel.shouldShowPlayFromStartButton

        let copy = reachableCopy
        copyPlayButton.isHidden = copy == nil
        copyPlayButton.configuration?.title = copy.map { String(localized: "media.availableOn.play \($0.serverName)") }

        watchButton.configuration?.image = UIImage(systemName: viewModel.watchActionIcon)
        watchButton.configuration?.showsActivityIndicator = viewModel.isUpdatingWatchStatus
        watchButton.isEnabled = !viewModel.isLoading && !viewModel.isUpdatingWatchStatus
        watchButton.accessibilityLabel = viewModel.shouldShowBothWatchActions
            ? String(localized: "media.detail.watchAction.markWatched")
            : viewModel.watchActionTitle

        let isBusyWithFavorite = viewModel.isLoadingFavoriteStatus || viewModel.isUpdatingFavoriteStatus
        favoriteButton.isHidden = !viewModel.shouldShowFavoriteButton
        favoriteButton.configuration?.image = UIImage(systemName: viewModel.favoriteActionIcon)
        favoriteButton.configuration?.showsActivityIndicator = isBusyWithFavorite
        favoriteButton.isEnabled = !viewModel.isLoading && !isBusyWithFavorite
        favoriteButton.accessibilityLabel = viewModel.favoriteActionTitle

        rateButton.isHidden = !viewModel.canRate
        rateButton.configuration?.image = UIImage(systemName: viewModel.userRating == nil ? "star" : "star.fill")
        rateButton.isEnabled = !viewModel.isLoading
        rateButton.accessibilityValue = UserRating.accessibilityValue(viewModel.userRating?.value ?? 0)

        moreButton.configuration?.showsActivityIndicator = model.isActivatingSharePlay
            || viewModel.isUpdatingWatchStatus
            || viewModel.isUpdatingWatchlistStatus
            || model.manage.isPerforming
    }

    private func loadPlayColorIfNeeded() {
        guard let model else { return }
        let media = viewModel.media.mediaItem
        let settings = model.environment[SettingsManager.self]
        let path = settings.flatMap {
            MediaHeroBackgroundView.artworkPath(for: media, spoilerProtection: $0.interface.spoilerProtection)
        }
        let key = "\(media.id)-\(path ?? "")"
        guard key != playColorKey else { return }
        playColorKey = key
        let isRightToLeft = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let provided = MediaBackdropGradient.colors(for: .playable(media)).map { UIColor($0) }
        playColor = Self.playColor(from: provided, isRightToLeft: isRightToLeft)
        guard provided.count != 4 else { return }
        let services = model.environment[ServerRegistry.self]?.services(
            for: .playable(media), scoped: model.environment[MediaServices.self],
        )
        Task { [weak self] in
            guard let path, let services,
                  let resource = try? await services.artwork.artwork(path: path, width: 3840, height: 2160),
                  let sampled = try? await ImageCornerColorSampler.colors(from: resource),
                  let self, playColorKey == key else { return }
            playColor = Self.playColor(from: sampled.map { UIColor($0) }, isRightToLeft: isRightToLeft)
            setNeedsUpdateProperties()
        }
    }

    private func updatePills() {
        let badges = viewModel.selectedVersion?.badgeLabels ?? []
        versionPill.isHidden = !viewModel.showsVersionSelection
        versionPill.configuration?.title = badges.isEmpty
            ? viewModel.selectedVersionShortLabel
            : badges.joined(separator: " · ")
        audioPill.isHidden = viewModel.audioTracks.count <= 1 || viewModel.selectedAudioTrackTitle == nil
        audioPill.configuration?.title = viewModel.selectedAudioTrackTitle
        subtitlePill.isHidden = viewModel.subtitleTracks.isEmpty && !viewModel.canSearchSubtitles
        subtitlePill.configuration?.title = viewModel.selectedSubtitleTrackTitle
        updateEditions()
        let pills = [versionPill, audioPill, subtitlePill, editionsPill]
        for pill in pills {
            pill.isEnabled = !viewModel.isUpdatingTracks
        }
        pillRow.isHidden = pills.allSatisfy(\.isHidden)
        trackError.text = viewModel.trackSelectionErrorMessage
        trackError.isHidden = viewModel.trackSelectionErrorMessage == nil
    }

    /// Each edition is a separate item with its own progress, so this opens its page instead of switching what plays.
    private func updateEditions() {
        let editions = viewModel.otherEditions
        editionsPill.isHidden = editions.isEmpty
        let opensMenu = editions.count > 1
        editionsPill.showsMenuAsPrimaryAction = opensMenu
        editionsPill.configuration?.indicator = opensMenu ? .popup : .none
        if opensMenu {
            editionsPill.configuration?.title = String(localized: "media.editions.otherCount \(editions.count)")
            editionsPill.menu = deferredMenu { controller in
                let viewModel = controller.viewModel
                return viewModel.otherEditions.map { edition in
                    UIAction(title: edition.editionLabel, subtitle: edition.remainingTimeText) { _ in
                        viewModel.selectEdition(edition)
                    }
                }
            }
        } else {
            editionsPill.configuration?.title = editions.first.map {
                String(localized: "media.editions.otherOne \($0.editionLabel)")
            }
            editionsPill.menu = nil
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
        var elements: [UIMenuElement] = []
        if model.showsEpisodes {
            elements.append(UIAction(
                title: String(localized: "common.actions.shuffle"),
                image: UIImage(systemName: "shuffle"),
            ) { _ in model.onShuffle() })
        }
        if viewModel.canSharePlay {
            elements.append(UIAction(
                title: String(localized: "sharePlay.action"),
                image: UIImage(systemName: "shareplay"),
                attributes: model.isActivatingSharePlay ? .disabled : [],
            ) { _ in model.onSharePlay() })
        }
        if viewModel.shouldShowBothWatchActions {
            elements.append(UIAction(
                title: String(localized: "media.detail.watchAction.markUnwatched"),
                image: UIImage(systemName: "checkmark.circle.fill"),
                attributes: viewModel.isLoading || viewModel.isUpdatingWatchStatus ? .disabled : [],
            ) { _ in
                Task { await viewModel.markUnwatched() }
            })
        }
        for option in viewModel.watchlistOptions {
            elements.append(UIAction(
                title: option.title,
                image: UIImage(systemName: option.systemImage),
                attributes: viewModel.isLoading || option.isUpdating ? .disabled : [],
            ) { _ in
                Task { await viewModel.toggleWatchlist(option) }
            })
        }
        if AddToPlaylistViewModel.canAdd(viewModel.media.mediaItem) {
            elements.append(UIAction(
                title: String(localized: "playlist.add.menuTitle"),
                image: UIImage(systemName: "text.badge.plus"),
            ) { _ in model.onAddToPlaylist() })
        }
        var management: [UIMenuElement] = []
        if viewModel.canShowFileInfo {
            management.append(UIAction(
                title: String(localized: "media.fileInfo.title"),
                image: UIImage(systemName: "doc.text.magnifyingglass"),
            ) { _ in model.onShowFileInfo() })
        }
        if viewModel.canManageMedia {
            management.append(UIAction(
                title: MediaQuickAction.manage.title,
                image: UIImage(systemName: MediaQuickAction.manage.systemImage),
                attributes: model.manage.isPerforming ? .disabled : [],
            ) { _ in model.manage.dialogMedia = viewModel.media.mediaItem })
        }
        if !management.isEmpty {
            elements.append(UIMenu(options: .displayInline, children: management))
        }
        if !viewModel.listsCopiesWithVersions {
            elements += viewModel.copyMenuElements(libraryStore: libraryStore)
        }
        return elements
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        // Focus guides are ignored inside the rails' cells, so the nearest button below the summary would win.
        guard context.focusHeading == .down,
              context.previouslyFocusedView?.isDescendant(of: hero) == true,
              let next = context.nextFocusedView, next.isDescendant(of: actionRow), next !== playButton,
              !playButton.isHidden
        else { return super.shouldUpdateFocus(in: context) }
        moveFocus(to: playButton)
        return false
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
