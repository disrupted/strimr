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
    var onPlay: () -> Void
    var onPlayFromStart: () -> Void
    var onShuffle: () -> Void
    var onSharePlay: () -> Void
    var onShowFileInfo: () -> Void
    var onAddToPlaylist: () -> Void
    var onSearchSubtitles: () -> Void
    var onSelectSeason: (MediaItem) -> Void
    var onFocusSeason: (MediaItem?) -> Void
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
    private let hero = UIHostingController(rootView: AnyView(EmptyView()))
    private let playButton = UIButton(configuration: MediaDetailHeaderController.playConfiguration)
    private let playFromStartButton = MediaDetailHeaderController.roundButton()
    private let watchButton = MediaDetailHeaderController.roundButton()
    private let favoriteButton = MediaDetailHeaderController.roundButton()
    private let rateButton = MediaDetailHeaderController.roundButton()
    private let moreButton = MediaDetailHeaderController.roundButton()
    private let versionPill = MediaDetailHeaderController.pill(symbol: "film.stack")
    private let audioPill = MediaDetailHeaderController.pill(symbol: "speaker.wave.2.fill")
    private let subtitlePill = MediaDetailHeaderController.pill(symbol: "captions.bubble.fill")
    private let trackError = UILabel()
    private let seasonStatus = UILabel()
    private let seasonScroll = UIScrollView()
    private let seasonRow = UIStackView()
    private lazy var actionRow = UIStackView(arrangedSubviews: [
        playButton, playFromStartButton, watchButton, favoriteButton, rateButton, moreButton,
    ])
    private lazy var pillRow = UIStackView(arrangedSubviews: [versionPill, audioPill, subtitlePill])
    private var seasonButtons: [(season: MediaItem, button: UIButton)] = []
    private var playColor: UIColor?
    private var playColorKey: String?

    init(viewModel: MediaDetailViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [playButton]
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
        hero.view.backgroundColor = .clear
        hero.sizingOptions = .intrinsicContentSize
        hero.safeAreaRegions = []
        addChild(hero)
        hero.didMove(toParent: self)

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
            hero.view, actionRow, pillRow, trackError, seasonStatus, seasonScroll,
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
            hero.view.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: Self.heroWidth),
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
        versionPill.menu = deferredMenu { $0.viewModel.versionMenuElements() }
        audioPill.menu = deferredMenu { $0.viewModel.audioMenuElements() }
        subtitlePill.menu = deferredMenu {
            $0.viewModel.subtitleMenuElements(onSearch: $0.model?.onSearchSubtitles)
        }
        versionPill.accessibilityLabel = String(localized: "media.versions.title")
        audioPill.accessibilityLabel = String(localized: "player.settings.audio")
        subtitlePill.accessibilityLabel = String(localized: "player.settings.subtitles")
    }

    private func deferredMenu(_ elements: @escaping (MediaDetailHeaderController) -> [UIMenuElement]) -> UIMenu {
        UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self.map(elements) ?? [])
        }])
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
        updateActions()
        updatePills()
        updateSeasons(model)
    }

    private func updateHero(_ model: MediaDetailHeaderModel) {
        let viewModel = viewModel
        hero.rootView = AnyView(
            MediaHeroContentView(
                media: model.heroMedia,
                fallbackLogoPath: model.seriesLogoPath,
                badges: model.heroBadges,
                reservedLines: model.showsEpisodes ? [.secondaryLabel, .facts, .summary] : [],
                namesStandardEdition: !viewModel.otherEditions.isEmpty && model.heroMedia.id == viewModel.media.id,
                userRating: { viewModel.userRating(for: $0) },
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.self, model.environment),
        )
    }

    private func updateActions() {
        var title = viewModel.primaryActionCompactTitle
        if let remaining = viewModel.primaryActionRemainingTime {
            title += " · \(remaining)"
        }
        playButton.configuration?.title = title
        loadPlayColorIfNeeded()
        if let playColor {
            playButton.configuration?.baseBackgroundColor = playColor
        }

        playFromStartButton.isHidden = !viewModel.shouldShowPlayFromStartButton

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
        for pill in [versionPill, audioPill, subtitlePill] {
            pill.isEnabled = !viewModel.isUpdatingTracks
        }
        pillRow.isHidden = versionPill.isHidden && audioPill.isHidden && subtitlePill.isHidden
        trackError.text = viewModel.trackSelectionErrorMessage
        trackError.isHidden = viewModel.trackSelectionErrorMessage == nil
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
                let button = UIButton(configuration: .glass())
                button.addAction(UIAction { [weak self] _ in
                    self?.model?.onSelectSeason(season)
                }, for: .primaryActionTriggered)
                seasonRow.addArrangedSubview(button)
                return (season, button)
            }
        }
        for (index, season) in seasons.enumerated() {
            let button = seasonButtons[index].button
            seasonButtons[index].season = season
            var configuration = UIButton.Configuration.bordered()
            configuration.cornerStyle = .capsule
            configuration.buttonSize = .small
            configuration.title = season.title
            let isSelected = season.id == viewModel.selectedSeasonId
            if !isSelected {
                configuration.baseBackgroundColor = Self.mutedFill
                configuration.baseForegroundColor = Self.mutedLabel
            }
            button.configuration = configuration
            button.accessibilityTraits = season.id == viewModel.selectedSeasonId ? [.button, .selected] : .button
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
        elements.append(UIAction(
            title: String(localized: "sharePlay.action"),
            image: UIImage(systemName: "shareplay"),
            attributes: model.isActivatingSharePlay ? .disabled : [],
        ) { _ in model.onSharePlay() })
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
        if viewModel.canShowFileInfo {
            elements.append(UIMenu(options: .displayInline, children: [UIAction(
                title: String(localized: "media.fileInfo.title"),
                image: UIImage(systemName: "doc.text.magnifyingglass"),
            ) { _ in model.onShowFileInfo() }]))
        }
        return elements
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let next = seasonButtons.first { $0.button === context.nextFocusedView }
        let previous = seasonButtons.first { $0.button === context.previouslyFocusedView }
        if let next {
            model?.onFocusSeason(next.season)
        } else if previous != nil {
            model?.onFocusSeason(nil)
        }
    }
}
