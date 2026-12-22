import SwiftUI
import UIKit

enum LiveTVProgramPanel {
    static func make(
        program: LiveTVProgram,
        store: LiveTVStore,
        services: MediaServices?,
        actions: LiveTVScreenActions,
    ) -> PanelController {
        PanelController(
            content: LiveTVProgramController(program: program, store: store, services: services, actions: actions),
            placement: .center,
        )
    }
}

private final class LiveTVProgramController: UIViewController, UICollectionViewDelegate, FocusRowsProviding {
    private nonisolated enum Item: Hashable {
        case header
        case actions
        case error
        case airing(String)
    }

    private nonisolated enum Section: Hashable {
        case header
        case airings
    }

    private static let margin: CGFloat = 56

    private let program: LiveTVProgram
    private let store: LiveTVStore
    private let services: MediaServices?
    private let actions: LiveTVScreenActions
    private let recording: LiveTVRecordingController
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private lazy var dataSource = makeDataSource()
    private let header = LiveTVProgramHeaderView()
    private let buttons = LiveTVProgramButtons()
    private var airings: [String: LiveTVProgram] = [:]
    private var clock: Timer?

    init(program: LiveTVProgram, store: LiveTVStore, services: MediaServices?, actions: LiveTVScreenActions) {
        self.program = program
        self.store = store
        self.services = services
        self.actions = actions
        recording = LiveTVRecordingController(store: store)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var focusRows: [FocusRow] {
        [FocusRow(buttons, entry: .first)]
            + (dataSource.index(for: .airings).map { [.section($0, of: collectionView)] } ?? [])
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [buttons, collectionView]
    }

    private var current: LiveTVProgram {
        store.programs.first { $0.identity == program.identity } ?? program
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.contentInset = UIEdgeInsets(top: 48, left: 0, bottom: 48, right: 0)
        PanelList.install(collectionView, in: self)
        buttons.onAction = { [weak self] action in self?.perform(action) }
        Task { [recording, current] in await recording.loadTemplate(for: current) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        clock?.invalidate()
        clock = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.setNeedsUpdateProperties() }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        clock?.invalidate()
        clock = nil
    }

    override func updateProperties() {
        super.updateProperties()
        let current = current
        let now = Date()
        header.show(current, channel: store.channel(for: current.channelIdentity), services: services, now: now)
        var buttonActions: [LiveTVProgramButtons.Action] = []
        if current.isCurrentlyAiring {
            buttonActions.append(.watch)
            if store.service.supportsServerCaptureBuffer {
                buttonActions.append(.watchFromStart)
            }
        }
        buttonActions += recording.actions(for: current).map(LiveTVProgramButtons.Action.recording)
        buttons.update(buttonActions, isSubmitting: recording.isSubmitting)

        let others = LiveTVShelves.otherAirings(of: current, in: store.programs, now: now)
        airings = Dictionary(others.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.header])
        snapshot.appendItems(buttonActions.isEmpty ? [.header] : [.header, .actions], toSection: .header)
        if recording.errorMessage != nil {
            snapshot.appendItems([.error], toSection: .header)
        }
        if !others.isEmpty {
            snapshot.appendSections([.airings])
            snapshot.appendItems(others.map { .airing($0.id) }, toSection: .airings)
        }
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter(dataSource.snapshot().itemIdentifiers.contains))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    // MARK: Layout

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, environment in
            let sections = self?.dataSource.snapshot().sectionIdentifiers ?? []
            if sections.indices.contains(index), sections[index] == .airings {
                var configuration = UICollectionLayoutListConfiguration(appearance: .grouped)
                configuration.backgroundColor = .clear
                configuration.headerMode = .supplementary
                let section = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
                section.contentInsets.leading = Self.margin
                section.contentInsets.trailing = Self.margin
                return section
            }
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(200))
            let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(
                layoutSize: size,
            )])
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = 32
            section.contentInsets = NSDirectionalEdgeInsets(
                top: 0, leading: Self.margin, bottom: 24, trailing: Self.margin,
            )
            return section
        }
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let viewCell = UICollectionView.CellRegistration<LiveTVHostCell, Item> { [weak self] cell, _, item in
            guard let self else { return }
            switch item {
            case .header: cell.host(header)
            case .actions: cell.host(buttons)
            case .error, .airing: break
            }
        }
        let errorCell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, _ in
            var configuration = UIListContentConfiguration.cell()
            configuration.text = self?.recording.errorMessage
            configuration.textProperties.color = .systemRed
            cell.contentConfiguration = configuration
            cell.backgroundConfiguration = .clear()
        }
        let airingCell = UICollectionView
            .CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
                guard let self, case let .airing(id) = item, let airing = airings[id] else { return }
                var configuration = UIListContentConfiguration.subtitleCell()
                configuration.text = Self.timeRange(airing)
                configuration.secondaryText = store.channel(for: airing.channelIdentity)?.displayTitle
                configuration.secondaryTextProperties.color = .systemGray
                cell.contentConfiguration = configuration
                if airing.isScheduledForRecording {
                    let image = UIImageView(image: UIImage(systemName: "record.circle.fill"))
                    image.tintColor = UIColor(Color.recordingIndicator)
                    cell.accessories = [.customView(configuration: .init(customView: image, placement: .trailing()))]
                    cell.accessibilityValue = String(localized: "livetv.badge.scheduled")
                } else if recording.canManageRecordings {
                    cell.accessories = [.label(text: String(localized: "livetv.record"))]
                    cell.accessibilityValue = nil
                } else {
                    cell.accessories = []
                    cell.accessibilityValue = nil
                }
            }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader,
        ) { header, _, _ in
            var content = UIListContentConfiguration.groupedHeader()
            content.text = String(localized: "livetv.program.otherAirings")
            header.contentConfiguration = content
        }
        let dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) {
            collectionView, indexPath, item in
            switch item {
            case .header, .actions:
                collectionView.dequeueConfiguredReusableCell(using: viewCell, for: indexPath, item: item)
            case .error:
                collectionView.dequeueConfiguredReusableCell(using: errorCell, for: indexPath, item: item)
            case .airing:
                collectionView.dequeueConfiguredReusableCell(using: airingCell, for: indexPath, item: item)
            }
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    static func timeRange(_ program: LiveTVProgram) -> String {
        program.startDate.formatted(.dateTime.weekday().day().month().hour().minute())
            + " – " + program.endDate.formatted(date: .omitted, time: .shortened)
    }

    // MARK: Interaction

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        if case .airing = dataSource.itemIdentifier(for: indexPath) {
            true
        } else {
            false
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard case let .airing(id) = dataSource.itemIdentifier(for: indexPath), let airing = airings[id],
              !airing.isScheduledForRecording, recording.canManageRecordings, !recording.isSubmitting
        else { return }
        Task { [recording] in await recording.record(airing, series: false) }
    }

    private func perform(_ action: LiveTVProgramButtons.Action) {
        let current = current
        switch action {
        case .watch:
            actions.tuneProgram(current, false)
        case .watchFromStart:
            actions.tuneProgram(current, true)
        case .recording(.record):
            Task { [recording] in await recording.record(current, series: false) }
        case .recording(.recordSeries):
            Task { [recording] in await recording.record(current, series: true) }
        case .recording(.options):
            guard let template = recording.template(for: current) else { return }
            present(DVROptionsPanel.make(program: current, template: template, store: store), animated: true)
        case let .recording(stop):
            confirm(stop)
        }
    }

    private func confirm(_ action: LiveTVRecordingAction) {
        let isSeries = if case .stopSeries = action {
            true
        } else {
            false
        }
        let alert = UIAlertController(
            title: String(localized: isSeries ? "livetv.recording.stopSeries.confirm" :
                "livetv.recording.cancel.confirm"),
            message: current.showTitle,
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(
            title: String(localized: isSeries ? "livetv.recording.stopSeries" : "livetv.recording.cancel"),
            style: .destructive,
        ) { [weak self, recording] _ in
            Task {
                if await recording.stop(action) {
                    self?.presentingViewController?.dismiss(animated: true)
                }
            }
        })
        alert.addAction(UIAlertAction(title: String(localized: "common.cancel"), style: .cancel))
        present(alert, animated: true)
    }
}

/// Hosts views the controller keeps, so their buttons keep focus across updates.
private final class LiveTVHostCell: UICollectionViewCell {
    func host(_ hosted: UIView) {
        guard hosted.superview !== contentView else { return }
        contentView.subviews.forEach { $0.removeFromSuperview() }
        hosted.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(hosted)
        NSLayoutConstraint.activate([
            hosted.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            hosted.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            hosted.topAnchor.constraint(equalTo: contentView.topAnchor),
            hosted.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }
}

private final class LiveTVProgramButtons: UIView {
    enum Action: Hashable {
        case watch
        case watchFromStart
        case recording(LiveTVRecordingAction)
    }

    var onAction: ((Action) -> Void)?
    private let stack = UIStackView()
    private var buttons: [Action: UIButton] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.spacing = 24
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.heightAnchor.constraint(greaterThanOrEqualToConstant: HeroButtonStyle.height),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Keeps the buttons that stay, so the one in focus keeps it when a recording template arrives.
    func update(_ actions: [Action], isSubmitting: Bool) {
        for (action, button) in buttons where !actions.contains(action) {
            button.removeFromSuperview()
            buttons[action] = nil
        }
        for (index, action) in actions.enumerated() {
            let button = buttons[action] ?? makeButton(action)
            buttons[action] = button
            if stack.arrangedSubviews.firstIndex(of: button) != index {
                stack.insertArrangedSubview(button, at: index)
            }
            if case .recording = action {
                button.isEnabled = !isSubmitting || action == .recording(.options)
            }
        }
    }

    private func makeButton(_ action: Action) -> UIButton {
        var configuration: UIButton.Configuration
        switch action {
        case .watch:
            configuration = HeroButtonStyle.play
            configuration.title = String(localized: "livetv.watchLive")
        case .watchFromStart:
            configuration = HeroButtonStyle.muted(symbol: "backward.end.fill")
            configuration.title = String(localized: "livetv.watchFromStart")
        case .recording(.record):
            configuration = HeroButtonStyle.muted(symbol: "record.circle")
            configuration.title = String(localized: "livetv.record")
        case .recording(.recordSeries):
            configuration = HeroButtonStyle.muted(symbol: "square.stack")
            configuration.title = String(localized: "livetv.recordSeries")
        case .recording(.options):
            configuration = HeroButtonStyle.muted(symbol: "slider.horizontal.3")
            configuration.title = String(localized: "livetv.recording.options")
        case .recording(.stopRecording):
            configuration = HeroButtonStyle.muted(symbol: "stop.circle")
            configuration.title = String(localized: "livetv.stopRecord")
        case .recording(.stopSeries):
            configuration = HeroButtonStyle.muted(symbol: "stop.circle")
            configuration.title = String(localized: "livetv.recording.stopSeries")
        }
        let button = UIButton(configuration: configuration)
        button.heightAnchor.constraint(equalToConstant: HeroButtonStyle.height).isActive = true
        button.addAction(UIAction { [weak self] _ in self?.onAction?(action) }, for: .primaryActionTriggered)
        return button
    }
}

private final class LiveTVProgramHeaderView: UIView {
    private static let artworkWidth: CGFloat = 560

    private let artwork = UIImageView()
    private let title = UILabel()
    private let episode = UILabel()
    private let logo = UIImageView()
    private let channel = UILabel()
    private let time = UILabel()
    private let badges = UIStackView()
    private let progress = UIProgressView(progressViewStyle: .default)
    private let summary = UILabel()
    private lazy var channelRow = UIStackView(arrangedSubviews: [logo, channel])
    private var artworkPath: String?
    private var logoPath: String?
    private var loadTask: Task<Void, Never>?
    private var logoTask: Task<Void, Never>?
    private lazy var artworkWidth = artwork.widthAnchor.constraint(equalToConstant: Self.artworkWidth)

    override init(frame: CGRect) {
        super.init(frame: frame)
        artwork.contentMode = .scaleAspectFill
        artwork.clipsToBounds = true
        artwork.backgroundColor = UIColor(white: 0.12, alpha: 1)
        artwork.layer.cornerRadius = LayoutMetrics.cardCornerRadius
        artwork.layer.cornerCurve = .continuous
        title.font = .systemFont(ofSize: 38, weight: .bold)
        title.textColor = UIColor(Color.textPrimary)
        title.numberOfLines = 2
        for label in [episode, channel, time] {
            label.font = .systemFont(ofSize: 24)
            label.textColor = UIColor(Color.textSecondary)
        }
        logo.contentMode = .scaleAspectFit
        logo.widthAnchor.constraint(equalToConstant: 72).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 40).isActive = true
        channelRow.spacing = 12
        channelRow.alignment = .center
        badges.spacing = 8
        progress.progressTintColor = UIColor(Color.liveIndicator)
        summary.font = .systemFont(ofSize: 26)
        summary.textColor = UIColor(Color.textSecondary)
        summary.numberOfLines = 8
        let text = UIStackView(arrangedSubviews: [title, episode, channelRow, time, badges, progress, summary])
        text.axis = .vertical
        text.alignment = .leading
        text.spacing = 10
        text.setCustomSpacing(20, after: progress)
        for view in [artwork, text] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let textLeading = text.leadingAnchor.constraint(equalTo: artwork.trailingAnchor, constant: 40)
        NSLayoutConstraint.activate([
            artwork.leadingAnchor.constraint(equalTo: leadingAnchor),
            artwork.topAnchor.constraint(equalTo: topAnchor),
            artworkWidth,
            artwork.heightAnchor.constraint(equalTo: artwork.widthAnchor, multiplier: 9 / 16),
            artwork.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            textLeading,
            text.trailingAnchor.constraint(equalTo: trailingAnchor),
            text.topAnchor.constraint(equalTo: topAnchor),
            text.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            progress.widthAnchor.constraint(equalTo: text.widthAnchor, multiplier: 0.6),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ program: LiveTVProgram, channel: LiveTVChannel?, services: MediaServices?, now: Date) {
        title.text = program.showTitle
        episode.text = program.episodeLabel
        episode.isHidden = program.episodeLabel == nil
        self.channel.text = channel?.displayTitle
        channelRow.isHidden = channel == nil
        logo.isHidden = channel?.thumbPath == nil
        time.text = LiveTVProgramController.timeRange(program)
        badges.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if program.isLive {
            badges.addArrangedSubview(LiveTVBadge.make("livetv.badge.live", color: UIColor(Color.liveIndicator)))
        }
        if program.isPremiere {
            badges.addArrangedSubview(LiveTVBadge.make("livetv.badge.new", color: UIColor(Color.textPrimary)))
        }
        if program.isRecording {
            badges.addArrangedSubview(LiveTVBadge.make(
                "livetv.recording.status.recording", color: UIColor(Color.recordingIndicator),
            ))
        } else if program.isScheduledForRecording {
            badges.addArrangedSubview(LiveTVBadge.make("livetv.badge.scheduled", color: UIColor(Color.textPrimary)))
        }
        badges.isHidden = badges.arrangedSubviews.isEmpty
        progress.isHidden = !program.isAiring(at: now)
        progress.progress = Float(program.progress(at: now))
        summary.text = program.summary
        summary.isHidden = program.summary?.isEmpty ?? true
        accessibilityElements = [title, episode, self.channel, time, badges, summary]
        load(artwork: program.artPath ?? program.thumbPath, logo: channel?.thumbPath, services: services)
    }

    private func load(artwork path: String?, logo logoPath: String?, services: MediaServices?) {
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        artwork.isHidden = path == nil
        artworkWidth.constant = path == nil ? 0 : Self.artworkWidth
        if path != artworkPath {
            artworkPath = path
            loadTask?.cancel()
            artwork.image = nil
            let context = MediaCardCell.Context(
                style: MediaCardCell.Style(shape: .landscape, cardWidth: Self.artworkWidth), services: services,
                settings: nil, scale: scale, liftsOnFocus: false,
            )
            loadTask = Task { [weak self] in
                let image = await MediaCardCell.image(path: path, context: context)
                guard !Task.isCancelled, let self, artworkPath == path else { return }
                artwork.image = image
            }
        }
        if logoPath != self.logoPath {
            self.logoPath = logoPath
            logoTask?.cancel()
            logo.image = nil
            let context = MediaCardCell.Context(
                style: MediaCardCell.Style(shape: .landscape, cardWidth: 72), services: services, settings: nil,
                scale: scale, liftsOnFocus: false,
            )
            logoTask = Task { [weak self] in
                let image = await MediaCardCell.image(path: logoPath, context: context)
                guard !Task.isCancelled, let self, self.logoPath == logoPath else { return }
                logo.image = image
            }
        }
    }
}
