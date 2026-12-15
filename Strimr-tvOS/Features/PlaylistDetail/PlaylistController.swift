import SwiftUI
import UIKit

struct PlaylistScreenActions {
    var environment: EnvironmentValues
    var onPlay: () -> Void
    var onShuffle: () -> Void
    var onPlayEntry: (PlaylistEntry) -> Void
    var onSelectMedia: (MediaDisplayItem) -> Void
    var onRename: () -> Void
    var onDelete: () -> Void
}

extension PlaylistDetailViewModel {
    func heroArtwork(spoilerProtection: SpoilerProtectionLevel) -> HeroArtwork? {
        entries.lazy.compactMap(\.media.playableItem).first.map {
            HeroArtwork(media: $0, spoilerProtection: spoilerProtection)
        }
    }
}

final class PlaylistController: UIViewController, UICollectionViewDelegate {
    private nonisolated enum Section: Hashable {
        case header
        case entries
    }

    private nonisolated enum Row: Hashable {
        case header
        case entry(String)
        case message
    }

    var actions: PlaylistScreenActions? {
        didSet { setNeedsUpdateProperties() }
    }

    private let viewModel: PlaylistDetailViewModel
    private let header = MediaSetHeaderController()
    private var entriesByID: [String: PlaylistEntry] = [:]
    private var positions: [String: Int] = [:]
    private var isFocusInHeader = false
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private lazy var dataSource = makeDataSource()

    init(viewModel: PlaylistDetailViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [header, collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        addChild(header)
        header.didMove(toParent: self)
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
    }

    override func updateProperties() {
        super.updateProperties()
        guard let actions else { return }
        let interface = actions.environment[SettingsManager.self]?.interface
        let playlist = viewModel.playlist
        let facts = [viewModel.elementsCountText, viewModel.durationText].compactMap(\.self)
        header.model = MediaSetHeaderModel(
            eyebrow: String(localized: playlist.isSmart ? "playlist.kind.smart" : "playlist.kind.regular"),
            title: playlist.title,
            facts: facts.isEmpty ? nil : facts.joined(separator: " · "),
            summary: playlist.summary,
            artwork: viewModel.heroArtwork(spoilerProtection: interface?.spoilerProtection ?? .off),
            canPlay: viewModel.isLoading || !viewModel.entries.isEmpty,
            isBusy: viewModel.isMutating,
            menu: viewModel.canEdit ? manageMenu(actions) : nil,
            environment: actions.environment,
            onPlay: actions.onPlay,
            onShuffle: actions.onShuffle,
        )
        applySnapshot()
    }

    private func manageMenu(_ actions: PlaylistScreenActions) -> UIMenu {
        let attributes: UIMenuElement.Attributes = viewModel.canMutate ? [] : .disabled
        return UIMenu(children: [
            UIAction(
                title: String(localized: "playlist.rename.menuTitle"),
                image: UIImage(systemName: "pencil"),
                attributes: attributes,
            ) { _ in actions.onRename() },
            UIAction(
                title: String(localized: "playlist.delete.menuTitle"),
                image: UIImage(systemName: "trash"),
                attributes: attributes.union(.destructive),
            ) { _ in actions.onDelete() },
        ])
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections([.header, .entries])
        snapshot.appendItems([.header], toSection: .header)
        var entries: [String: PlaylistEntry] = [:]
        var rows: [Row] = []
        var changed: [Row] = []
        for entry in viewModel.entries where entries.updateValue(entry, forKey: entry.id) == nil {
            rows.append(.entry(entry.id))
            if let previous = entriesByID[entry.id], previous != entry {
                changed.append(.entry(entry.id))
            }
        }
        let newPositions = Dictionary(uniqueKeysWithValues: rows.enumerated().compactMap { index, row in
            if case let .entry(id) = row {
                (id, index + 1)
            } else {
                nil
            }
        })
        for (id, position) in newPositions where positions[id] != nil && positions[id] != position {
            changed.append(.entry(id))
        }
        entriesByID = entries
        positions = newPositions
        snapshot.appendItems(rows.isEmpty ? [.message] : rows, toSection: .entries)
        if rows.isEmpty, dataSource.snapshot().itemIdentifiers.contains(.message) {
            changed.append(.message)
        }
        snapshot.reconfigureItems(Array(Set(changed)))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    // MARK: Layout

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, environment in
            guard let self else { return nil }
            if dataSource.sectionIdentifier(for: index) == .header {
                return Self.fullWidthSection(height: .estimated(600))
            }
            guard !entriesByID.isEmpty else {
                let section = Self.fullWidthSection(height: .estimated(400))
                section.contentInsets.top = 32
                return section
            }
            var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
            configuration.backgroundColor = .clear
            let section = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
            section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 0, bottom: 60, trailing: 0)
            return section
        }
    }

    private static func fullWidthSection(height: NSCollectionLayoutDimension) -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: height)
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: size,
            subitems: [NSCollectionLayoutItem(layoutSize: size)],
        )
        return NSCollectionLayoutSection(group: group)
    }

    // MARK: Cells

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Row> {
        let headerCell = UICollectionView.CellRegistration<UICollectionViewCell, Row> { [weak self] cell, _, _ in
            guard let header = self?.header.view, header.superview !== cell.contentView else { return }
            header.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(header)
            NSLayoutConstraint.activate([
                header.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor),
                header.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
                header.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
                header.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor),
            ])
        }
        let entryCell = UICollectionView.CellRegistration<PlaylistEntryCell, Row> { [weak self] cell, _, row in
            guard let self, case let .entry(id) = row, let entry = entriesByID[id] else { return }
            cell.configure(
                entry: entry,
                position: positions[id] ?? 0,
                lastPosition: entriesByID.count,
                context: context(for: entry.media),
            )
        }
        let messageCell = UICollectionView.CellRegistration<UICollectionViewCell, Row> { [weak self] cell, _, _ in
            cell.contentConfiguration = self?.messageConfiguration()
        }
        return UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, row in
            switch row {
            case .header:
                collectionView.dequeueConfiguredReusableCell(using: headerCell, for: indexPath, item: row)
            case .entry:
                collectionView.dequeueConfiguredReusableCell(using: entryCell, for: indexPath, item: row)
            case .message:
                collectionView.dequeueConfiguredReusableCell(using: messageCell, for: indexPath, item: row)
            }
        }
    }

    private func messageConfiguration() -> UIContentUnavailableConfiguration {
        if viewModel.isLoading {
            return .loading()
        }
        var configuration = UIContentUnavailableConfiguration.empty()
        if let errorMessage = viewModel.errorMessage {
            configuration.image = UIImage(systemName: "exclamationmark.triangle.fill")
            configuration.text = errorMessage
            configuration.secondaryText = String(localized: "common.errors.tryAgainLater")
            var button = UIButton.Configuration.bordered()
            button.title = String(localized: "common.actions.retry")
            configuration.button = button
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in
                guard let viewModel = self?.viewModel else { return }
                Task { await viewModel.reload() }
            }
        } else {
            configuration.image = UIImage(systemName: "list.bullet")
            configuration.text = String(localized: "playlist.empty.title")
            configuration.secondaryText = String(localized: "playlist.empty.description")
        }
        return configuration
    }

    private func context(for media: MediaDisplayItem) -> MediaCardCell.Context {
        let environment = actions?.environment ?? EnvironmentValues()
        return MediaCardCell.Context(
            style: MediaCardCell.Style(shape: .landscape, cardWidth: PlaylistEntryCell.artworkSize.width),
            services: environment[ServerRegistry.self]?.services(
                for: media, scoped: environment[MediaServices.self],
            ),
            settings: environment[SettingsManager.self],
            scale: traitCollection.displayScale,
        )
    }

    private func entry(at indexPath: IndexPath) -> PlaylistEntry? {
        guard case let .entry(id) = dataSource.itemIdentifier(for: indexPath) else { return nil }
        return entriesByID[id]
    }

    // MARK: Interaction

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        entry(at: indexPath) != nil
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let entry = entry(at: indexPath) else { return }
        actions?.onPlayEntry(entry)
    }

    func collectionView(
        _: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point _: CGPoint,
    ) -> UIContextMenuConfiguration? {
        guard let actions, let entry = indexPaths.first.flatMap(entry(at:)) else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            self?.menu(for: entry, actions: actions)
        })
    }

    private func menu(for entry: PlaylistEntry, actions: PlaylistScreenActions) -> UIMenu {
        var children: [UIMenuElement] = [
            UIAction(
                title: String(localized: "playlist.actions.playFromHere"),
                image: UIImage(systemName: "play.fill"),
            ) { _ in actions.onPlayEntry(entry) },
            UIAction(
                title: String(localized: "playlist.actions.showDetails"),
                image: UIImage(systemName: "info.circle"),
            ) { _ in actions.onSelectMedia(entry.media) },
        ]
        guard viewModel.canEdit else { return UIMenu(children: children) }
        let viewModel = viewModel
        let move = { (title: String.LocalizationValue, symbol: String, offset: Int) in
            UIAction(
                title: String(localized: title),
                image: UIImage(systemName: symbol),
                attributes: viewModel.canMove(entry, by: offset) ? [] : .disabled,
            ) { _ in Task { await viewModel.move(entry, by: offset) } }
        }
        children.append(UIMenu(options: .displayInline, children: [
            move("playlist.actions.moveUp", "arrow.up", -1),
            move("playlist.actions.moveDown", "arrow.down", 1),
            UIAction(
                title: String(localized: "playlist.actions.remove"),
                image: UIImage(systemName: "minus.circle"),
                attributes: viewModel.canMutate ? .destructive : [.destructive, .disabled],
            ) { _ in Task { await viewModel.remove(entry) } },
        ]))
        return UIMenu(children: children)
    }

    /// Play/Pause plays from the focused entry, as Select does.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .playPause }),
              let cell = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UICollectionViewCell,
              let entry = collectionView.indexPath(for: cell).flatMap(entry(at:))
        else {
            super.pressesBegan(presses, with: event)
            return
        }
        actions?.onPlayEntry(entry)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        isFocusInHeader = context.nextFocusedView?.isDescendant(of: header.view) ?? false
        if let playable = (context.nextFocusedView as? UICollectionViewCell)
            .flatMap(collectionView.indexPath(for:))
            .flatMap(entry(at:))?.media.playableItem
        {
            actions?.environment[MediaFocusModel.self]?.focus(playable)
        }
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity _: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>,
    ) {
        if isFocusInHeader {
            targetContentOffset.pointee.y = -scrollView.adjustedContentInset.top
        }
    }
}

private final class PlaylistEntryCell: UICollectionViewListCell {
    static let artworkSize = CGSize(width: 240, height: 135)

    private let positionLabel = UILabel()
    private var loadTask: Task<Void, Never>?
    private var loadedKey: String?
    private var image: UIImage?
    private var title = ""
    private var subtitle: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        positionLabel.font = .monospacedDigitSystemFont(ofSize: 24, weight: .regular)
        positionLabel.textAlignment = .natural
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        loadTask = nil
        loadedKey = nil
        image = nil
    }

    func configure(entry: PlaylistEntry, position: Int, lastPosition: Int, context: MediaCardCell.Context) {
        let media = entry.media
        let spoilerProtection = context.settings?.interface.spoilerProtection ?? .off
        title = media.displayTitle(spoilerProtection: spoilerProtection)
        subtitle = [media.listSubtitle, media.listMetadataLine].compactMap(\.self).joined(separator: "\n")
        positionLabel.text = position.formatted()
        let widest = lastPosition.formatted() as NSString
        let width = ceil(widest.size(withAttributes: [.font: positionLabel.font as Any]).width)
        accessories = [.customView(configuration: .init(
            customView: positionLabel,
            placement: .leading(),
            reservedLayoutWidth: .custom(width),
        ))]
        accessibilityLabel = [position.formatted(), title, media.listSubtitle].compactMap(\.self)
            .joined(separator: ", ")
        load(media: media, context: context)
        setNeedsUpdateConfiguration()
    }

    private func load(media: MediaDisplayItem, context: MediaCardCell.Context) {
        let key = "\(media.id)-\(media.viewProgressPercentage ?? -1)-\(media.isFullyWatched)"
        guard key != loadedKey else { return }
        loadedKey = key
        loadTask?.cancel()
        image = nil
        let showsBadges = context.settings?.interface.showsWatchStatusBadges ?? true
        let status = CardArtworkStatus(
            progress: media.viewProgressPercentage.map { min(max($0 / 100, 0), 1) },
            watched: showsBadges && media.isFullyWatched,
        )
        let size = Self.artworkSize
        loadTask = Task { [weak self] in
            guard let artwork = await MediaCardCell.image(for: media, context: context) else { return }
            let rendered = status.isEmpty ? artwork : await Task.detached(priority: .userInitiated) {
                CardArtworkRenderer.images(artwork, size: size, scale: context.scale, status: status).resting
            }.value
            guard !Task.isCancelled, let self, loadedKey == key else { return }
            image = rendered
            setNeedsUpdateConfiguration()
        }
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        var content = UIListContentConfiguration.subtitleCell().updated(for: state)
        content.text = title
        content.textProperties.numberOfLines = 2
        content.secondaryText = subtitle
        content.secondaryTextProperties.numberOfLines = 2
        content.image = image ?? Self.placeholder
        content.imageProperties.reservedLayoutSize = Self.artworkSize
        content.imageProperties.maximumSize = Self.artworkSize
        content.imageProperties.cornerRadius = 12
        content.imageToTextPadding = 32
        content.directionalLayoutMargins.top = 16
        content.directionalLayoutMargins.bottom = 16
        contentConfiguration = content
        positionLabel.textColor = content.secondaryTextProperties.resolvedColor()
    }

    private static let placeholder = UIGraphicsImageRenderer(size: artworkSize).image { context in
        UIColor(white: 0.12, alpha: 1).setFill()
        context.fill(CGRect(origin: .zero, size: artworkSize))
    }
}
