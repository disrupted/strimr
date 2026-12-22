import SwiftUI
import UIKit

final class LiveTVGuideController: UIViewController, LiveTVSectionController, FocusRowsProviding {
    /// After this long away, the guide comes back on the current time rather than where it was left.
    private static let recenterDelay: TimeInterval = 10 * 60

    var environment = EnvironmentValues() {
        didSet { setNeedsUpdateProperties() }
    }

    private let store: LiveTVStore
    private let actions: LiveTVScreenActions
    private let banner = LiveTVGuideBannerView()
    private let filterScroll = UIScrollView()
    private let filterStack = UIStackView()
    private var filterButtons: [LiveTVGuideFilter: UIButton] = [:]
    private let manageButton = LiveTVChip.make(
        title: String(localized: "livetv.favorites.manage"), symbol: "arrow.up.arrow.down",
    )
    private let sortButton = LiveTVChip.make(symbol: "arrow.up.arrow.down")
    private let dayButton = LiveTVChip.make(symbol: "calendar")
    private let nowButton = LiveTVChip.make(title: String(localized: "livetv.guide.now"), symbol: "clock")
    private let emptyView = UIContentUnavailableView(configuration: .empty())
    private var grid: LiveTVGuideGridController?
    private let gridContainer = UIView()
    private var filter = LiveTVGuideFilter.all
    private var focusedProgram: LiveTVProgram?
    private var channels: [LiveTVChannel] = []
    private var hasScrolled = false
    private var lastSeen: Date?
    private var handledPlaybackEnd: Date?

    init(store: LiveTVStore, actions: LiveTVScreenActions) {
        self.store = store
        self.actions = actions
        handledPlaybackEnd = store.playbackEndedAt
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var focusRows: [FocusRow] {
        [
            FocusRow(filterScroll, entry: .selected(filterButtons[filter])),
            FocusRow(
                contains: { [gridContainer] in $0.isDescendant(of: gridContainer) },
                keeps: { [weak self] view, heading in heading == .down || self?.grid?.isInFirstRow(view) == false },
                target: { .system },
            ),
        ]
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [grid as (any UIFocusEnvironment)?, filterButtons[filter]].compactMap(\.self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let safeArea = view.safeAreaLayoutGuide
        filterStack.spacing = LayoutMetrics.chipSpacing
        filterStack.alignment = .center
        filterStack.translatesAutoresizingMaskIntoConstraints = false
        filterScroll.addSubview(filterStack)
        filterScroll.clipsToBounds = false
        filterScroll.showsHorizontalScrollIndicator = false
        filterScroll.contentInsetAdjustmentBehavior = .never
        for view in [banner, filterScroll, gridContainer, emptyView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            self.view.addSubview(view)
        }
        emptyView.setContentHuggingPriority(.fittingSizeLevel, for: .vertical)
        let fitWidth = filterStack.widthAnchor.constraint(equalToConstant: 0)
        fitWidth.priority = .fittingSizeLevel
        NSLayoutConstraint.activate([
            fitWidth,
            banner.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            banner.topAnchor.constraint(equalTo: view.topAnchor),
            banner.heightAnchor.constraint(equalToConstant: LiveTVGuideBannerView.height),
            filterScroll.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            filterScroll.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            filterScroll.topAnchor.constraint(equalTo: banner.bottomAnchor, constant: 20),
            filterScroll.heightAnchor.constraint(equalTo: filterStack.heightAnchor),
            filterStack.leadingAnchor.constraint(equalTo: filterScroll.contentLayoutGuide.leadingAnchor),
            filterStack.trailingAnchor.constraint(equalTo: filterScroll.contentLayoutGuide.trailingAnchor),
            filterStack.topAnchor.constraint(equalTo: filterScroll.contentLayoutGuide.topAnchor),
            filterStack.bottomAnchor.constraint(equalTo: filterScroll.contentLayoutGuide.bottomAnchor),
            gridContainer.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            gridContainer.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            gridContainer.topAnchor.constraint(equalTo: filterScroll.bottomAnchor, constant: 20),
            gridContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            emptyView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            emptyView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emptyView.topAnchor.constraint(equalTo: gridContainer.topAnchor),
            emptyView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        manageButton.addAction(UIAction { [actions] _ in actions.manageFavorites() }, for: .primaryActionTriggered)
        for button in [sortButton, dayButton] {
            button.showsMenuAsPrimaryAction = true
            button.configuration?.indicator = .popup
        }
        nowButton.addAction(UIAction { [weak self] _ in
            self?.jumpToNow(movesFocus: true)
        }, for: .primaryActionTriggered)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let lastSeen, Date().timeIntervalSince(lastSeen) > Self.recenterDelay {
            jumpToNow(movesFocus: false)
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        lastSeen = Date()
    }

    func scroll(to request: LiveTVGuideScrollRequest) {
        if filter != .all, !channels.contains(where: { $0.identity == request.channel }) {
            filter = .all
            setNeedsUpdateProperties()
        }
        hasScrolled = true
        updatePropertiesIfNeeded()
        grid?.perform(request)
        if request.movesFocus {
            view.layoutIfNeeded()
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        }
    }

    // MARK: Content

    private var filters: [LiveTVGuideFilter] {
        let available = Set(store.programs.flatMap(\.categories))
        return [.all, .favorites] + LiveTVShelves.categoryOrder.filter(available.contains).map { .category($0) }
    }

    private func channels(for filter: LiveTVGuideFilter) -> [LiveTVChannel] {
        switch filter {
        case .all:
            return store.channels
        case .favorites:
            return store.favoriteChannels
        case let .category(category):
            let matching = Set(store.programs.filter { $0.categories.contains(category) }.map(\.channelIdentity))
            return store.channels.filter { matching.contains($0.identity) }
        }
    }

    override func updateProperties() {
        super.updateProperties()
        loadViewIfNeeded()
        let filters = filters
        if !filters.contains(filter) {
            filter = .all
        }
        updateFilterBar(filters)
        channels = channels(for: filter)
        updateBanner()

        if store.playbackEndedAt != handledPlaybackEnd {
            handledPlaybackEnd = store.playbackEndedAt
            if let channel = store.lastPlayedChannel {
                if !store.guideCovers(Date()) {
                    Task { [store] in await store.jumpToNow() }
                }
                grid?.perform(LiveTVGuideScrollRequest(date: Date(), channel: channel, movesFocus: true))
            }
        }

        emptyView.isHidden = !channels.isEmpty
        gridContainer.isHidden = channels.isEmpty
        if channels.isEmpty {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "star")
            configuration.text = String(localized: "livetv.empty.favorites")
            configuration.secondaryText = store.errorMessage
            emptyView.configuration = configuration
            return
        }
        guard let grid = grid ?? makeGrid() else { return }
        grid.update(model: LiveTVGuideGridModel(
            channels: channels,
            programs: store.programs,
            start: store.guideStart,
            end: store.guideEnd,
            playingChannel: store.lastPlayedChannel,
            tintsCategories: environment[SettingsManager.self]?.interface.tintsLiveTVGuideCategories ?? true,
        ))
        if !hasScrolled {
            hasScrolled = true
            grid.perform(LiveTVGuideScrollRequest(date: Date(), movesFocus: false))
        }
    }

    private func makeGrid() -> LiveTVGuideGridController? {
        guard let services = environment[MediaServices.self] else { return nil }
        let grid = LiveTVGuideGridController(services: services)
        grid.actions = LiveTVGuideGridActions(
            openProgram: { [actions] in actions.open($0) },
            showDetails: { [actions] in actions.showDetails($0) },
            tuneChannel: { [actions] in actions.tuneChannel($0) },
            toggleFavorite: { [actions] in actions.toggleFavorite($0) },
            focusProgram: { [weak self] program in
                self?.focusedProgram = program
                self?.updateBanner()
            },
            reachEdge: { [store] forward in Task { await store.extendGuide(forward: forward) } },
        )
        addChild(grid)
        grid.view.frame = gridContainer.bounds
        grid.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        gridContainer.addSubview(grid.view)
        grid.didMove(toParent: self)
        self.grid = grid
        return grid
    }

    private func updateBanner() {
        let program: LiveTVProgram? = if let focused = focusedProgram,
                                         channels.contains(where: { $0.identity == focused.channelIdentity })
        {
            store.programs.first { $0.identity == focused.identity } ?? focused
        } else {
            channels.lazy.compactMap { self.store.currentProgram(on: $0.identity) }.first
        }
        banner.isHidden = program == nil
        if let program {
            banner.show(
                program,
                channel: store.channel(for: program.channelIdentity),
                services: environment[MediaServices.self],
            )
        }
    }

    private func updateFilterBar(_ filters: [LiveTVGuideFilter]) {
        if filters != filterStack.arrangedSubviews.compactMap({ view in
            filterButtons.first { $0.value === view }?.key
        }) {
            filterStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            filterButtons = [:]
            for filter in filters {
                let button = LiveTVChip.make(title: String(localized: filter.title))
                button.addAction(UIAction { [weak self] _ in self?.select(filter) }, for: .primaryActionTriggered)
                filterButtons[filter] = button
                filterStack.addArrangedSubview(button)
            }
            let divider = UIView()
            divider.backgroundColor = UIColor(white: 1, alpha: 0.2)
            divider.widthAnchor.constraint(equalToConstant: 1).isActive = true
            divider.heightAnchor.constraint(equalToConstant: 32).isActive = true
            for view in [manageButton, sortButton, divider, dayButton, nowButton] {
                filterStack.addArrangedSubview(view)
            }
        }
        for (filter, button) in filterButtons {
            LiveTVChip.setSelected(button, filter == self.filter)
        }
        manageButton.isHidden = filter != .favorites || !store.channels.contains(where: \.isFavorite)
        sortButton.isHidden = filter == .favorites
        sortButton.configuration?.title = String(localized: store.channelSort.title)
        sortButton.menu = UIMenu(children: LiveTVChannelSort.allCases.map { sort in
            UIAction(title: String(localized: sort.title), state: store.channelSort == sort ? .on : .off) {
                [weak self] _ in self?.select(sort)
            }
        })
        dayButton.configuration?.title = LiveTVGuideDays.title(store.guideStart.addingTimeInterval(3600))
        dayButton.menu = UIMenu(children: LiveTVGuideDays.days().map { day in
            UIAction(title: LiveTVGuideDays.title(day)) { [weak self] _ in self?.select(day: day) }
        })
    }

    // MARK: Actions

    private func select(_ filter: LiveTVGuideFilter) {
        guard filter != self.filter else { return }
        self.filter = filter
        setNeedsUpdateProperties()
    }

    private func select(_ sort: LiveTVChannelSort) {
        store.channelSort = sort
        if let settings = environment[SettingsManager.self], let server = environment[MediaServices.self]?.identity {
            settings.setLiveTVChannelSort(sort, server: server)
        }
    }

    private func select(day: Date) {
        let start = LiveTVStore.guideStart(forDay: day)
        Task { [weak self, store] in
            await store.load(start: start, force: true)
            self?.scroll(to: LiveTVGuideScrollRequest(date: start, movesFocus: true))
        }
    }

    private func jumpToNow(movesFocus: Bool) {
        let now = Date()
        Task { [weak self, store] in
            if !store.guideCovers(now) {
                await store.jumpToNow()
            }
            self?.scroll(to: LiveTVGuideScrollRequest(date: now, movesFocus: movesFocus))
        }
    }
}

private final class LiveTVGuideBannerView: UIView {
    static let height: CGFloat = 200
    private static let imageWidth: CGFloat = 340

    private let title = UILabel()
    private let facts = UILabel()
    private let badges = UIStackView()
    private let summary = UILabel()
    private let image = UIImageView()
    private var imagePath: String?
    private var imageTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.font = .systemFont(ofSize: 38, weight: .bold)
        title.textColor = UIColor(Color.textPrimary)
        facts.font = .systemFont(ofSize: 24)
        facts.textColor = UIColor(Color.textSecondary)
        summary.font = .systemFont(ofSize: 26)
        summary.textColor = UIColor(Color.textSecondary)
        summary.numberOfLines = 3
        badges.spacing = 6
        let text = UIStackView(arrangedSubviews: [title, facts, badges, summary])
        text.axis = .vertical
        text.alignment = .leading
        text.spacing = 6
        image.contentMode = .scaleAspectFill
        image.clipsToBounds = true
        image.backgroundColor = UIColor(white: 0.12, alpha: 1)
        image.layer.cornerRadius = LayoutMetrics.cardCornerRadius
        image.layer.cornerCurve = .continuous
        for view in [text, image] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: leadingAnchor),
            text.topAnchor.constraint(equalTo: topAnchor),
            text.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            image.leadingAnchor.constraint(equalTo: text.trailingAnchor, constant: 20),
            image.trailingAnchor.constraint(equalTo: trailingAnchor),
            image.topAnchor.constraint(equalTo: topAnchor),
            image.widthAnchor.constraint(equalToConstant: Self.imageWidth),
            image.heightAnchor.constraint(equalToConstant: Self.imageWidth * 9 / 16),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ program: LiveTVProgram, channel: LiveTVChannel?, services: MediaServices?) {
        title.text = program.showTitle
        facts.text = LiveTVText.facts(of: program, channel: channel)
        summary.text = program.summary
        summary.isHidden = program.summary?.isEmpty ?? true
        badges.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if program.isLive {
            badges.addArrangedSubview(LiveTVBadge.make("livetv.badge.live", color: UIColor(Color.liveIndicator)))
        }
        if program.isPremiere {
            badges.addArrangedSubview(LiveTVBadge.make("livetv.badge.new", color: UIColor(Color.textPrimary)))
        }
        if program.isScheduledForRecording {
            badges.addArrangedSubview(LiveTVBadge.make(
                "livetv.badge.recorded",
                color: UIColor(Color.recordingIndicator),
            ))
        }
        badges.isHidden = badges.arrangedSubviews.isEmpty
        loadImage(path: program.thumbPath ?? program.artPath, services: services)
    }

    private func loadImage(path: String?, services: MediaServices?) {
        guard path != imagePath else { return }
        imagePath = path
        imageTask?.cancel()
        image.image = nil
        image.isHidden = path == nil
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        let context = MediaCardCell.Context(
            style: MediaCardCell.Style(shape: .landscape, cardWidth: Self.imageWidth), services: services,
            settings: nil, scale: scale, liftsOnFocus: false,
        )
        imageTask = Task { [weak self] in
            let loaded = await MediaCardCell.image(path: path, context: context)
            guard !Task.isCancelled, let self, imagePath == path else { return }
            image.image = loaded
        }
    }
}

enum LiveTVBadge {
    static func make(_ key: String.LocalizationValue, color: UIColor) -> UIView {
        let label = UILabel()
        label.text = String(localized: key)
        label.font = .systemFont(ofSize: 18, weight: .bold)
        label.textColor = color
        label.translatesAutoresizingMaskIntoConstraints = false
        let capsule = UIView()
        capsule.backgroundColor = UIColor(Color.surfaceRaised)
        capsule.layer.cornerCurve = .continuous
        capsule.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: capsule.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: capsule.trailingAnchor, constant: -10),
            label.topAnchor.constraint(equalTo: capsule.topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: capsule.bottomAnchor, constant: -4),
        ])
        capsule.layer.cornerRadius = (label.font.lineHeight + 8) / 2
        return capsule
    }
}
