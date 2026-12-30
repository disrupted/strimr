import SwiftUI
import UIKit

final class LibrariesController: UIViewController, UICollectionViewDelegate {
    private nonisolated enum Section: Hashable {
        case visible
        case hiddenHeader
        case hidden
    }

    private nonisolated enum Item: Hashable {
        case library(String)
        case hiddenHeader
    }

    fileprivate struct TileContent: Equatable {
        var title: String
        var symbol: String
        var caption: String?
        var artworkKeys: [String]
        var isHidden: Bool
    }

    private static let spacing = LayoutMetrics.libraryTileSpacing
    private static let columns = 3

    var manageController: LibraryManageController?
    var onSelect: ((Library) -> Void)?

    private let viewModel: LibraryViewModel
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private lazy var dataSource = makeDataSource()
    private var libraries: [String: Library] = [:]
    private var contents: [String: TileContent] = [:]
    private var isHiddenExpanded = false
    private var previewRequests: Set<String> = []
    private var focusTarget: UIView?

    init(viewModel: LibraryViewModel) {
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
        return [focusTarget ?? collectionView]
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        focusCoordinator.allows(context) && super.shouldUpdateFocus(in: context)
    }

    override func loadView() {
        view = focusCoordinator.makePageView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .clear
        collectionView.clipsToBounds = false
        collectionView.remembersLastFocusedIndexPath = true
        collectionView.delegate = self
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
        Task { [viewModel] in await viewModel.load() }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        var controller: UIViewController? = self
        while let current = controller, !(current is UITabBarController) {
            current.setContentScrollView(collectionView)
            controller = current.parent
        }
    }

    override func updateProperties() {
        super.updateProperties()
        let visible = viewModel.visibleLibraries
        let hidden = viewModel.hiddenLibraries
        var newLibraries: [String: Library] = [:]
        var newContents: [String: TileContent] = [:]
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        func append(_ libraries: [Library], to section: Section) {
            snapshot.appendSections([section])
            for library in libraries {
                let id = library.identity.stableKey
                guard newLibraries.updateValue(library, forKey: id) == nil else { continue }
                newContents[id] = TileContent(
                    title: library.title,
                    symbol: library.iconName,
                    caption: viewModel.caption(for: library),
                    artworkKeys: viewModel.artworks(for: library).map(Self.key),
                    isHidden: section == .hidden,
                )
                snapshot.appendItems([.library(id)], toSection: section)
            }
        }
        append(visible, to: .visible)
        if !hidden.isEmpty {
            snapshot.appendSections([.hiddenHeader])
            snapshot.appendItems([.hiddenHeader])
            if isHiddenExpanded {
                append(hidden, to: .hidden)
            }
        }
        var changed = newContents.keys.filter { contents[$0] != nil && contents[$0] != newContents[$0] }
            .map(Item.library)
        if !hidden.isEmpty {
            changed.append(.hiddenHeader)
            collectionView.collectionViewLayout.invalidateLayout()
        }
        libraries = newLibraries
        contents = newContents
        snapshot.reconfigureItems(changed.filter { snapshot.indexOfItem($0) != nil })
        dataSource.apply(snapshot, animatingDifferences: false)
        contentUnavailableConfiguration = message(isEmpty: viewModel.libraries.isEmpty)
    }

    private static func key(_ artwork: ArtworkResource) -> String {
        switch artwork {
        case let .url(url): url.absoluteString
        case let .data(data): "data-\(data.count)-\(data.hashValue)"
        }
    }

    private func message(isEmpty: Bool) -> UIContentUnavailableConfiguration? {
        guard isEmpty else { return nil }
        if viewModel.isLoading {
            var configuration = UIContentUnavailableConfiguration.loading()
            configuration.text = String(localized: "library.loading")
            return configuration
        }
        var configuration = UIContentUnavailableConfiguration.empty()
        if let error = viewModel.errorMessage {
            configuration.image = UIImage(systemName: "exclamationmark.triangle.fill")
            configuration.text = error
            configuration.secondaryText = String(localized: "library.error.description")
        } else {
            configuration.image = UIImage(systemName: "rectangle.stack.fill")
            configuration.text = String(localized: "library.empty.title")
            configuration.secondaryText = String(localized: "library.empty.description.tv")
        }
        return configuration
    }

    // MARK: Layout

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, environment in
            guard let self else { return nil }
            return dataSource.sectionIdentifier(for: index) == .hiddenHeader
                ? headerSection()
                : gridSection(width: environment.container.effectiveContentSize.width)
        }
    }

    private func gridSection(width: CGFloat) -> NSCollectionLayoutSection {
        let columns = CGFloat(Self.columns)
        let tileWidth = ((width - Self.spacing * (columns - 1)) / columns).rounded(.down)
        let height = (tileWidth * 9 / 16).rounded()
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .absolute(tileWidth),
            heightDimension: .absolute(height),
        ))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1),
                heightDimension: .absolute(height),
            ),
            repeatingSubitem: item,
            count: Self.columns,
        )
        group.interItemSpacing = .fixed(Self.spacing)
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = Self.spacing
        section.contentInsets = NSDirectionalEdgeInsets(
            top: LayoutMetrics.railVerticalInset, leading: 0, bottom: LayoutMetrics.railVerticalInset, trailing: 0,
        )
        return section
    }

    private func headerSection() -> NSCollectionLayoutSection {
        let padding = HiddenLibrariesHeaderCell.padding
        let attributes: [NSAttributedString.Key: Any] = [.font: HiddenLibrariesHeaderCell.font]
        let title = (String(localized: "library.hidden.title") as NSString).size(withAttributes: attributes)
        let count = (hiddenCount as NSString).size(withAttributes: attributes)
        let width = title.width + HiddenLibrariesHeaderCell.spacing + count.width + padding.leading + padding.trailing
        let size = NSCollectionLayoutSize(
            widthDimension: .absolute(width.rounded(.up) + 4),
            heightDimension: .absolute((title.height + padding.top + padding.bottom).rounded(.up)),
        )
        let section = NSCollectionLayoutSection(group: .horizontal(
            layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)],
        ))
        section.contentInsets = NSDirectionalEdgeInsets(top: 32, leading: -padding.leading, bottom: 0, trailing: 0)
        return section
    }

    private var hiddenCount: String {
        viewModel.hiddenLibraries.count.formatted()
    }

    // MARK: Cells

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let tile = UICollectionView.CellRegistration<LibraryTileCell, String> { [weak self] cell, _, id in
            guard let self, let library = libraries[id], let content = contents[id] else { return }
            cell.configure(
                content: content,
                artworks: viewModel.artworks(for: library),
                scale: traitCollection.displayScale,
                reduceMotion: UIAccessibility.isReduceMotionEnabled,
            )
        }
        let header = UICollectionView.CellRegistration<HiddenLibrariesHeaderCell, Item> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.configure(title: String(localized: "library.hidden.title"), count: hiddenCount)
        }
        return UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            switch item {
            case let .library(id):
                collectionView.dequeueConfiguredReusableCell(using: tile, for: indexPath, item: id)
            case .hiddenHeader:
                collectionView.dequeueConfiguredReusableCell(using: header, for: indexPath, item: item)
            }
        }
    }

    private func toggleHidden() {
        isHiddenExpanded.toggle()
        setNeedsUpdateProperties()
    }

    private func library(at indexPath: IndexPath) -> Library? {
        guard case let .library(id) = dataSource.itemIdentifier(for: indexPath) else { return nil }
        return libraries[id]
    }

    // MARK: Focus

    /// Each line of tiles, and the narrow button that shows the hidden ones.
    private var focusRows: [FocusRow] {
        let snapshot = dataSource.snapshot()
        return snapshot.sectionIdentifiers.enumerated().flatMap { section, identifier in
            let count = snapshot.numberOfItems(inSection: identifier)
            return stride(from: 0, to: count, by: Self.columns).map { start in
                focusRow(section: section, items: start ..< min(start + Self.columns, count))
            }
        }
    }

    private func focusRow(section: Int, items: Range<Int>) -> FocusRow {
        FocusRow(
            contains: { [weak self] view in
                guard let indexPath = (view as? UICollectionViewCell)
                    .flatMap({ self?.collectionView.indexPath(for: $0) })
                else { return false }
                return indexPath.section == section && items.contains(indexPath.item)
            },
            target: { [weak self] in
                let last = IndexPath(item: items.upperBound - 1, section: section)
                return self?.collectionView.cellForItem(at: last).map(FocusRow.Target.view) ?? .system
            },
        )
    }

    // MARK: Delegate

    func collectionView(_: UICollectionView, willDisplay _: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let library = library(at: indexPath),
              previewRequests.insert(library.identity.stableKey).inserted
        else { return }
        Task { [viewModel] in await viewModel.ensurePreview(for: library) }
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if dataSource.itemIdentifier(for: indexPath) == .hiddenHeader {
            collectionView.deselectItem(at: indexPath, animated: false)
            toggleHidden()
        } else if let library = library(at: indexPath) {
            onSelect?(library)
        }
    }

    func collectionView(
        _: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point _: CGPoint,
    ) -> UIContextMenuConfiguration? {
        guard indexPaths.count == 1, let library = library(at: indexPaths[0]) else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            self?.menu(for: library)
        })
    }

    private func menu(for library: Library) -> UIMenu {
        let viewModel = viewModel
        let pin = viewModel.isPinned(library)
            ? UIAction(title: String(localized: "library.menu.unpin"), image: UIImage(systemName: "pin.slash")) { _ in
                viewModel.setPinned(library, pinned: false)
            }
            : UIAction(title: String(localized: "library.menu.pin"), image: UIImage(systemName: "pin")) { _ in
                viewModel.setPinned(library, pinned: true)
            }
        let hide = viewModel.isHidden(library)
            ? UIAction(title: String(localized: "library.menu.show"), image: UIImage(systemName: "eye")) {
                [weak self] _ in self?.setHidden(library, hidden: false)
            }
            : UIAction(title: String(localized: "library.menu.hide"), image: UIImage(systemName: "eye.slash")) {
                [weak self] _ in self?.setHidden(library, hidden: true)
            }
        var children: [UIMenuElement] = [pin, hide]
        if let manage = manageMenu(for: library) {
            children.append(UIMenu(options: .displayInline, children: [manage]))
        }
        return UIMenu(children: children)
    }

    /// The tile leaves its section, so the focus moves to a neighbor first instead of falling back to the tab bar.
    private func setHidden(_ library: Library, hidden: Bool) {
        whenFocusReturns { [weak self] in
            guard let self else { return }
            if let neighbor = neighbor(of: .library(library.identity.stableKey), hiding: hidden),
               let indexPath = dataSource.indexPath(for: neighbor),
               let cell = collectionView.cellForItem(at: indexPath)
            {
                focusTarget = cell
                setNeedsFocusUpdate()
                updateFocusIfNeeded()
                focusTarget = nil
            }
            viewModel.setHidden(library, hidden: hidden)
        }
    }

    private func neighbor(of item: Item, hiding: Bool) -> Item? {
        let snapshot = dataSource.snapshot()
        guard let section = snapshot.sectionIdentifier(containingItem: item) else { return nil }
        let items = snapshot.itemIdentifiers(inSection: section)
        guard let index = items.firstIndex(of: item) else { return nil }
        if index + 1 < items.count {
            return items[index + 1]
        }
        if index > 0 {
            return items[index - 1]
        }
        if hiding {
            return .hiddenHeader
        }
        return snapshot.itemIdentifiers(inSection: .visible).last
    }

    /// A menu action runs while the menu still has the focus; it returns to the tile once the menu closed.
    private func whenFocusReturns(_ action: @escaping () -> Void) {
        let isInGrid = { [weak self] in
            guard let self, let focused = view.window?.windowScene?.focusSystem?.focusedItem as? UIView else {
                return true
            }
            return focused.isDescendant(of: collectionView)
        }
        guard !isInGrid() else { return action() }
        Task {
            for await _ in NotificationCenter.default.notifications(named: UIFocusSystem.didUpdateNotification)
                where isInGrid()
            {
                return action()
            }
        }
    }

    private func manageMenu(for library: Library) -> UIMenu? {
        guard let controller = manageController,
              let actions = viewModel.manageActions(for: library)?.actions(for: library), !actions.isEmpty
        else { return nil }
        return UIMenu(
            title: MediaQuickAction.manage.title,
            image: UIImage(systemName: MediaQuickAction.manage.systemImage),
            children: actions.map { action in
                UIAction(
                    title: action.title,
                    image: UIImage(systemName: action.systemImage),
                    attributes: controller.isPerforming ? .disabled : [],
                ) { _ in controller.request(action, on: library) }
            },
        )
    }
}

private final class LibraryTileCell: UICollectionViewCell {
    private static let rotationInterval: Duration = .seconds(8)
    private static let labelInset: CGFloat = 28

    private let imageView = UIImageView()
    private let symbolView = UIImageView()
    private let titleLabel = UILabel()
    private let captionLabel = UILabel()
    private var content: LibrariesController.TileContent?
    private var artworks: [ArtworkResource] = []
    private var artworkIndex = 0
    private var scale: CGFloat = 2
    private var loadTask: Task<Void, Never>?
    private var rotationTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        imageView.adjustsImageWhenAncestorFocused = true
        imageView.contentMode = .scaleAspectFill
        imageView.frame = contentView.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(imageView)

        let overlay = imageView.overlayContentView
        symbolView.tintColor = UIColor(Color.textSecondary)
        symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)
        symbolView.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.font = .systemFont(ofSize: 38, weight: .bold)
        titleLabel.textColor = UIColor(Color.textPrimary)
        captionLabel.font = .systemFont(ofSize: 24)
        captionLabel.textColor = UIColor(Color.textSecondary)

        let titleRow = UIStackView(arrangedSubviews: [symbolView, titleLabel])
        titleRow.spacing = 14
        titleRow.alignment = .firstBaseline
        let labels = UIStackView(arrangedSubviews: [titleRow, captionLabel])
        labels.axis = .vertical
        labels.spacing = 4
        labels.alignment = .leading
        labels.layer.shadowColor = UIColor.black.cgColor
        labels.layer.shadowOpacity = 0.4
        labels.layer.shadowRadius = 8
        labels.layer.shadowOffset = .zero
        labels.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(labels)
        NSLayoutConstraint.activate([
            labels.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: Self.labelInset),
            labels.trailingAnchor.constraint(lessThanOrEqualTo: overlay.trailingAnchor, constant: -Self.labelInset),
            labels.bottomAnchor.constraint(equalTo: overlay.bottomAnchor, constant: -Self.labelInset),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        rotationTask?.cancel()
        content = nil
        artworks = []
    }

    func configure(
        content: LibrariesController.TileContent,
        artworks: [ArtworkResource],
        scale: CGFloat,
        reduceMotion: Bool,
    ) {
        let artworkChanged = content.artworkKeys != self.content?.artworkKeys
        self.content = content
        self.scale = scale
        symbolView.image = UIImage(systemName: content.symbol)
        titleLabel.text = content.title
        captionLabel.text = content.caption ?? " "
        captionLabel.alpha = content.caption == nil ? 0 : 1
        contentView.alpha = content.isHidden ? 0.6 : 1
        accessibilityLabel = [content.title, content.caption].compactMap(\.self).joined(separator: ", ")
        guard artworkChanged else { return }
        self.artworks = artworks
        artworkIndex = 0
        loadTask?.cancel()
        rotationTask?.cancel()
        imageView.image = placeholder(symbol: content.symbol)
        guard let first = artworks.first else { return }
        loadTask = Task { [weak self] in
            guard let image = await self?.image(for: first), !Task.isCancelled else { return }
            self?.show(image, animated: true)
        }
        if artworks.count > 1, !reduceMotion {
            rotationTask = Task { [weak self] in await self?.rotate() }
        }
    }

    private var pixelSize: ArtworkPixelSize? {
        ArtworkPixelSize(liftedSize: bounds.size, scale: scale)
    }

    private func image(for artwork: ArtworkResource) async -> UIImage? {
        guard let pixelSize,
              let image = await ArtworkResourceView.uiImage(for: artwork, pixelSize: pixelSize)
        else { return nil }
        return await Self.shaded(image, size: CGSize(width: pixelSize.width, height: pixelSize.height))
    }

    /// As a layer above the picture, the shade let a bright line through at the lower edge while the tile moved.
    @concurrent
    private nonisolated static func shaded(_ image: UIImage, size: CGSize) async -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let fill = max(size.width / image.size.width, size.height / image.size.height)
            let drawn = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            image.draw(in: CGRect(
                x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2,
                width: drawn.width, height: drawn.height,
            ))
            drawShade(size: size, context: context.cgContext)
        }
    }

    private nonisolated static func drawShade(size: CGSize, context: CGContext) {
        let colors = [0.8, 0.35, 0].map { UIColor.black.withAlphaComponent($0).cgColor }
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 0.45, 0.75],
        ) else { return }
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: size.height), end: .zero, options: [],
        )
    }

    private func show(_ image: UIImage, animated: Bool) {
        UIView.transition(
            with: imageView,
            duration: animated ? 0.8 : 0,
            options: [.transitionCrossDissolve, .allowUserInteraction],
        ) { [imageView] in
            imageView.image = image
        }
    }

    private func rotate() async {
        // Tiles start at different times so they never all change together.
        try? await Task.sleep(for: .milliseconds(Int.random(in: 0 ... 4000)))
        while !Task.isCancelled {
            let next = (artworkIndex + 1) % artworks.count
            let image = await image(for: artworks[next])
            try? await Task.sleep(for: Self.rotationInterval)
            guard !Task.isCancelled, !isFocused else { continue }
            artworkIndex = next
            if let image {
                show(image, animated: true)
            }
        }
    }

    private func placeholder(symbol: String) -> UIImage {
        let size = bounds.size == .zero ? CGSize(width: 540, height: 304) : bounds.size
        let icon = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 44, weight: .medium),
        )?.withTintColor(UIColor(Color.textTertiary), renderingMode: .alwaysOriginal)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor(Color.surfaceSubtle).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            if let icon {
                icon.draw(at: CGPoint(x: (size.width - icon.size.width) / 2, y: (size.height - icon.size.height) / 2))
            }
            Self.drawShade(size: size, context: context.cgContext)
        }
    }
}

private final class HiddenLibrariesHeaderCell: UICollectionViewCell {
    static let padding = NSDirectionalEdgeInsets(top: 12, leading: 24, bottom: 12, trailing: 24)
    static let font = UIFont.systemFont(ofSize: 36, weight: .semibold)
    static let spacing: CGFloat = 16

    private let titleLabel = UILabel()
    private let countLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        titleLabel.font = Self.font
        countLabel.font = Self.font
        let stack = UIStackView(arrangedSubviews: [titleLabel, countLabel])
        stack.spacing = Self.spacing
        stack.alignment = .firstBaseline
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        let padding = Self.padding
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: padding.leading),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, count: String) {
        titleLabel.text = title
        countLabel.text = count
        accessibilityLabel = "\(title), \(count)"
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        var background = UIBackgroundConfiguration.listCell().updated(for: state)
        background.cornerRadius = bounds.height / 2
        backgroundConfiguration = background
        titleLabel.textColor = state.isFocused ? .black : .white
        countLabel.textColor = .systemGray
    }
}
