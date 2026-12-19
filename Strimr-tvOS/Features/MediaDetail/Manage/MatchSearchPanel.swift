import UIKit

enum MatchSearchPanel {
    static func make(
        viewModel: MatchSearchViewModel,
        title: String,
        makeArtworkPicker: (() -> ArtworkPickerViewModel?)?,
        onArtworkChange: @escaping () -> Void,
    ) -> PanelController {
        let search = MatchSearchController(
            viewModel: viewModel,
            title: title,
            makeArtworkPicker: makeArtworkPicker,
            onArtworkChange: onArtworkChange,
        )
        let navigation = UINavigationController(rootViewController: search)
        navigation.setNavigationBarHidden(true, animated: false)
        return PanelController(content: navigation, placement: .side)
    }
}

private final class MatchSearchController: UIViewController, UICollectionViewDelegate {
    private enum Section: Int {
        case search
        case results
    }

    private nonisolated enum Row: Hashable {
        case title
        case year
        case status
        case candidate(String)
    }

    private enum Field {
        case title
        case year
    }

    private struct RowContent: Equatable {
        var text: String
        var secondaryText: String?
        var isCurrent = false
        var isApplying = false
        var isEnabled = true
    }

    private let viewModel: MatchSearchViewModel
    private let panelTitle: String
    private let makeArtworkPicker: (() -> ArtworkPickerViewModel?)?
    private let onArtworkChange: () -> Void
    private let collectionView = PanelList.makeCollectionView()
    private lazy var dataSource = makeDataSource()
    private var contents: [Row: RowContent] = [:]
    private var posters: [String: UIImage] = [:]
    private var posterLoads: [String: Task<Void, Never>] = [:]
    private var showsApplied = false

    init(
        viewModel: MatchSearchViewModel,
        title: String,
        makeArtworkPicker: (() -> ArtworkPickerViewModel?)?,
        onArtworkChange: @escaping () -> Void,
    ) {
        self.viewModel = viewModel
        panelTitle = title
        self.makeArtworkPicker = makeArtworkPicker
        self.onArtworkChange = onArtworkChange
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        posterLoads.values.forEach { $0.cancel() }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [collectionView]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.delegate = self
        PanelList.install(collectionView, in: self)
        guard !viewModel.hasSearched else { return }
        Task { [viewModel] in await viewModel.search() }
    }

    private var isApplying: Bool {
        viewModel.applyingCandidateID != nil
    }

    override func updateProperties() {
        super.updateProperties()
        if viewModel.appliedCandidate != nil {
            showApplied()
            return
        }

        let isBusy = isApplying || viewModel.isSearching
        var rows: [Row: RowContent] = [
            .title: RowContent(
                text: String(localized: "media.match.titleField"),
                secondaryText: viewModel.title,
                isEnabled: !isBusy,
            ),
            .year: RowContent(
                text: String(localized: "media.match.yearField"),
                secondaryText: viewModel.year,
                isEnabled: !isBusy,
            ),
        ]
        var results: [Row] = []
        if let status = statusContent() {
            rows[.status] = status
            results.append(.status)
        } else {
            for candidate in viewModel.results where rows[.candidate(candidate.id)] == nil {
                rows[.candidate(candidate.id)] = RowContent(
                    text: candidate.title,
                    secondaryText: Self.detail(of: candidate),
                    isCurrent: candidate.isCurrent,
                    isApplying: viewModel.applyingCandidateID == candidate.id,
                    isEnabled: !isBusy,
                )
                results.append(.candidate(candidate.id))
                loadPoster(of: candidate)
            }
        }

        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections([.search, .results])
        snapshot.appendItems([.title, .year], toSection: .search)
        snapshot.appendItems(results, toSection: .results)
        snapshot.reconfigureItems(rows.keys.filter { contents[$0] != nil && contents[$0] != rows[$0] })
        contents = rows
        dataSource.apply(snapshot, animatingDifferences: false)

        if let failure = viewModel.failure, presentedViewController == nil {
            viewModel.failure = nil
            let alert = UIAlertController(
                title: String(localized: "media.match.error"),
                message: failure.message,
                preferredStyle: .alert,
            )
            alert.addAction(UIAlertAction(title: String(localized: "common.actions.done"), style: .default))
            present(alert, animated: true)
        }
    }

    private func statusContent() -> RowContent? {
        if let error = viewModel.errorMessage {
            return RowContent(
                text: error,
                secondaryText: String(localized: "common.errors.tryAgainLater"),
                isEnabled: false,
            )
        }
        if viewModel.isSearching || !viewModel.hasSearched {
            return RowContent(text: String(localized: "common.loading"), isApplying: true, isEnabled: false)
        }
        guard viewModel.results.isEmpty else { return nil }
        return RowContent(
            text: String(localized: "media.match.empty"),
            secondaryText: String(localized: "media.match.empty.description"),
            isEnabled: false,
        )
    }

    private static func detail(of candidate: MatchCandidate) -> String? {
        let parts = [candidate.year.map(String.init), candidate.provider.map(MetadataProviderName.displayName)]
            .compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    private static let posterSize = CGSize(width: 64, height: 96)

    private func loadPoster(of candidate: MatchCandidate) {
        guard posterLoads[candidate.id] == nil, let url = candidate.posterURL,
              let pixelSize = ArtworkPixelSize(displaySize: Self.posterSize, scale: traitCollection.displayScale)
        else { return }
        let row = Row.candidate(candidate.id)
        posterLoads[candidate.id] = Task { [weak self] in
            let image = await ArtworkResourceView.uiImage(for: .url(url), pixelSize: pixelSize)
            guard let self, let image, !Task.isCancelled else { return }
            posters[candidate.id] = image
            var snapshot = dataSource.snapshot()
            guard snapshot.indexOfItem(row) != nil else { return }
            snapshot.reconfigureItems([row])
            await dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Row> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
            guard let self, let content = contents[row] else { return }
            var configuration: UIListContentConfiguration
            switch row {
            case .title, .year:
                configuration = .valueCell()
            case .status:
                configuration = .subtitleCell()
                configuration.textProperties.color = .secondaryLabel
            case let .candidate(id):
                configuration = .subtitleCell()
                configuration.image = posters[id] ?? UIImage(systemName: "film")
                configuration.imageProperties.reservedLayoutSize = Self.posterSize
                configuration.imageProperties.maximumSize = Self.posterSize
                configuration.imageProperties.cornerRadius = 6
            }
            configuration.text = content.text
            configuration.secondaryText = content.secondaryText
            cell.contentConfiguration = configuration
            if content.isApplying {
                let spinner = UIActivityIndicatorView()
                spinner.startAnimating()
                cell.accessories = [.customView(configuration: .init(customView: spinner, placement: .trailing()))]
            } else if content.isCurrent {
                cell.accessories = [.checkmark()]
            } else {
                cell.accessories = row == .title || row == .year ? [.disclosureIndicator()] : []
            }
            cell.accessibilityTraits = content.isCurrent ? .selected : []
            cell.accessibilityValue = content.isCurrent ? String(localized: "media.match.current") : nil
        }
        let header = PanelList.header { [panelTitle] section in
            switch Section(rawValue: section) {
            case .search: panelTitle
            case .results: String(localized: "media.match.results")
            case nil: nil
            }
        }
        let dataSource = UICollectionViewDiffableDataSource<Section, Row>(collectionView: collectionView) {
            collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: row)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    func collectionView(_: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath) != .status
    }

    func collectionView(_: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let row = dataSource.itemIdentifier(for: indexPath), contents[row]?.isEnabled == true else { return }
        switch row {
        case .title: edit(.title)
        case .year: edit(.year)
        case .status: break
        case let .candidate(id):
            guard let candidate = viewModel.results.first(where: { $0.id == id }) else { return }
            Task { [viewModel] in await viewModel.apply(candidate) }
        }
    }

    private func edit(_ field: Field) {
        let alert = UIAlertController(
            title: String(localized: field == .title ? "media.match.titleField" : "media.match.yearField"),
            message: nil,
            preferredStyle: .alert,
        )
        alert.addTextField { [viewModel] textField in
            textField.text = field == .title ? viewModel.title : viewModel.year
            textField.keyboardType = field == .title ? .default : .numberPad
            textField.returnKeyType = .search
        }
        alert.addAction(UIAlertAction(title: String(localized: "media.match.search"), style: .default) {
            [weak alert, viewModel] _ in
            let text = alert?.textFields?.first?.text ?? ""
            switch field {
            case .title: viewModel.title = text
            case .year: viewModel.year = text
            }
            Task { await viewModel.search() }
        })
        alert.addAction(UIAlertAction(title: String(localized: "common.actions.cancel"), style: .cancel))
        present(alert, animated: true)
    }

    private func showApplied() {
        guard !showsApplied, let navigationController else { return }
        showsApplied = true
        let onArtworkChange = onArtworkChange
        let applied = MatchAppliedController(choosesPoster: makeArtworkPicker.map { make in
            { controller in Self.choosePoster(make: make, from: controller, onArtworkChange: onArtworkChange) }
        })
        navigationController.setViewControllers([applied], animated: true)
    }

    /// Opens the picker in its own panel once this one closed, since it needs the width of a centered panel.
    private static func choosePoster(
        make: () -> ArtworkPickerViewModel?,
        from controller: UIViewController,
        onArtworkChange: @escaping () -> Void,
    ) {
        guard let picker = make(),
              let panel = controller.navigationController?.parent,
              let presenter = panel.presentingViewController
        else { return }
        panel.dismiss(animated: true) {
            let pickerPanel = ArtworkPickerPanel.make(viewModel: picker)
            pickerPanel.onDismiss = {
                if picker.changeCount > 0 {
                    onArtworkChange()
                }
            }
            presenter.frontmostPresenter.present(pickerPanel, animated: true)
        }
    }

    /// The server would still apply the match after the panel closed.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if isApplying, presses.contains(where: { $0.type == .menu }) {
            return
        }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if isApplying, presses.contains(where: { $0.type == .menu }) {
            return
        }
        super.pressesEnded(presses, with: event)
    }
}

private final class MatchAppliedController: UIViewController {
    private let choosesPoster: ((UIViewController) -> Void)?

    init(choosesPoster: ((UIViewController) -> Void)?) {
        self.choosesPoster = choosesPoster
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "checkmark.circle.fill")
        configuration.text = String(localized: "media.match.applied")
        let done = UIAction(title: String(localized: "common.actions.done")) { [weak self] _ in
            self?.dismiss(animated: true)
        }
        if let choosesPoster {
            configuration.secondaryText = String(localized: "media.match.applied.message")
            var button = UIButton.Configuration.filled()
            button.title = String(localized: "media.match.choosePoster")
            configuration.button = button
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in
                guard let self else { return }
                choosesPoster(self)
            }
            var secondary = UIButton.Configuration.bordered()
            secondary.title = done.title
            configuration.secondaryButton = secondary
            configuration.secondaryButtonProperties.primaryAction = done
        } else {
            configuration.secondaryText = String(localized: "media.match.applied.updating")
            var button = UIButton.Configuration.filled()
            button.title = done.title
            configuration.button = button
            configuration.buttonProperties.primaryAction = done
        }
        contentUnavailableConfiguration = configuration
    }
}
