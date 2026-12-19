import UIKit

enum SeerrMediaRequestPanel {
    static func make(viewModel: SeerrMediaRequestViewModel, onComplete: @escaping () -> Void) -> PanelController {
        let navigation = UINavigationController(
            rootViewController: SeerrMediaRequestController(viewModel: viewModel, onComplete: onComplete),
        )
        navigation.setNavigationBarHidden(true, animated: false)
        return PanelController(content: navigation, placement: .side)
    }
}

private final class SeerrMediaRequestController: UIViewController, UICollectionViewDelegate {
    private nonisolated enum Section: Hashable {
        case title
        case type
        case options
        case seasons
        case actions
    }

    private nonisolated enum Row: Hashable {
        case title
        case typeOption(SeerrMediaRequestType)
        case typePicker
        case servicesLoading
        case servicesError
        case server
        case rootFolder
        case profile
        case season(Int)
        case noSeasons
        case submit
        case cancelRequest
    }

    private enum Style: Equatable {
        case text
        case note
        case error
        case navigation
        case toggle(isOn: Bool)
        case action(symbol: String, isDestructive: Bool)
    }

    private struct RowContent: Equatable {
        var title: String
        var secondary: String?
        var value: String?
        var style = Style.text
        var badge: StatusBadge?
        var isEnabled = true
        var isBusy = false
    }

    private let viewModel: SeerrMediaRequestViewModel
    private let onComplete: () -> Void
    private let collectionView = PanelList.makeCollectionView(footers: true)
    private lazy var dataSource = makeDataSource()
    private var contents: [Row: RowContent] = [:]
    private var footers: [Section: String] = [:]
    private var hasCompleted = false

    init(viewModel: SeerrMediaRequestViewModel, onComplete: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onComplete = onComplete
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.delegate = self
        PanelList.install(collectionView, in: self)
        loadServiceOptions()
    }

    private func loadServiceOptions() {
        Task { [viewModel] in await viewModel.loadServiceOptionsIfNeeded() }
    }

    override func updateProperties() {
        super.updateProperties()
        var rows: [Row: RowContent] = [:]
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        var footers: [Section: String] = [:]
        func append(_ section: Section, _ items: [(Row, RowContent)], footer: String? = nil) {
            guard !items.isEmpty else { return }
            snapshot.appendSections([section])
            for (row, content) in items where rows[row] == nil {
                rows[row] = content
                snapshot.appendItems([row], toSection: section)
            }
            footers[section] = footer
        }

        let media = viewModel.media
        let facts = MediaFactsFormatter.facts(for: media).tokens.joined(separator: " · ")
        let confirms = viewModel.isMovie && !viewModel.requiresAdvancedConfiguration
        append(
            .title,
            [(.title, RowContent(title: media.displayTitle, secondary: facts.isEmpty ? nil : facts, isEnabled: false))],
            footer: confirms && viewModel.selectedRequestType != nil
                ? String(localized: "seerr.request.movie.confirmation") : nil,
        )

        if viewModel.requiresRequestTypeSelection, viewModel.selectedRequestType == nil {
            append(.type, viewModel.requestTypeOptions.map { option in
                (.typeOption(option), RowContent(
                    title: String(localized: String.LocalizationValue(option.titleKey)),
                    secondary: String(localized: String.LocalizationValue(option.subtitleKey)),
                    style: .navigation,
                ))
            })
        } else {
            appendForm(to: append)
        }

        snapshot.reconfigureItems(rows.keys.filter { contents[$0] != nil && contents[$0] != rows[$0] })
        let reloadsFooters = footers != self.footers
        contents = rows
        self.footers = footers
        if reloadsFooters {
            snapshot.reloadSections(snapshot.sectionIdentifiers)
        }
        dataSource.apply(snapshot, animatingDifferences: false)
        presentErrorIfNeeded()
        completeIfNeeded()
    }

    private func appendForm(to append: (Section, [(Row, RowContent)], String?) -> Void) {
        if viewModel.requestTypeOptions.count > 1, let selected = viewModel.selectedRequestType {
            append(.type, [(.typePicker, RowContent(
                title: String(localized: "seerr.request.type.title"),
                value: String(localized: String.LocalizationValue(selected.titleKey)),
                style: .navigation,
            ))], nil)
        }
        if viewModel.requiresAdvancedConfiguration {
            append(.options, optionRows(), nil)
        }
        if viewModel.isTV {
            append(
                .seasons,
                seasonRows(),
                viewModel.partialRequestsDisabledMessageKey.map { String(localized: String.LocalizationValue($0)) },
            )
        }
        var actions: [(Row, RowContent)] = [(.submit, RowContent(
            title: String(localized: String.LocalizationValue(viewModel.submitButtonKey)),
            style: .action(symbol: "paperplane.fill", isDestructive: false),
            isEnabled: viewModel.canSubmit && !viewModel.isSubmitting,
            isBusy: viewModel.isSubmitting,
        ))]
        if viewModel.isEditing {
            actions.append((.cancelRequest, RowContent(
                title: String(localized: "seerr.request.action.cancel"),
                style: .action(symbol: "xmark.circle", isDestructive: true),
                isEnabled: !viewModel.isSubmitting,
            )))
        }
        append(.actions, actions, nil)
    }

    private func optionRows() -> [(Row, RowContent)] {
        var rows: [(Row, RowContent)] = []
        if viewModel.isLoadingServices, viewModel.availableServers.isEmpty {
            rows.append((.servicesLoading, RowContent(
                title: String(localized: "seerr.request.services.loading"), isEnabled: false, isBusy: true,
            )))
        }
        if let error = viewModel.servicesErrorMessage {
            rows.append((.servicesError, RowContent(title: error, style: .error, isEnabled: false)))
        }
        if viewModel.shouldShowServerPicker {
            let server = viewModel.availableServers.first { $0.id == viewModel.selectedServerId }
                ?? viewModel.availableServers.first
            rows.append((.server, RowContent(
                title: String(localized: "seerr.request.options.server"),
                value: server?.name,
                style: .navigation,
            )))
        }
        if !viewModel.serviceRootFolders.isEmpty {
            let picks = viewModel.shouldShowRootFolderPicker
            let folder = viewModel.selectedRootFolder ?? viewModel.serviceRootFolders.first?.path
            if picks || folder != nil {
                rows.append((.rootFolder, RowContent(
                    title: String(localized: "seerr.request.options.rootFolder"),
                    value: folder,
                    style: picks ? .navigation : .text,
                    isEnabled: picks,
                )))
            }
        }
        if !viewModel.serviceProfiles.isEmpty {
            let picks = viewModel.shouldShowProfilePicker
            let id = picks ? viewModel.selectedProfileId ?? viewModel.serviceProfiles.first?.id
                : viewModel.selectedProfileId
            let name = viewModel.serviceProfiles.first { $0.id == id }?.name
            if picks || name != nil {
                rows.append((.profile, RowContent(
                    title: String(localized: "seerr.request.options.profile"),
                    value: name,
                    style: picks ? .navigation : .text,
                    isEnabled: picks,
                )))
            }
        }
        return rows
    }

    private func seasonRows() -> [(Row, RowContent)] {
        let seasons = viewModel.seasons
        guard !seasons.isEmpty else {
            return [(.noSeasons, RowContent(
                title: String(localized: "seerr.request.seasons.empty"), style: .note, isEnabled: false,
            ))]
        }
        let isDownloading = viewModel.media.mediaInfo?.isDownloading ?? false
        return seasons.compactMap { season in
            guard let number = season.seasonNumber else { return nil }
            return (.season(number), RowContent(
                title: season.displayTitle,
                secondary: String(localized: "media.labels.countEpisode \(season.episodeCount ?? 0)"),
                style: .toggle(isOn: viewModel.selectedSeasons.contains(number)),
                badge: viewModel.seasonAvailabilityBadge(for: season).flatMap {
                    StatusBadge(seerr: $0, isDownloading: isDownloading)
                },
                isEnabled: viewModel.isSeasonSelectable(number),
            ))
        }
    }

    private func presentErrorIfNeeded() {
        guard viewModel.isShowingError, let navigationController,
              navigationController.presentedViewController == nil else { return }
        viewModel.isShowingError = false
        let alert = UIAlertController(
            title: String(localized: "integrations.seerr.error.title"),
            message: viewModel.errorMessage,
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .default))
        navigationController.present(alert, animated: true)
    }

    private func completeIfNeeded() {
        guard viewModel.didComplete, !hasCompleted else { return }
        hasCompleted = true
        onComplete()
        presentingViewController?.dismiss(animated: true)
    }

    // MARK: Cells

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Row> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
            guard let content = self?.contents[row] else { return }
            Self.configure(cell, with: content)
        }
        let header = PanelList.header { [weak self] index in
            guard let self, let section = dataSource.sectionIdentifier(for: index) else { return nil }
            return title(of: section)
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter,
        ) { [weak self] footer, _, indexPath in
            var content = UIListContentConfiguration.groupedFooter()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section).flatMap { self?.footers[$0] }
            footer.contentConfiguration = content
        }
        let dataSource = UICollectionViewDiffableDataSource<Section, Row>(collectionView: collectionView) {
            collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: row)
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionFooter
                ? collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func title(of section: Section) -> String? {
        switch section {
        case .title: String(localized: String.LocalizationValue(viewModel.sheetTitleKey))
        case .type: String(localized: "seerr.request.type.title")
        case .options: String(localized: "seerr.request.options.title")
        case .seasons: String(localized: "seerr.request.seasons.title")
        case .actions: nil
        }
    }

    private static func configure(_ cell: UICollectionViewListCell, with content: RowContent) {
        var configuration = if content.value != nil {
            UIListContentConfiguration.valueCell()
        } else if content.secondary != nil {
            UIListContentConfiguration.subtitleCell()
        } else {
            UIListContentConfiguration.cell()
        }
        configuration.text = content.title
        configuration.secondaryText = content.value ?? content.secondary
        var accessories: [UICellAccessory] = []
        switch content.style {
        case .text:
            break
        case .note:
            configuration.textProperties.color = .secondaryLabel
        case .error:
            configuration.image = UIImage(systemName: "exclamationmark.triangle.fill")
            configuration.imageProperties.tintColor = .systemRed
            configuration.textProperties.numberOfLines = 0
        case .navigation:
            accessories.append(.disclosureIndicator())
        case let .toggle(isOn):
            configuration.image = UIImage(systemName: isOn ? "checkmark.circle.fill" : "circle")
        case let .action(symbol, isDestructive):
            configuration.image = UIImage(systemName: symbol)
            if isDestructive {
                configuration.textProperties.color = .systemRed
                configuration.imageProperties.tintColor = .systemRed
            }
        }
        if !content.isEnabled, content.style != .text {
            configuration.textProperties.color = .secondaryLabel
            configuration.imageProperties.tintColor = .secondaryLabel
        }
        if let badge = content.badge {
            accessories.append(.customView(configuration: .init(
                customView: StatusBadgeView(badge), placement: .trailing(), reservedLayoutWidth: .actual,
            )))
        }
        if content.isBusy {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            accessories.append(.customView(configuration: .init(customView: spinner, placement: .trailing())))
        }
        cell.contentConfiguration = configuration
        cell.accessories = accessories
        if case let .toggle(isOn) = content.style {
            cell.accessibilityTraits = isOn ? [.button, .selected] : .button
        } else {
            cell.accessibilityTraits = content.isEnabled ? .button : .staticText
        }
    }

    // MARK: Delegate

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath).flatMap { contents[$0]?.isEnabled } ?? false
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let row = dataSource.itemIdentifier(for: indexPath), contents[row]?.isEnabled == true else { return }
        let viewModel = viewModel
        switch row {
        case let .typeOption(option):
            viewModel.selectRequestType(option)
            loadServiceOptions()
        case .typePicker:
            showChoices(
                title: String(localized: "seerr.request.type.title"),
                options: { viewModel.requestTypeOptions.map { option in
                    LibraryBrowseValueOption(
                        id: option.titleKey, title: String(localized: String.LocalizationValue(option.titleKey)),
                    )
                } },
                isSelected: { $0 == viewModel.selectedRequestType?.titleKey },
                select: { [weak self] id in
                    guard let option = viewModel.requestTypeOptions.first(where: { $0.titleKey == id }) else { return }
                    viewModel.selectRequestType(option)
                    self?.loadServiceOptions()
                },
            )
        case .server:
            showChoices(
                title: String(localized: "seerr.request.options.server"),
                options: { viewModel.availableServers.map {
                    LibraryBrowseValueOption(id: String($0.id), title: $0.name)
                } },
                isSelected: {
                    $0 == (viewModel.selectedServerId ?? viewModel.availableServers.first?.id).map(String.init)
                },
                select: { id in
                    guard let id = Int(id) else { return }
                    Task { await viewModel.selectServer(id: id) }
                },
            )
        case .rootFolder:
            showChoices(
                title: String(localized: "seerr.request.options.rootFolder"),
                options: { viewModel.serviceRootFolders.compactMap { folder in
                    folder.path.map { LibraryBrowseValueOption(id: $0, title: $0) }
                } },
                isSelected: { $0 == viewModel.selectedRootFolder ?? viewModel.serviceRootFolders.first?.path },
                select: { viewModel.selectedRootFolder = $0 },
            )
        case .profile:
            showChoices(
                title: String(localized: "seerr.request.options.profile"),
                options: { viewModel.serviceProfiles.map {
                    LibraryBrowseValueOption(id: String($0.id), title: $0.name ?? "")
                } },
                isSelected: {
                    $0 == (viewModel.selectedProfileId ?? viewModel.serviceProfiles.first?.id).map(String.init)
                },
                select: { viewModel.selectedProfileId = Int($0) },
            )
        case let .season(number):
            viewModel.toggleSeason(number, isSelected: !viewModel.selectedSeasons.contains(number))
        case .submit:
            Task { await viewModel.submitRequest() }
        case .cancelRequest:
            Task { await viewModel.cancelRequest() }
        case .title, .servicesLoading, .servicesError, .noSeasons:
            break
        }
    }

    private func showChoices(
        title: String,
        options: @escaping () -> [LibraryBrowseValueOption],
        isSelected: @escaping (String) -> Bool,
        select: @escaping (String) -> Void,
    ) {
        show(PanelChoicesController(choices: PanelChoices(
            title: title,
            includesAll: false,
            closesOnSelect: true,
            options: options,
            isSelected: { $0.map(isSelected) ?? false },
            select: { id in id.map(select) },
            isLoading: { false },
            error: { nil },
            load: {},
        )), sender: self)
    }
}
