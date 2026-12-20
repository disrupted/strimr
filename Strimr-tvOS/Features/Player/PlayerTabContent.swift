import SwiftUI
import UIKit

/// Chapters or the play queue as a row of cards below the timeline.
final class PlayerCardRowController: UIViewController, UICollectionViewDelegate {
    enum Kind {
        case chapters
        case queue
    }

    private nonisolated enum Entry: Hashable {
        case chapter(String)
        case queueItem(UUID)
    }

    static let cardWidth: CGFloat = 320
    private static let spacing: CGFloat = 40

    private let chrome: PlayerChrome
    private let environment: EnvironmentValues
    private let kind: Kind
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private var dataSource: UICollectionViewDiffableDataSource<Int, Entry>!
    private var entries: [Entry] = []
    private var currentEntry: Entry?
    private var hasScrolledToCurrent = false

    init(chrome: PlayerChrome, environment: EnvironmentValues, kind: Kind) {
        self.chrome = chrome
        self.environment = environment
        self.kind = kind
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var style: MediaCardCell.Style {
        MediaCardCell.Style(shape: .landscape, cardWidth: Self.cardWidth, showsLabels: true)
    }

    private var cardContext: MediaCardCell.Context {
        MediaCardCell.Context(
            style: style,
            services: chrome.viewModel.artworkServices,
            settings: environment[SettingsManager.self],
            scale: traitCollection.displayScale,
        )
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .clear
        collectionView.clipsToBounds = false
        collectionView.remembersLastFocusedIndexPath = false
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.delegate = self
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        let margin = PlayerControlsLayout.horizontalMargin
        NSLayoutConstraint.activate([
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: -margin),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: margin),
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let registration = UICollectionView.CellRegistration<MediaCardCell, Entry> { [weak self] cell, _, entry in
            self?.configure(cell, with: entry)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { view, indexPath, entry in
            view.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: entry)
        }
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        let style = style
        let size = NSCollectionLayoutSize(
            widthDimension: .absolute(style.cardWidth),
            heightDimension: .absolute(style.cellHeight),
        )
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: size,
            subitems: [NSCollectionLayoutItem(layoutSize: size)],
        )
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = Self.spacing
        let margin = PlayerControlsLayout.horizontalMargin
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: margin, bottom: 0, trailing: margin)
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.scrollDirection = .horizontal
        return UICollectionViewCompositionalLayout(section: section, configuration: configuration)
    }

    override func updateProperties() {
        super.updateProperties()
        let viewModel = chrome.viewModel
        let entries: [Entry]
        let current: Entry?
        switch kind {
        case .chapters:
            entries = viewModel.chapters.map { .chapter($0.id) }
            current = viewModel.chapters.first { $0.contains(time: viewModel.position) }.map { .chapter($0.id) }
        case .queue:
            let items = viewModel.queueItems
            entries = items.map { .queueItem($0.id) }
            current = viewModel.queueCurrentIndex
                .flatMap { items.indices.contains($0) ? .queueItem(items[$0].id) : nil }
        }
        let previousCurrent = currentEntry
        currentEntry = current
        if entries != self.entries {
            self.entries = entries
            var snapshot = NSDiffableDataSourceSnapshot<Int, Entry>()
            snapshot.appendSections([0])
            snapshot.appendItems(entries)
            dataSource.apply(snapshot, animatingDifferences: false)
        } else if previousCurrent != current {
            var snapshot = dataSource.snapshot()
            snapshot.reconfigureItems([previousCurrent, current].compactMap(\.self))
            dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !hasScrolledToCurrent, collectionView.bounds.width > 0, let indexPath = currentIndexPath else { return }
        hasScrolledToCurrent = true
        collectionView.layoutIfNeeded()
        collectionView.scrollToItem(at: indexPath, at: .centeredHorizontally, animated: false)
    }

    private var currentIndexPath: IndexPath? {
        currentEntry.flatMap { dataSource.indexPath(for: $0) }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    func indexPathForPreferredFocusedView(in _: UICollectionView) -> IndexPath? {
        currentIndexPath ?? (entries.isEmpty ? nil : IndexPath(item: 0, section: 0))
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let entry = dataSource.itemIdentifier(for: indexPath) else { return }
        let viewModel = chrome.viewModel
        switch entry {
        case let .chapter(id):
            if let chapter = viewModel.chapters.first(where: { $0.id == id }) {
                chrome.selectChapter(chapter)
            }
        case let .queueItem(id):
            if let index = viewModel.queueItems.firstIndex(where: { $0.id == id }) {
                chrome.selectQueueItem(at: index)
            }
        }
    }

    func collectionView(
        _: UICollectionView,
        didUpdateFocusIn _: UICollectionViewFocusUpdateContext,
        with _: UIFocusAnimationCoordinator,
    ) {
        chrome.registerInteraction()
    }

    private func configure(_ cell: MediaCardCell, with entry: Entry) {
        let viewModel = chrome.viewModel
        let isCurrent = entry == currentEntry
        let nowPlaying = isCurrent ? String(localized: "player.queue.current") : nil
        switch entry {
        case let .chapter(id):
            guard let chapter = viewModel.chapters.first(where: { $0.id == id }) else { return }
            cell.configure(
                still: MediaCardCell.Still(
                    id: chapter.id,
                    title: chapter.displayTitle,
                    detail: chapter.startTimeText,
                    artworkPath: chapter.thumbPath,
                    badge: nowPlaying,
                ),
                context: cardContext,
            )
            cell.accessibilityLabel = chapter.accessibilityDescription(
                totalCount: viewModel.chapters.count,
                isCurrent: isCurrent,
            )
            cell.contentView.alpha = 1
        case let .queueItem(id):
            guard let index = viewModel.queueItems.firstIndex(where: { $0.id == id }) else { return }
            let media = viewModel.queueItems[index].media
            cell.configure(media: .playable(media), context: cardContext, badge: nowPlaying)
            let isPlayed = index < (viewModel.queueCurrentIndex ?? 0)
            cell.contentView.alpha = isPlayed ? 0.5 : 1
        }
    }
}

/// The playing item's details, beside a way back to its start.
final class PlayerInfoTabController: UIViewController {
    private let chrome: PlayerChrome
    private let environment: EnvironmentValues
    private let card = UIVisualEffectView(effect: UIGlassEffect())
    private let poster = UIImageView()
    private let text = MediaHeroTextView()
    private let restartButton = UIButton(configuration: .bordered())
    private var posterKey: String?
    private var posterTask: Task<Void, Never>?

    private static let posterWidth: CGFloat = 180

    init(chrome: PlayerChrome, environment: EnvironmentValues) {
        self.chrome = chrome
        self.environment = environment
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        posterTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        card.cornerConfiguration = .uniformCorners(radius: .fixed(LayoutMetrics.overlayCornerRadius))
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        poster.contentMode = .scaleAspectFill
        poster.clipsToBounds = true
        poster.layer.cornerRadius = LayoutMetrics.cardCornerRadius
        poster.layer.cornerCurve = .continuous
        poster.backgroundColor = UIColor(white: 0.12, alpha: 1)

        var restart = UIButton.Configuration.bordered()
        restart.title = String(localized: "common.actions.playFromStart")
        restart.image = UIImage(systemName: "arrow.counterclockwise")
        restart.imagePadding = 12
        restart.cornerStyle = .capsule
        restartButton.configuration = restart
        restartButton.addAction(
            UIAction { [weak self] _ in self?.chrome.restartFromBeginning() },
            for: .primaryActionTriggered,
        )
        restartButton.setContentHuggingPriority(.required, for: .horizontal)
        restartButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [poster, text, restartButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 32
        row.setCustomSpacing(48, after: text)
        row.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            card.topAnchor.constraint(equalTo: view.topAnchor),
            card.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: 28),
            row.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -40),
            row.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: 28),
            row.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -28),
            poster.widthAnchor.constraint(equalToConstant: Self.posterWidth),
            poster.heightAnchor.constraint(equalTo: poster.widthAnchor, multiplier: 1.5),
            text.heightAnchor.constraint(lessThanOrEqualTo: row.heightAnchor),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        text.maxHeight = card.bounds.height - 56
    }

    override func updateProperties() {
        super.updateProperties()
        let viewModel = chrome.viewModel
        guard let media = viewModel.media else { return }
        text.show(
            MediaHeroTextContent(
                media: media,
                logoPath: nil,
                badges: [],
                reservesLines: false,
                namesStandardEdition: false,
                userRating: nil,
                spoilerProtection: .off,
                showsTitleLogo: false,
                eyebrow: media.type == .episode ? media.grandparentTitle : nil,
            ),
            services: viewModel.artworkServices,
            animated: false,
        )
        restartButton.isHidden = !PlayerRestartButton.isAvailable(at: viewModel.position)
        loadPoster(for: media)
    }

    private func loadPoster(for media: MediaItem) {
        let key = media.id
        guard posterKey != key else { return }
        posterKey = key
        posterTask?.cancel()
        poster.image = nil
        let context = MediaCardCell.Context(
            style: MediaCardCell.Style(shape: .portrait, cardWidth: Self.posterWidth),
            services: chrome.viewModel.artworkServices,
            settings: environment[SettingsManager.self],
            scale: traitCollection.displayScale,
            liftsOnFocus: false,
        )
        posterTask = Task { [weak self] in
            let image = await MediaCardCell.image(for: .playable(media), context: context)
            guard !Task.isCancelled, let self, posterKey == key else { return }
            poster.image = image
        }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        restartButton.isHidden ? [] : [restartButton]
    }
}
