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

/// The playing item's details: its poster, title and facts, and a summary that opens in full.
final class PlayerInfoTabController: UIViewController {
    static let height: CGFloat = 281

    private static let posterHeight: CGFloat = 225
    private static let padding: CGFloat = 28
    private static let secondaryText = UIColor(white: 1, alpha: 0.65)

    private let chrome: PlayerChrome
    private let environment: EnvironmentValues
    private let card = UIVisualEffectView(effect: UIGlassEffect())
    private let poster = UIImageView()
    private let eyebrowLabel = UILabel()
    private let titleLabel = UILabel()
    private let factsLabel = UILabel()
    private let factsRow = UIStackView()
    private let summary = HeroSummaryControl()
    private var shownMedia: MediaItem?
    private var posterTask: Task<Void, Never>?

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

        eyebrowLabel.font = .systemFont(ofSize: 24, weight: .medium)
        eyebrowLabel.textColor = Self.secondaryText
        titleLabel.font = .systemFont(ofSize: 44, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.accessibilityTraits = .header
        factsLabel.font = .systemFont(ofSize: 24)
        factsLabel.textColor = Self.secondaryText
        factsLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        factsRow.spacing = 14
        factsRow.alignment = .center
        summary.allowsExpansion = true
        summary.lineLimit = 2
        summary.addAction(UIAction { [weak self] _ in self?.showFullSummary() }, for: .primaryActionTriggered)

        let column = UIStackView(arrangedSubviews: [eyebrowLabel, titleLabel, factsRow, summary])
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = 8
        column.setCustomSpacing(12, after: titleLabel)
        // The platter of a focused summary reaches past its text and would cover the facts.
        column.setCustomSpacing(12 + HeroSummaryControl.platterInsets.height, after: factsRow)

        let row = UIStackView(arrangedSubviews: [poster, column])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 36
        row.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            card.topAnchor.constraint(equalTo: view.topAnchor),
            card.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: Self.padding),
            row.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -48),
            row.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: Self.padding),
            poster.heightAnchor.constraint(equalToConstant: Self.posterHeight),
            poster.widthAnchor.constraint(equalTo: poster.heightAnchor, multiplier: 2 / 3),
            factsRow.widthAnchor.constraint(lessThanOrEqualTo: column.widthAnchor),
            summary.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
    }

    override func updateProperties() {
        super.updateProperties()
        guard let media = chrome.viewModel.media, media != shownMedia else { return }
        shownMedia = media
        let isEpisode = media.type == .episode

        let eyebrow = isEpisode ? [media.grandparentTitle, media.tertiaryLabel].compactMap(\.self) : []
        eyebrowLabel.text = eyebrow.joined(separator: " \u{00B7} ")
        eyebrowLabel.isHidden = eyebrow.isEmpty
        let title = isEpisode ? media.title.trimmingCharacters(in: .whitespaces) : ""
        titleLabel.text = title.isEmpty ? media.primaryLabel : title

        let facts = MediaFactsFormatter.facts(for: media)
        let tokens = facts.tokens.filter { !isEpisode || $0 != media.tertiaryLabel }
        factsRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if !tokens.isEmpty {
            factsLabel.text = tokens.joined(separator: " \u{00B7} ")
            factsRow.addArrangedSubview(factsLabel)
        }
        if let rating = facts.contentRating {
            let badge = HeroBadgeView(text: rating)
            badge.accessibilityLabel = String(localized: "media.detail.contentRating \(rating)")
            factsRow.addArrangedSubview(badge)
        }
        factsRow.isHidden = factsRow.arrangedSubviews.isEmpty

        summary.setText(media.summary.flatMap { $0.isEmpty ? nil : $0 })
        loadPoster(for: media)
    }

    private func showFullSummary() {
        guard let media = shownMedia else { return }
        let controller = DetailSummaryController(
            media: media,
            logoPath: media.preferredLogoPath,
            environment: environment,
            overVideo: true,
        )
        presentFromFront(controller) { true }
    }

    private func loadPoster(for media: MediaItem) {
        let key = media.id
        posterTask?.cancel()
        poster.image = nil
        let context = MediaCardCell.Context(
            style: MediaCardCell.Style(shape: .portrait, cardWidth: Self.posterHeight * 2 / 3),
            services: chrome.viewModel.artworkServices,
            settings: environment[SettingsManager.self],
            scale: traitCollection.displayScale,
            liftsOnFocus: false,
        )
        posterTask = Task { [weak self] in
            let image = await MediaCardCell.image(for: .playable(media), context: context)
            guard !Task.isCancelled, let self, shownMedia?.id == key else { return }
            poster.image = image
        }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [summary]
    }
}
