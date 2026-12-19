import UIKit

struct SubtitleSearchRequest: Identifiable {
    let itemID: String
    let services: MediaServices

    var id: String {
        itemID
    }
}

enum SubtitleSearchPanel {
    static func make(
        request: SubtitleSearchRequest,
        titlePlaceholder: String,
        settings: SettingsManager?,
        onAttached: @escaping (RemoteSubtitleResult) async -> Void,
    ) -> PanelController {
        let services = request.services
        let viewModel = SubtitleSearchViewModel(
            itemID: request.itemID,
            services: services,
            preferences: settings?.playback.subtitleSearch ?? SubtitleSearchPreferences(),
            onPreferencesChange: { settings?.setSubtitleSearchPreferences($0) },
        )
        let search = SubtitleSearchController(
            viewModel: viewModel,
            titlePlaceholder: titlePlaceholder,
            showsAdvancedOptions: services.detail.supportsAdvancedSubtitleSearch,
            onAttached: onAttached,
        )
        let navigation = UINavigationController(rootViewController: search)
        navigation.setNavigationBarHidden(true, animated: false)
        return PanelController(content: navigation, placement: .side)
    }
}

private final class SubtitleSearchController: UIViewController, UICollectionViewDelegate {
    private enum Section: Int {
        case options
        case results
    }

    private nonisolated enum Row: Hashable {
        case language
        case hearingImpaired
        case forced
        case releaseTitle
        case search
        case status
        case result(String)
    }

    private struct RowContent: Equatable {
        var text: String
        var secondaryText: String?
        var isBestMatch = false
        var isBusy = false
        var isEnabled = true
    }

    private let viewModel: SubtitleSearchViewModel
    private let titlePlaceholder: String
    private let showsAdvancedOptions: Bool
    private let onAttached: (RemoteSubtitleResult) async -> Void
    private let collectionView = PanelList.makeCollectionView(footers: true)
    private lazy var dataSource = makeDataSource()
    private var contents: [Row: RowContent] = [:]
    private var searching: Task<Void, Never>?

    init(
        viewModel: SubtitleSearchViewModel,
        titlePlaceholder: String,
        showsAdvancedOptions: Bool,
        onAttached: @escaping (RemoteSubtitleResult) async -> Void,
    ) {
        self.viewModel = viewModel
        self.titlePlaceholder = titlePlaceholder
        self.showsAdvancedOptions = showsAdvancedOptions
        self.onAttached = onAttached
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        searching?.cancel()
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.delegate = self
        PanelList.install(collectionView, in: self)
        searchIfNeeded()
    }

    private func searchIfNeeded() {
        searching?.cancel()
        searching = Task { [viewModel] in await viewModel.searchIfNeeded() }
    }

    private func search() {
        searching?.cancel()
        searching = Task { [viewModel] in await viewModel.search() }
    }

    override func updateProperties() {
        super.updateProperties()
        let isAttaching = viewModel.attachingResultID != nil
        let languageName = viewModel.languages.first { $0.code == viewModel.selectedLanguage }?.name
            ?? viewModel.selectedLanguage
        var rows: [Row: RowContent] = [
            .language: RowContent(
                text: String(localized: "subtitles.search.language"),
                secondaryText: languageName,
                isEnabled: !isAttaching,
            ),
            .search: RowContent(
                text: String(localized: "subtitles.search.action"),
                isBusy: viewModel.isSearching,
                isEnabled: !isAttaching && !viewModel.isSearching,
            ),
        ]
        var options: [Row] = [.language]
        if showsAdvancedOptions {
            rows[.hearingImpaired] = RowContent(
                text: String(localized: "subtitles.search.hearingImpaired"),
                secondaryText: Self.state(viewModel.hearingImpaired),
                isEnabled: !isAttaching,
            )
            rows[.forced] = RowContent(
                text: String(localized: "subtitles.search.forced"),
                secondaryText: Self.state(viewModel.forced),
                isEnabled: !isAttaching,
            )
            rows[.releaseTitle] = RowContent(
                text: String(localized: "subtitles.search.releaseTitle"),
                secondaryText: viewModel.title,
                isEnabled: !isAttaching,
            )
            options += [.hearingImpaired, .forced, .releaseTitle]
        }
        options.append(.search)

        var results: [Row] = []
        if let status = statusContent() {
            rows[.status] = status
            results.append(.status)
        } else {
            let bestMatchID = viewModel.bestMatchID
            for result in viewModel.results where rows[.result(result.id)] == nil {
                rows[.result(result.id)] = RowContent(
                    text: result.title,
                    secondaryText: Self.detail(of: result),
                    isBestMatch: result.id == bestMatchID,
                    isBusy: viewModel.attachingResultID == result.id,
                    isEnabled: !isAttaching,
                )
                results.append(.result(result.id))
            }
        }

        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections([.options, .results])
        snapshot.appendItems(options, toSection: .options)
        snapshot.appendItems(results, toSection: .results)
        snapshot.reconfigureItems(rows.keys.filter { contents[$0] != nil && contents[$0] != rows[$0] })
        contents = rows
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func statusContent() -> RowContent? {
        if let error = viewModel.errorMessage {
            return RowContent(text: String(localized: "subtitles.search.error"), secondaryText: error, isEnabled: false)
        }
        if viewModel.isSearching, viewModel.results.isEmpty {
            return RowContent(text: String(localized: "common.loading"), isBusy: true, isEnabled: false)
        }
        guard viewModel.hasSearched, viewModel.results.isEmpty else { return nil }
        return RowContent(
            text: String(localized: "subtitles.search.empty"),
            secondaryText: String(localized: "subtitles.search.empty.description"),
            isEnabled: false,
        )
    }

    private static func state(_ isOn: Bool) -> String {
        String(localized: isOn ? "common.on" : "common.off")
    }

    private static func detail(of result: RemoteSubtitleResult) -> String {
        [result.language, result.codec.uppercased(), result.providerTitle]
            .compactMap(\.self)
            .filter { !$0.isEmpty }
            .joined(separator: " • ")
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Row> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
            guard let self, let content = contents[row] else { return }
            var configuration: UIListContentConfiguration
            switch row {
            case .language, .hearingImpaired, .forced, .releaseTitle:
                configuration = .valueCell()
            case .search:
                configuration = .cell()
                configuration.image = UIImage(systemName: "magnifyingglass")
            case .status:
                configuration = .subtitleCell()
                configuration.textProperties.color = .secondaryLabel
            case .result:
                configuration = .subtitleCell()
                configuration.textProperties.numberOfLines = 2
                configuration.textProperties.lineBreakMode = .byTruncatingMiddle
            }
            configuration.text = content.text
            configuration.secondaryText = content.secondaryText
            cell.contentConfiguration = configuration
            if content.isBusy {
                let spinner = UIActivityIndicatorView()
                spinner.startAnimating()
                cell.accessories = [.customView(configuration: .init(customView: spinner, placement: .trailing()))]
            } else if content.isBestMatch {
                cell.accessories = [.label(text: String(localized: "subtitles.search.bestMatch"))]
            } else {
                cell.accessories = row == .language || row == .releaseTitle ? [.disclosureIndicator()] : []
            }
        }
        let header = PanelList.header { section in
            switch Section(rawValue: section) {
            case .options: String(localized: "subtitles.search.title")
            case .results: String(localized: "subtitles.search.results")
            case nil: nil
            }
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter,
        ) { [titlePlaceholder] footer, _, indexPath in
            var content = UIListContentConfiguration.groupedFooter()
            content.text = Section(rawValue: indexPath.section) == .options ? titlePlaceholder : nil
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

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath) != .status
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let row = dataSource.itemIdentifier(for: indexPath), contents[row]?.isEnabled == true else { return }
        switch row {
        case .language:
            chooseLanguage()
        case .hearingImpaired:
            viewModel.hearingImpaired.toggle()
            searchIfNeeded()
        case .forced:
            viewModel.forced.toggle()
            searchIfNeeded()
        case .releaseTitle:
            editReleaseTitle()
        case .search:
            search()
        case .status:
            break
        case let .result(id):
            guard let result = viewModel.results.first(where: { $0.id == id }) else { return }
            attach(result)
        }
    }

    private func chooseLanguage() {
        let viewModel = viewModel
        show(PanelChoicesController(choices: PanelChoices(
            title: String(localized: "subtitles.search.language"),
            includesAll: false,
            closesOnSelect: true,
            options: { viewModel.languages.map { LibraryBrowseValueOption(id: $0.code, title: $0.name) } },
            isSelected: { $0 == viewModel.selectedLanguage },
            select: { [weak self] code in
                guard let code else { return }
                viewModel.selectedLanguage = code
                self?.searchIfNeeded()
            },
            isLoading: { false },
            error: { nil },
            load: {},
        )), sender: self)
    }

    private func editReleaseTitle() {
        let alert = UIAlertController(
            title: String(localized: "subtitles.search.releaseTitle"),
            message: nil,
            preferredStyle: .alert,
        )
        alert.addTextField { [viewModel, titlePlaceholder] textField in
            textField.text = viewModel.title
            textField.placeholder = titlePlaceholder
            textField.returnKeyType = .search
        }
        alert.addAction(UIAlertAction(title: String(localized: "subtitles.search.action"), style: .default) {
            [weak self, weak alert] _ in
            self?.viewModel.title = alert?.textFields?.first?.text ?? ""
            self?.search()
        })
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.cancel"), style: .cancel))
        present(alert, animated: true)
    }

    private func attach(_ result: RemoteSubtitleResult) {
        let onAttached = onAttached
        Task { [weak self, viewModel] in
            guard await viewModel.attach(result) else { return }
            self?.dismiss(animated: true)
            await onAttached(result)
        }
    }

    /// The server would still attach the subtitle after the panel closed.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if viewModel.attachingResultID != nil, presses.contains(where: { $0.type == .menu }) {
            return
        }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if viewModel.attachingResultID != nil, presses.contains(where: { $0.type == .menu }) {
            return
        }
        super.pressesEnded(presses, with: event)
    }
}
