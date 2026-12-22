import SwiftUI
import UIKit

final class SeerrRequestsController: UIViewController, UICollectionViewDelegate {
    private nonisolated enum Section: Hashable {
        case filters
        case requests
        case message
        case loadingMore
    }

    private nonisolated enum Item: Hashable {
        case filters
        case card(Int)
        case actions(Int)
        case message
        case loadingMore
    }

    fileprivate struct CardContent: Equatable {
        var eyebrow: String
        var title: String
        var status: StatusBadge
        var is4k: Bool
        var facts: String?
        var activity: String
        var posterURL: URL?
        var backdropURL: URL?
        var isOpenable: Bool
    }

    fileprivate struct ActionsContent: Equatable {
        var canModerate: Bool
        var canRetry: Bool
        var canEdit: Bool
        var canDelete: Bool
        var isBusy: Bool

        var isEmpty: Bool {
            !canModerate && !canRetry && !canEdit && !canDelete
        }
    }

    private static let cardHeight: CGFloat = 258
    private static let actionsWidth: CGFloat = 320
    private static let spacing: CGFloat = 32

    var onSelectMedia: ((SeerrMedia) -> Void)?

    private let viewModel: SeerrRequestsViewModel
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private lazy var dataSource = makeDataSource()
    private var cards: [Int: CardContent] = [:]
    private var actions: [Int: ActionsContent] = [:]
    private var message: UIContentUnavailableConfiguration?
    private var loadedQuery: SeerrRequestQuery?
    private var loading: Task<Void, Never>?

    init(viewModel: SeerrRequestsViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        loading?.cancel()
    }

    private lazy var focusCoordinator = FocusCoordinator(self) { [weak self] in self?.focusRows ?? [] }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let target = focusCoordinator.target {
            return [target]
        }
        return [collectionView]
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
        let title = PageTitleHeader.registration(title: String(localized: "seerr.requests.title"))
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: title, for: indexPath)
        }
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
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
        let query = viewModel.query
        if query != loadedQuery {
            loadedQuery = query
            loading?.cancel()
            loading = Task { [viewModel] in await viewModel.reload() }
        }

        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.filters])
        snapshot.appendItems([.filters])
        var newCards: [Int: CardContent] = [:]
        var newActions: [Int: ActionsContent] = [:]
        let requests = viewModel.requests
        if requests.isEmpty {
            message = emptyMessage()
            if message != nil {
                snapshot.appendSections([.message])
                snapshot.appendItems([.message])
            }
        } else {
            message = nil
            snapshot.appendSections([.requests])
            for request in requests where newCards[request.id] == nil {
                newCards[request.id] = cardContent(for: request)
                newActions[request.id] = ActionsContent(
                    canModerate: viewModel.canModerate(request),
                    canRetry: viewModel.canRetry(request),
                    canEdit: viewModel.canEdit(request),
                    canDelete: viewModel.canDelete(request),
                    isBusy: viewModel.isBusy(request),
                )
                snapshot.appendItems([.card(request.id), .actions(request.id)])
            }
        }
        if viewModel.isLoadingMore {
            snapshot.appendSections([.loadingMore])
            snapshot.appendItems([.loadingMore])
        }
        var changed: [Item] = newCards.keys.filter { cards[$0] != nil && cards[$0] != newCards[$0] }.map(Item.card)
        changed += newActions.keys.filter { actions[$0] != nil && actions[$0] != newActions[$0] }.map(Item.actions)
        if snapshot.indexOfItem(.message) != nil {
            changed.append(.message)
        }
        cards = newCards
        actions = newActions
        snapshot.reconfigureItems(changed.filter { dataSource.snapshot().indexOfItem($0) != nil })
        snapshot.reconfigureItems([.filters])
        dataSource.apply(snapshot, animatingDifferences: false)
        presentErrorIfNeeded()
    }

    private func cardContent(for request: SeerrRequest) -> CardContent {
        let media = viewModel.mediaDetail(for: request)
        let type = viewModel.isTV(request)
            ? String(localized: "seerr.media.badge.tv") : String(localized: "seerr.media.badge.movie")
        var facts: [String] = []
        if let seasons = viewModel.seasonSummary(for: request) {
            facts.append(seasons)
        }
        if let profile = request.profileName, !profile.isEmpty {
            facts.append(String(localized: "seerr.manageRequests.profile \(profile)"))
        }
        var activity = [viewModel.displayName(for: request.requestedBy), activityText(
            String(localized: "seerr.requests.requestedBy"), date: request.createdAt,
        )].joined(separator: " · ")
        if viewModel.showsModified(request) {
            activity += "\n" + [
                activityText(String(localized: "seerr.requests.modifiedBy"), date: request.updatedAt),
                viewModel.displayName(for: request.modifiedBy),
            ].joined(separator: " · ")
        }
        return CardContent(
            eyebrow: [viewModel.mediaYear(for: request), type].compactMap(\.self).joined(separator: " · "),
            title: viewModel.mediaTitle(for: request),
            status: StatusBadge(seerr: viewModel.displayStatus(for: request)),
            is4k: request.is4k == true,
            facts: facts.isEmpty ? nil : facts.joined(separator: " · "),
            activity: activity,
            posterURL: TMDBImageService.posterURL(path: media?.posterPath, width: 280),
            backdropURL: TMDBImageService.backdropURL(path: media?.backdropPath, width: 1280),
            isOpenable: viewModel.openableMedia(for: request) != nil,
        )
    }

    private func activityText(_ title: String, date: String?) -> String {
        [title, viewModel.relativeDateText(from: date)].compactMap(\.self).joined(separator: " ")
    }

    private func emptyMessage() -> UIContentUnavailableConfiguration? {
        if viewModel.isLoading {
            var configuration = UIContentUnavailableConfiguration.loading()
            configuration.text = String(localized: "integrations.seerr.discover.loading")
            return configuration
        }
        guard viewModel.hasLoaded else { return nil }
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "tray")
        configuration.text = String(localized: "seerr.requests.empty")
        configuration.secondaryText = String(localized: "seerr.requests.empty.description")
        return configuration
    }

    private func presentErrorIfNeeded() {
        guard viewModel.isShowingError, presentedViewController == nil else { return }
        viewModel.isShowingError = false
        let alert = UIAlertController(
            title: String(localized: "integrations.seerr.error.title"),
            message: viewModel.errorMessage,
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .default))
        present(alert, animated: true)
    }

    // MARK: Layout

    private func makeLayout() -> UICollectionViewLayout {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            guard let self, let section = dataSource.sectionIdentifier(for: index) else { return nil }
            return layoutSection(section, width: environment.container.effectiveContentSize.width)
        }
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.interSectionSpacing = Self.spacing
        layout.configuration = configuration
        return layout
    }

    private func layoutSection(_ section: Section, width: CGFloat) -> NSCollectionLayoutSection {
        switch section {
        case .requests:
            let cardWidth = max(0, width - Self.actionsWidth - Self.spacing)
            let height = NSCollectionLayoutDimension.absolute(Self.cardHeight)
            let card = NSCollectionLayoutItem(layoutSize: .init(
                widthDimension: .absolute(cardWidth),
                heightDimension: height,
            ))
            let actions = NSCollectionLayoutItem(
                layoutSize: .init(widthDimension: .absolute(Self.actionsWidth), heightDimension: height),
            )
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: height),
                subitems: [card, actions],
            )
            group.interItemSpacing = .fixed(Self.spacing)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = Self.spacing
            return section
        case .filters, .message, .loadingMore:
            let height: NSCollectionLayoutDimension = switch section {
            case .message: .absolute(480)
            case .loadingMore: .absolute(80)
            default: .estimated(80)
            }
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: height)
            let layoutSection = NSCollectionLayoutSection(group: .vertical(
                layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)],
            ))
            if section == .filters {
                layoutSection.boundarySupplementaryItems = [PageTitleHeader.layoutItem()]
            }
            return layoutSection
        }
    }

    // MARK: Cells

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let filters = UICollectionView.CellRegistration<SeerrRequestFiltersCell, Item> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.configure(query: viewModel.query) { [weak self] query in
                self?.viewModel.query = query
            }
        }
        let card = UICollectionView.CellRegistration<SeerrRequestCardCell, Int> { [weak self] cell, _, id in
            guard let self, let content = cards[id] else { return }
            cell.configure(content, scale: traitCollection.displayScale)
        }
        let actionsCell = UICollectionView.CellRegistration<SeerrRequestActionsCell, Int> { [weak self] cell, _, id in
            guard let self, let content = actions[id] else { return }
            cell.configure(content) { [weak self] action in
                self?.perform(action, onRequest: id)
            }
        }
        let message = UICollectionView.CellRegistration<UICollectionViewCell, Item> { [weak self] cell, _, _ in
            cell.contentConfiguration = self?.message
        }
        let loadingMore = UICollectionView.CellRegistration<UICollectionViewCell, Item> { cell, _, _ in
            cell.contentConfiguration = UIContentUnavailableConfiguration.loading()
        }
        return UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            switch item {
            case .filters:
                collectionView.dequeueConfiguredReusableCell(using: filters, for: indexPath, item: item)
            case let .card(id):
                collectionView.dequeueConfiguredReusableCell(using: card, for: indexPath, item: id)
            case let .actions(id):
                collectionView.dequeueConfiguredReusableCell(using: actionsCell, for: indexPath, item: id)
            case .message:
                collectionView.dequeueConfiguredReusableCell(using: message, for: indexPath, item: item)
            case .loadingMore:
                collectionView.dequeueConfiguredReusableCell(using: loadingMore, for: indexPath, item: item)
            }
        }
    }

    // MARK: Actions

    fileprivate enum Action {
        case approve
        case decline
        case retry
        case edit
        case delete
    }

    private func request(_ id: Int) -> SeerrRequest? {
        viewModel.requests.first { $0.id == id }
    }

    private func perform(_ action: Action, onRequest id: Int) {
        guard let request = request(id) else { return }
        let viewModel = viewModel
        switch action {
        case .approve:
            Task { await viewModel.approve(request) }
        case .decline:
            Task { await viewModel.decline(request) }
        case .retry:
            Task { await viewModel.retry(request) }
        case .edit:
            Task { [weak self] in
                guard let edit = await viewModel.makeEditViewModel(for: request) else { return }
                let panel = SeerrMediaRequestPanel.make(viewModel: edit) {
                    Task { await viewModel.reload() }
                }
                (UIApplication.shared.frontController ?? self)?.present(panel, animated: true)
            }
        case .delete:
            let alert = UIAlertController(
                title: String(localized: "seerr.requests.delete.title"),
                message: String(localized: "seerr.requests.delete.message"),
                preferredStyle: .alert,
            )
            alert.addAction(UIAlertAction(
                title: String(localized: "seerr.requests.delete.confirm"), style: .destructive,
            ) { _ in
                Task { await viewModel.delete(request) }
            })
            alert.addAction(UIAlertAction(title: String(localized: "common.actions.cancel"), style: .cancel))
            present(alert, animated: true)
        }
    }

    fileprivate static func menuElements(
        for content: ActionsContent,
        includesPrimary: Bool,
        perform: @escaping (Action) -> Void,
    ) -> [UIMenuElement] {
        var elements: [UIMenuElement] = []
        let attributes: UIMenuElement.Attributes = content.isBusy ? .disabled : []
        if includesPrimary, content.canModerate {
            elements.append(UIAction(
                title: String(localized: "seerr.requests.action.approve"),
                image: UIImage(systemName: "checkmark"),
                attributes: attributes,
            ) { _ in perform(.approve) })
            elements.append(UIAction(
                title: String(localized: "seerr.requests.action.decline"),
                image: UIImage(systemName: "xmark"),
                attributes: attributes,
            ) { _ in perform(.decline) })
        }
        if includesPrimary, content.canRetry {
            elements.append(UIAction(
                title: String(localized: "seerr.requests.action.retry"),
                image: UIImage(systemName: "arrow.clockwise"),
                attributes: attributes,
            ) { _ in perform(.retry) })
        }
        if content.canEdit {
            elements.append(UIAction(
                title: String(localized: "seerr.requests.action.edit"),
                image: UIImage(systemName: "square.and.pencil"),
                attributes: attributes,
            ) { _ in perform(.edit) })
        }
        if content.canDelete {
            elements.append(UIAction(
                title: String(localized: "seerr.requests.action.delete"),
                image: UIImage(systemName: "trash"),
                attributes: attributes.union(.destructive),
            ) { _ in perform(.delete) })
        }
        return elements
    }

    // MARK: Focus

    /// The filters, then each request with the buttons beside it.
    private var focusRows: [FocusRow] {
        let snapshot = dataSource.snapshot()
        let requests = snapshot.itemIdentifiers.compactMap { item -> FocusRow? in
            guard case let .card(id) = item else { return nil }
            return focusRow(for: [item, .actions(id)], isOpenable: cards[id]?.isOpenable ?? false)
        }
        return [focusRow(for: [.filters], isOpenable: false)] + requests
    }

    private func focusRow(for items: [Item], isOpenable: Bool) -> FocusRow {
        let cells = { [weak self] in
            items.compactMap { self?.dataSource.indexPath(for: $0) }
                .compactMap { self?.collectionView.cellForItem(at: $0) }
        }
        return FocusRow(
            contains: { view in cells().contains { view.isDescendant(of: $0) } },
            target: {
                let cells = cells()
                guard let card = cells.first else { return .system }
                if isOpenable {
                    return .view(card)
                }
                return FocusCoordinator.firstFocusable(in: cells.map(\.contentView)).map(FocusRow.Target.view) ?? .empty
            },
        )
    }

    // MARK: Delegate

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        guard case let .card(id) = dataSource.itemIdentifier(for: indexPath) else { return false }
        return cards[id]?.isOpenable ?? false
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard case let .card(id) = dataSource.itemIdentifier(for: indexPath), let request = request(id),
              let media = viewModel.openableMedia(for: request) else { return }
        onSelectMedia?(media)
    }

    func collectionView(_: UICollectionView, willDisplay _: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard case let .card(id) = dataSource.itemIdentifier(for: indexPath), let request = request(id) else { return }
        Task { [viewModel] in await viewModel.loadMoreIfNeeded(current: request) }
    }

    func collectionView(
        _: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point _: CGPoint,
    ) -> UIContextMenuConfiguration? {
        guard indexPaths.count == 1, case let .card(id) = dataSource.itemIdentifier(for: indexPaths[0]),
              let content = actions[id], !content.isEmpty else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(children: Self.menuElements(for: content, includesPrimary: true) { action in
                self?.perform(action, onRequest: id)
            })
        })
    }
}

private final class SeerrRequestFiltersCell: UICollectionViewCell {
    private let statusButton = HeroButtonStyle.picker(symbol: "line.3.horizontal.decrease", size: .small)
    private let optionsButton = HeroButtonStyle.picker(symbol: nil, size: .small)

    override init(frame: CGRect) {
        super.init(frame: frame)
        let row = UIStackView(arrangedSubviews: [statusButton, optionsButton, UIView()])
        row.spacing = 16
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
        ])
        optionsButton.configuration?.title = String(localized: "seerr.requests.options.title")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(query: SeerrRequestQuery, onChange: @escaping (SeerrRequestQuery) -> Void) {
        statusButton.configuration?.title = Self.title(query.status.titleKey)
        statusButton.menu = UIMenu(
            options: .singleSelection,
            children: SeerrRequestStatusFilter.allCases.map { filter in
                UIAction(title: Self.title(filter.titleKey), state: filter == query.status ? .on : .off) { _ in
                    var query = query
                    query.status = filter
                    onChange(query)
                }
            },
        )

        let isFiltered = query.mediaType != .all || query.sort != .added || query.isAscending
        optionsButton.configuration?.image = UIImage(
            systemName: isFiltered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle",
        )
        let types = UIMenu(
            title: String(localized: "seerr.requests.options.type"),
            options: .singleSelection,
            children: SeerrRequestMediaFilter.allCases.map { filter in
                UIAction(title: Self.title(filter.titleKey), state: filter == query.mediaType ? .on : .off) { _ in
                    var query = query
                    query.mediaType = filter
                    onChange(query)
                }
            },
        )
        let sorts = UIMenu(
            title: String(localized: "seerr.requests.options.sort"),
            options: .singleSelection,
            children: SeerrRequestSort.allCases.map { sort in
                UIAction(title: Self.title(sort.titleKey), state: sort == query.sort ? .on : .off) { _ in
                    var query = query
                    query.sort = sort
                    onChange(query)
                }
            },
        )
        let oldestFirst = UIAction(
            title: String(localized: "seerr.requests.options.oldestFirst"),
            state: query.isAscending ? .on : .off,
        ) { _ in
            var query = query
            query.isAscending.toggle()
            onChange(query)
        }
        optionsButton.menu = UIMenu(children: [types, sorts, UIMenu(options: .displayInline, children: [oldestFirst])])
    }

    private static func title(_ key: String) -> String {
        String(localized: String.LocalizationValue(key))
    }
}

private final class SeerrRequestCardCell: UICollectionViewCell {
    private static let posterSize = CGSize(width: 140, height: 210)
    private static let padding: CGFloat = 24
    private static let secondary = UIColor(white: 1, alpha: 0.65)

    private let backdrop = UIImageView()
    private let gradient = CAGradientLayer()
    private let poster = UIImageView()
    private let eyebrowLabel = UILabel()
    private let titleLabel = UILabel()
    private let statusBadge = StatusBadgeView()
    private let fourKBadge = StatusBadgeView()
    private let factsLabel = UILabel()
    private let activityLabel = UILabel()
    private var content: SeerrRequestsController.CardContent?
    private var loadTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        backdrop.adjustsImageWhenAncestorFocused = true
        backdrop.contentMode = .scaleAspectFill
        backdrop.backgroundColor = UIColor(Color.surfaceSubtle)
        backdrop.frame = contentView.bounds
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(backdrop)

        let overlay = backdrop.overlayContentView
        gradient.colors = [0.9, 0.7, 0.45].map { UIColor.black.withAlphaComponent($0).cgColor }
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        overlay.layer.addSublayer(gradient)

        poster.contentMode = .scaleAspectFill
        poster.clipsToBounds = true
        poster.layer.cornerRadius = MediaArtworkMetrics.compactCornerRadius
        poster.layer.cornerCurve = .continuous
        poster.backgroundColor = UIColor(Color.surfaceSubtle)

        eyebrowLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        eyebrowLabel.textColor = Self.secondary
        titleLabel.font = .systemFont(ofSize: 32, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 2
        factsLabel.font = .systemFont(ofSize: 22)
        factsLabel.textColor = Self.secondary
        activityLabel.font = .systemFont(ofSize: 22)
        activityLabel.textColor = Self.secondary
        activityLabel.numberOfLines = 2
        fourKBadge.show(StatusBadge(
            symbol: "4k.tv", color: .white, text: String(localized: "seerr.manageRequests.badge.4k"),
        ))

        let badges = UIStackView(arrangedSubviews: [statusBadge, fourKBadge])
        badges.spacing = 8
        let details = UIStackView(arrangedSubviews: [eyebrowLabel, titleLabel, badges, factsLabel, activityLabel])
        details.axis = .vertical
        details.alignment = .leading
        details.spacing = 8
        let row = UIStackView(arrangedSubviews: [poster, details])
        row.spacing = Self.padding
        row.alignment = .top
        row.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(row)
        NSLayoutConstraint.activate([
            poster.widthAnchor.constraint(equalToConstant: Self.posterSize.width),
            poster.heightAnchor.constraint(equalToConstant: Self.posterSize.height),
            row.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: Self.padding),
            row.trailingAnchor.constraint(lessThanOrEqualTo: overlay.trailingAnchor, constant: -Self.padding),
            row.topAnchor.constraint(equalTo: overlay.topAnchor, constant: Self.padding),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = backdrop.overlayContentView.bounds
        CATransaction.commit()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        content = nil
    }

    func configure(_ content: SeerrRequestsController.CardContent, scale: CGFloat) {
        let artworkChanged = content.posterURL != self.content?.posterURL
            || content.backdropURL != self.content?.backdropURL
        self.content = content
        eyebrowLabel.attributedText = NSAttributedString(string: content.eyebrow.uppercased(), attributes: [
            .kern: 1.2,
        ])
        titleLabel.text = content.title
        statusBadge.show(content.status)
        fourKBadge.isHidden = !content.is4k
        factsLabel.text = content.facts
        factsLabel.isHidden = content.facts == nil
        activityLabel.text = content.activity
        contentView.alpha = content.isOpenable ? 1 : 0.6
        accessibilityLabel = [
            content.title, content.eyebrow, content.status.text, content.facts, content.activity,
        ].compactMap(\.self).joined(separator: ", ")
        guard artworkChanged else { return }
        loadTask?.cancel()
        poster.image = nil
        backdrop.image = nil
        let posterSize = ArtworkPixelSize(liftedSize: Self.posterSize, scale: scale)
        let backdropSize = ArtworkPixelSize(displaySize: CGSize(width: 1280, height: 258), scale: 1)
        loadTask = Task { [weak self] in
            async let posterImage = Self.image(content.posterURL, size: posterSize)
            async let backdropImage = Self.image(content.backdropURL, size: backdropSize)
            let (loadedPoster, loadedBackdrop) = await (posterImage, backdropImage)
            guard !Task.isCancelled, let self else { return }
            poster.image = loadedPoster
            backdrop.image = loadedBackdrop
        }
    }

    private static func image(_ url: URL?, size: ArtworkPixelSize?) async -> UIImage? {
        guard let url, let size else { return nil }
        return await ArtworkResourceView.uiImage(for: .url(url), pixelSize: size)
    }
}

private final class SeerrRequestActionsCell: UICollectionViewCell {
    private let stack = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var content: SeerrRequestsController.ActionsContent?

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        contentView.addSubview(spinner)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            spinner.centerXAnchor.constraint(equalTo: stack.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: stack.centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        _ content: SeerrRequestsController.ActionsContent,
        perform: @escaping (SeerrRequestsController.Action) -> Void,
    ) {
        self.content = content
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if content.canModerate {
            stack.addArrangedSubview(Self.button(
                "seerr.requests.action.approve", symbol: "checkmark", color: .systemGreen,
            ) { perform(.approve) })
            stack.addArrangedSubview(Self.button(
                "seerr.requests.action.decline", symbol: "xmark", color: .systemRed,
            ) { perform(.decline) })
        }
        if content.canRetry {
            stack.addArrangedSubview(Self.button(
                "seerr.requests.action.retry", symbol: "arrow.clockwise", color: .systemOrange,
            ) { perform(.retry) })
        }
        let menu = SeerrRequestsController.menuElements(for: content, includesPrimary: false, perform: perform)
        if !menu.isEmpty {
            var configuration = UIButton.Configuration.bordered()
            configuration.baseBackgroundColor = HeroButtonStyle.mutedFill
            configuration.cornerStyle = .capsule
            configuration.title = String(localized: "seerr.requests.action.more")
            configuration.image = UIImage(systemName: "ellipsis")
            configuration.imagePadding = 10
            let button = UIButton(configuration: configuration)
            button.menu = UIMenu(children: menu)
            button.showsMenuAsPrimaryAction = true
            stack.addArrangedSubview(button)
        }
        for case let button as UIButton in stack.arrangedSubviews {
            button.isEnabled = !content.isBusy
        }
        if content.isBusy {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
    }

    private static func button(
        _ key: String.LocalizationValue,
        symbol: String,
        color: UIColor,
        action: @escaping () -> Void,
    ) -> UIButton {
        var configuration = UIButton.Configuration.borderedProminent()
        configuration.baseBackgroundColor = color
        configuration.baseForegroundColor = .white
        configuration.cornerStyle = .capsule
        configuration.title = String(localized: key)
        configuration.image = UIImage(systemName: symbol)
        configuration.imagePadding = 10
        return UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
    }
}
