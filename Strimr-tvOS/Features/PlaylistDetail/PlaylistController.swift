import SwiftUI
import UIKit

struct PlaylistScreenActions {
    var environment: EnvironmentValues
    var onPlay: () -> Void
    var onShuffle: () -> Void
    var onPlayEntry: (PlaylistEntry) -> Void
    var onSelectMedia: (MediaDisplayItem) -> Void
    var onDeleted: () -> Void
    var onHeaderScroll: (_ progress: CGFloat, _ duration: TimeInterval) -> Void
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

    private lazy var focusCoordinator = FocusCoordinator(self) { [weak self] in self?.focusRows ?? [] }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let target = focusCoordinator.target {
            return [target]
        }
        return [header, collectionView]
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        focusCoordinator.allows(context) && super.shouldUpdateFocus(in: context)
    }

    override func loadView() {
        view = focusCoordinator.makePageView()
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
        if let failure = viewModel.actionFailure, presentedViewController == nil {
            viewModel.actionFailure = nil
            present(PlaylistAlerts.failure(failure), animated: true)
        }
    }

    private func rename() {
        present(PlaylistAlerts.name(
            title: String(localized: "playlist.rename.title"),
            confirmTitle: String(localized: "playlist.rename.action"),
            initialName: viewModel.playlist.title,
        ) { [viewModel] title in
            Task { await viewModel.rename(to: title) }
        }, animated: true)
    }

    private func confirmDeletion(onDeleted: @escaping () -> Void) {
        present(PlaylistAlerts.deletion(playlistTitle: viewModel.playlist.title) { [viewModel] in
            Task {
                if await viewModel.delete() {
                    onDeleted()
                }
            }
        }, animated: true)
    }

    private func manageMenu(_ actions: PlaylistScreenActions) -> UIMenu {
        let attributes: UIMenuElement.Attributes = viewModel.canMutate ? [] : .disabled
        return UIMenu(children: [
            UIAction(
                title: String(localized: "playlist.rename.menuTitle"),
                image: UIImage(systemName: "pencil"),
                attributes: attributes,
            ) { [weak self] _ in self?.rename() },
            UIAction(
                title: String(localized: "playlist.delete.menuTitle"),
                image: UIImage(systemName: "trash"),
                attributes: attributes.union(.destructive),
            ) { [weak self] _ in self?.confirmDeletion(onDeleted: actions.onDeleted) },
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
        entriesByID = entries
        snapshot.appendItems(rows.isEmpty ? [.message] : rows, toSection: .entries)
        if rows.isEmpty, dataSource.snapshot().itemIdentifiers.contains(.message) {
            changed.append(.message)
        }
        snapshot.reconfigureItems(changed)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    // MARK: Layout

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, _ in
            guard let self else { return nil }
            if dataSource.sectionIdentifier(for: index) == .header {
                return Self.fullWidthSection(height: .estimated(600))
            }
            guard !entriesByID.isEmpty else {
                let section = Self.fullWidthSection(height: .estimated(400))
                section.contentInsets.top = 32
                return section
            }
            let section = Self.fullWidthSection(height: .absolute(PlaylistEntryCell.artworkSize.height))
            section.interGroupSpacing = 56
            section.contentInsets = NSDirectionalEdgeInsets(top: 16, leading: 0, bottom: 80, trailing: 0)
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
            cell.configure(entry: entry, context: context(for: entry.media))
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

    private var focusRows: [FocusRow] {
        guard !entriesByID.isEmpty, let entries = dataSource.index(for: .entries) else { return header.focusRows }
        return header.focusRows + [.section(entries, of: collectionView)]
    }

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

    func scrollViewDidScroll(_: UIScrollView) {
        actions?.onHeaderScroll(
            CardScroll.headerScrollProgress(in: collectionView), UIView.inheritedAnimationDuration,
        )
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity _: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>,
    ) {
        if isFocusInHeader {
            targetContentOffset.pointee.y = -scrollView.adjustedContentInset.top
            return
        }
        let focused = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UICollectionViewCell
        targetContentOffset.pointee.y = CardScroll.headerSnappedOffset(
            targetContentOffset.pointee.y,
            in: collectionView,
            focusedFrame: focused?.frame,
            headerBottomPadding: MediaSetHeaderController.bottomPadding,
        )
    }
}

private struct PlaylistEntryText {
    var eyebrow: String?
    var title: String
    var detail: String?

    init(media: MediaDisplayItem, spoilerProtection: SpoilerProtectionLevel) {
        title = media.displayTitle(spoilerProtection: spoilerProtection)
        let item = media.playableItem
        let duration = item?.duration.flatMap { $0 >= 60 ? $0.mediaDurationText() : nil }
        if item?.type == .episode {
            eyebrow = item?.grandparentTitle
            detail = [item?.tertiaryLabel, duration].compactMap(\.self).joined(separator: " · ")
        } else {
            detail = [item?.year.map(String.init), duration].compactMap(\.self).joined(separator: " · ")
        }
        if detail?.isEmpty == true {
            detail = nil
        }
    }
}

private enum PlaylistArtwork {
    static let placeholderColor = UIColor(white: 0.12, alpha: 1)

    static func images(
        for media: MediaDisplayItem,
        size: CGSize,
        context: MediaCardCell.Context,
    ) async -> CardArtworkRenderer.Images? {
        guard let artwork = await MediaCardCell.image(for: media, context: context) else { return nil }
        let showsBadges = context.settings?.interface.showsWatchStatusBadges ?? true
        let status = CardArtworkStatus(
            progress: media.viewProgressPercentage.map { min(max($0 / 100, 0), 1) },
            remaining: CardArtworkStatus.remainingText(
                duration: media.playableItem?.duration,
                viewOffset: media.playableItem?.viewOffset,
            ),
            watched: showsBadges && media.isFullyWatched,
        )
        guard !status.isEmpty else { return CardArtworkRenderer.Images(resting: artwork, focused: artwork) }
        return await Task.detached(priority: .userInitiated) {
            CardArtworkRenderer.images(artwork, size: size, scale: context.scale, status: status)
        }.value
    }

    static func key(for media: MediaDisplayItem) -> String {
        "\(media.id)-\(media.viewProgressPercentage ?? -1)-\(media.isFullyWatched)"
    }

    static func placeholder(size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in
            placeholderColor.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}

private final class PlaylistEntryCell: UICollectionViewCell {
    static let artworkSize = MediaCardCell.Style.artSize(width: CardRailsController.episodeWidth, shape: .episode)
    private static let placeholder = PlaylistArtwork.placeholder(size: artworkSize)

    private static let eyebrowFont = UIFont.systemFont(ofSize: 24, weight: .medium)
    private static let titleFont = UIFont.systemFont(ofSize: 38, weight: .semibold)
    private static let detailFont = UIFont.systemFont(ofSize: 24, weight: .regular)

    private let imageView = UIImageView()
    private let eyebrowLabel = UILabel()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let textStack = UIStackView()
    private var images: CardArtworkRenderer.Images?
    private var loadTask: Task<Void, Never>?
    private var loadedKey: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        imageView.adjustsImageWhenAncestorFocused = true
        imageView.contentMode = .scaleAspectFill
        imageView.translatesAutoresizingMaskIntoConstraints = false

        eyebrowLabel.font = Self.eyebrowFont
        eyebrowLabel.textColor = UIColor(white: 1, alpha: 0.6)
        titleLabel.font = Self.titleFont
        titleLabel.numberOfLines = 2
        detailLabel.font = Self.detailFont
        detailLabel.textColor = UIColor(white: 1, alpha: 0.5)
        for label in [eyebrowLabel, titleLabel, detailLabel] {
            textStack.addArrangedSubview(label)
        }
        textStack.axis = .vertical
        textStack.alignment = .leading
        textStack.spacing = 8
        textStack.setCustomSpacing(14, after: titleLabel)
        textStack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(imageView)
        contentView.addSubview(textStack)
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: Self.artworkSize.width),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            textStack.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 40),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor),
            textStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
        ])
        setFocused(false)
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
        images = nil
    }

    func configure(entry: PlaylistEntry, context: MediaCardCell.Context) {
        let media = entry.media
        let text = PlaylistEntryText(
            media: media,
            spoilerProtection: context.settings?.interface.spoilerProtection ?? .off,
        )
        eyebrowLabel.text = text.eyebrow
        eyebrowLabel.isHidden = text.eyebrow == nil
        titleLabel.text = text.title
        detailLabel.text = text.detail
        detailLabel.isHidden = text.detail == nil
        accessibilityLabel = [text.eyebrow, text.title, text.detail].compactMap(\.self).joined(separator: ", ")

        let key = PlaylistArtwork.key(for: media)
        guard key != loadedKey else { return }
        loadedKey = key
        loadTask?.cancel()
        images = nil
        imageView.image = Self.placeholder
        loadTask = Task { [weak self] in
            let images = await PlaylistArtwork.images(for: media, size: Self.artworkSize, context: context)
            guard !Task.isCancelled, let self, loadedKey == key, let images else { return }
            self.images = images
            imageView.image = isFocused ? images.focused : images.resting
        }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let isFocused = isFocused
        layer.zPosition = isFocused ? 1 : 0
        if let images {
            imageView.image = isFocused ? images.focused : images.resting
        }
        coordinator.addCoordinatedAnimations { [self] in
            setFocused(isFocused)
        }
    }

    private func setFocused(_ isFocused: Bool) {
        let lift = (imageView.focusedFrameGuide.layoutFrame.width - imageView.bounds.width) / 2
        let shift = isFocused ? max(lift, imageView.bounds.width * 0.05) : 0
        let direction: CGFloat = effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        textStack.transform = CGAffineTransform(translationX: shift * direction, y: 0)
        titleLabel.textColor = UIColor(white: 1, alpha: isFocused ? 1 : 0.85)
    }
}
